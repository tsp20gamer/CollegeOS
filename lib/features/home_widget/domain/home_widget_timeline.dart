import 'package:college_os/features/home_widget/domain/home_widget_projection.dart';

/// Which face the home-screen widget shows.
enum HomeWidgetState {
  /// CollegeOS has not written anything yet.
  notSetUp,

  /// The active semester has no classes.
  noTimetable,

  /// Today is past the data the app last wrote (app not opened for a week).
  stale,

  /// A class is in progress.
  current,

  /// The next class is later today.
  next,

  /// Today's classes are over.
  doneForToday,

  /// Holiday, closure, a free day or outside the semester.
  dayOff,
}

/// The next class on a later day, for "No more classes today" faces.
typedef HomeWidgetUpcoming = ({String dayLabel, HomeWidgetClass item});

/// What the widget shows at one moment, plus when it next changes.
final class HomeWidgetView {
  const HomeWidgetView({
    required this.state,
    required this.label,
    required this.title,
    required this.time,
    required this.meta,
    required this.badge,
    required this.laterToday,
    required this.upcoming,
    required this.nextRefresh,
    this.accentColor,
    this.classesToday = 0,
    this.classesDone = 0,
  });

  final HomeWidgetState state;

  /// Small caps line above the title ("UP NEXT", "IN CLASS", "TODAY").
  final String label;
  final String title;

  /// "9:00 – 9:50 AM" or "Tomorrow · 9:00 AM".
  final String time;

  /// Room, or the upcoming class's subject on a day off.
  final String meta;

  /// "now", "in 25 min", "in 1 h 40 min"; null when there is no countdown.
  final String? badge;

  /// Today's classes after the featured one.
  final List<HomeWidgetClass> laterToday;
  final HomeWidgetUpcoming? upcoming;

  /// The featured class's subject colour.
  final int? accentColor;

  /// Today's classes, and how many of them have ended ("1 of 4 done").
  final int classesToday;
  final int classesDone;

  /// The first moment any text on the widget changes. The Android widget
  /// schedules its own redraw for this instant.
  final DateTime nextRefresh;

  bool get isLive => state == HomeWidgetState.current;
}

/// Pure "what does the widget show now" logic.
///
/// Kept line for line in step with `CollegeOsWidgetTimeline` in
/// android/app/src/main/kotlin/com/collegeos/app/CollegeOsHomeWidgetProvider.kt,
/// which renders the real widget; these Dart tests pin the behaviour both
/// follow.
abstract final class HomeWidgetTimeline {
  static HomeWidgetView resolve(HomeWidgetSchedule? schedule, DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    final midnight = DateTime(today.year, today.month, today.day + 1);
    if (schedule == null) {
      return _message(
        HomeWidgetState.notSetUp,
        'COLLEGEOS',
        'Open CollegeOS',
        'to load your timetable',
        midnight,
      );
    }
    if (!schedule.hasTimetable) {
      return _message(
        HomeWidgetState.noTimetable,
        'TIMETABLE',
        'No timetable yet',
        'Tap to add your classes',
        midnight,
      );
    }
    final index = schedule.days.indexWhere((day) => _sameDate(day.date, today));
    if (index < 0) {
      return _message(
        HomeWidgetState.stale,
        'TIMETABLE',
        'Open CollegeOS',
        'to refresh your week',
        midnight,
      );
    }
    final day = schedule.days[index];
    final upcoming = _upcoming(schedule.days, index, today);
    final minute = now.hour * 60 + now.minute;

    if (day.kind != HomeWidgetDayKind.classes) {
      final (label, fallback) = switch (day.kind) {
        HomeWidgetDayKind.holiday => ('HOLIDAY', 'Holiday'),
        HomeWidgetDayKind.closed => ('COLLEGE CLOSED', 'College closed'),
        _ => ('TODAY', 'No classes today'),
      };
      final isOff =
          day.kind == HomeWidgetDayKind.holiday ||
          day.kind == HomeWidgetDayKind.closed;
      return _dayOff(
        HomeWidgetState.dayOff,
        label,
        isOff && day.note.isNotEmpty ? day.note : fallback,
        upcoming,
        midnight,
      );
    }

    final classes = day.classes;
    // Latest-started class in progress wins, as on the Home screen.
    HomeWidgetClass? current;
    for (final item in classes) {
      if (item.start <= minute && minute < item.end) {
        if (current == null || item.start >= current.start) current = item;
      }
    }
    final later = classes
        .where((item) => item.start > minute)
        .toList(growable: false);
    final done = classes.where((item) => item.end <= minute).length;

    if (current != null) {
      var refresh = _at(today, current.end);
      if (later.isNotEmpty) {
        final nextStart = _at(today, later.first.start);
        if (nextStart.isBefore(refresh)) refresh = nextStart;
      }
      return HomeWidgetView(
        state: HomeWidgetState.current,
        label: 'IN CLASS',
        title: current.subject,
        time: formatRange(current.start, current.end),
        meta: current.room,
        badge: 'now',
        laterToday: later,
        upcoming: null,
        accentColor: current.color,
        classesToday: classes.length,
        classesDone: done,
        nextRefresh: _min(refresh, midnight),
      );
    }
    if (later.isNotEmpty) {
      final next = later.first;
      final minutesUntil = next.start - minute;
      return HomeWidgetView(
        state: HomeWidgetState.next,
        label: 'UP NEXT',
        title: next.subject,
        time: formatRange(next.start, next.end),
        meta: next.room,
        badge: countdown(minutesUntil),
        laterToday: later.skip(1).toList(growable: false),
        upcoming: null,
        accentColor: next.color,
        classesToday: classes.length,
        classesDone: done,
        nextRefresh: _min(
          _countdownChange(now, today, next.start, minutesUntil),
          midnight,
        ),
      );
    }
    return _dayOff(
      HomeWidgetState.doneForToday,
      'TODAY',
      'No more classes today',
      upcoming,
      midnight,
    );
  }

  /// "in 25 min" under an hour; from an hour on, rounded down to 5 minutes
  /// ("in 1 h 40 min") so the widget redraws every 5 minutes instead of every
  /// minute and never says a class is later than it is.
  static String countdown(int minutes) {
    if (minutes <= 0) return 'now';
    if (minutes < 60) return 'in $minutes min';
    final rounded = minutes - minutes % 5;
    final hours = rounded ~/ 60;
    final rest = rounded % 60;
    return rest == 0 ? 'in $hours h' : 'in $hours h $rest min';
  }

  /// "9:00 – 9:50 AM", or "11:30 AM – 12:20 PM" across noon.
  static String formatRange(int start, int end) {
    final sameHalf = (start ~/ 720) == (end ~/ 720);
    return sameHalf
        ? '${_clock(start)} – ${formatTime(end)}'
        : '${formatTime(start)} – ${formatTime(end)}';
  }

  static String formatTime(int minutes) {
    final suffix = (minutes ~/ 60) % 24 >= 12 ? 'PM' : 'AM';
    return '${_clock(minutes)} $suffix';
  }

  static String _clock(int minutes) {
    final hour = (minutes ~/ 60) % 24;
    final displayHour = hour % 12 == 0 ? 12 : hour % 12;
    return '$displayHour:${(minutes % 60).toString().padLeft(2, '0')}';
  }

  static DateTime _countdownChange(
    DateTime now,
    DateTime today,
    int start,
    int minutesUntil,
  ) {
    final nextMinute = DateTime(
      now.year,
      now.month,
      now.day,
      now.hour,
      now.minute + 1,
    );
    if (minutesUntil <= 60) return nextMinute;
    // The rounded value drops when the countdown reaches one minute below it.
    final rounded = minutesUntil - minutesUntil % 5;
    return _at(today, start - (rounded - 1));
  }

  static HomeWidgetUpcoming? _upcoming(
    List<HomeWidgetDay> days,
    int todayIndex,
    DateTime today,
  ) {
    for (var i = todayIndex + 1; i < days.length; i++) {
      final day = days[i];
      if (day.kind != HomeWidgetDayKind.classes || day.classes.isEmpty) {
        continue;
      }
      final date = DateTime(day.date.year, day.date.month, day.date.day);
      final diff = DateTime.utc(
        date.year,
        date.month,
        date.day,
      ).difference(DateTime.utc(today.year, today.month, today.day)).inDays;
      final label = diff == 1 ? 'Tomorrow' : _weekdays[date.weekday - 1];
      return (dayLabel: label, item: day.classes.first);
    }
    return null;
  }

  static HomeWidgetView _dayOff(
    HomeWidgetState state,
    String label,
    String title,
    HomeWidgetUpcoming? upcoming,
    DateTime midnight,
  ) => HomeWidgetView(
    state: state,
    label: label,
    title: title,
    // The title says today is over; this line is when the next class is.
    time: upcoming == null
        ? 'Nothing else this week'
        : '${upcoming.dayLabel} · ${formatTime(upcoming.item.start)}',
    meta: upcoming == null
        ? ''
        : [
            upcoming.item.subject,
            upcoming.item.room,
          ].where((part) => part.isNotEmpty).join(' · '),
    badge: null,
    laterToday: const [],
    upcoming: upcoming,
    accentColor: upcoming?.item.color,
    nextRefresh: midnight,
  );

  static HomeWidgetView _message(
    HomeWidgetState state,
    String label,
    String title,
    String time,
    DateTime midnight,
  ) => HomeWidgetView(
    state: state,
    label: label,
    title: title,
    time: time,
    meta: '',
    badge: null,
    laterToday: const [],
    upcoming: null,
    nextRefresh: midnight,
  );

  static DateTime _at(DateTime day, int minutes) =>
      DateTime(day.year, day.month, day.day, 0, minutes);

  static DateTime _min(DateTime a, DateTime b) => a.isBefore(b) ? a : b;

  static bool _sameDate(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  static const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
}
