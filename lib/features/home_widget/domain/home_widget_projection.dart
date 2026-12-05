import 'dart:convert';

import 'package:college_os/core/database/database_enums.dart';
import 'package:college_os/features/attendance/domain/attendance_engine.dart';

/// Days of timetable the home-screen widget carries.
///
/// The widget works out "now", "in 25 min" and the rest of the day by itself
/// from this data (see CollegeOsHomeWidgetProvider.kt), so it keeps advancing
/// through the day, and through the next week, even if CollegeOS is not
/// opened again.
const int homeWidgetScheduleDays = 8;

/// Version of the `widget_schedule` JSON. The Android widget ignores a
/// payload with a different version and asks the student to open CollegeOS.
const int homeWidgetScheduleVersion = 2;

/// What a day looks like to the widget.
enum HomeWidgetDayKind {
  /// Classes are scheduled (cancelled ones already removed).
  classes('classes'),

  /// Inside the semester, nothing scheduled.
  free('free'),
  holiday('holiday'),
  closed('closed'),

  /// Before or after the active semester.
  outside('outside');

  const HomeWidgetDayKind(this.wire);

  final String wire;

  static HomeWidgetDayKind fromWire(String? value) => values.firstWhere(
    (kind) => kind.wire == value,
    orElse: () => HomeWidgetDayKind.free,
  );
}

/// One class as the widget shows it.
final class HomeWidgetClass {
  const HomeWidgetClass({
    required this.start,
    required this.end,
    required this.subject,
    required this.room,
    required this.color,
  });

  /// Minutes after local midnight.
  final int start;
  final int end;
  final String subject;
  final String room;

  /// Subject colour, ARGB.
  final int color;

  Map<String, Object> toJson() => {
    's': start,
    'e': end,
    't': subject,
    'r': room,
    'k': color,
  };

  static HomeWidgetClass fromJson(Map<String, Object?> json) => HomeWidgetClass(
    start: (json['s'] as num?)?.toInt() ?? 0,
    end: (json['e'] as num?)?.toInt() ?? 0,
    subject: json['t'] as String? ?? '',
    room: json['r'] as String? ?? '',
    color: (json['k'] as num?)?.toInt() ?? 0xFF60A5FA,
  );

  @override
  bool operator ==(Object other) =>
      other is HomeWidgetClass &&
      other.start == start &&
      other.end == end &&
      other.subject == subject &&
      other.room == room &&
      other.color == color;

  @override
  int get hashCode => Object.hash(start, end, subject, room, color);
}

final class HomeWidgetDay {
  const HomeWidgetDay({
    required this.date,
    required this.kind,
    this.note = '',
    this.classes = const [],
  });

  /// Local date (time ignored).
  final DateTime date;
  final HomeWidgetDayKind kind;

  /// Holiday / closure note, if the student wrote one.
  final String note;

  /// Sorted by start time.
  final List<HomeWidgetClass> classes;

  Map<String, Object> toJson() => {
    'd': homeWidgetDateKey(date),
    'k': kind.wire,
    if (note.isNotEmpty) 'n': note,
    'c': [for (final item in classes) item.toJson()],
  };

  static HomeWidgetDay fromJson(Map<String, Object?> json) => HomeWidgetDay(
    date: DateTime.parse(json['d']! as String),
    kind: HomeWidgetDayKind.fromWire(json['k'] as String?),
    note: json['n'] as String? ?? '',
    classes: [
      for (final item in (json['c'] as List<Object?>? ?? const []))
        HomeWidgetClass.fromJson((item! as Map).cast<String, Object?>()),
    ],
  );
}

/// The timetable the widget renders from: today plus the following days.
final class HomeWidgetSchedule {
  const HomeWidgetSchedule({required this.hasTimetable, required this.days});

  /// False until the active semester has at least one class.
  final bool hasTimetable;
  final List<HomeWidgetDay> days;

  String encode() => jsonEncode({
    'v': homeWidgetScheduleVersion,
    'timetable': hasTimetable,
    'days': [for (final day in days) day.toJson()],
  });

  /// Reads [encode]'s output; `null` for a missing or foreign payload.
  static HomeWidgetSchedule? decode(String? source) {
    if (source == null || source.isEmpty) return null;
    try {
      final json = (jsonDecode(source) as Map).cast<String, Object?>();
      if (json['v'] != homeWidgetScheduleVersion) return null;
      return HomeWidgetSchedule(
        hasTimetable: json['timetable'] == true,
        days: [
          for (final day in (json['days'] as List<Object?>? ?? const []))
            HomeWidgetDay.fromJson((day! as Map).cast<String, Object?>()),
        ],
      );
    } on FormatException {
      return null;
    } on TypeError {
      return null;
    }
  }
}

/// Everything Flutter hands the Android widget.
final class HomeWidgetProjection {
  const HomeWidgetProjection({
    required this.schedule,
    required this.attendanceTitle,
    required this.attendanceSummary,
    required this.attendanceMeta,
    required this.attendanceStatus,
    required this.attendanceProgress,
    required this.dateKey,
  });

  final HomeWidgetSchedule schedule;
  final String attendanceTitle;
  final String attendanceSummary;
  final String attendanceMeta;
  final String attendanceStatus;
  final int attendanceProgress;
  final String dateKey;

  Map<String, String> get values => {
    'widget_schedule': schedule.encode(),
    'widget_attendance_title': attendanceTitle,
    'widget_attendance_summary': attendanceSummary,
    'widget_attendance_meta': attendanceMeta,
    'widget_attendance_status': attendanceStatus,
    'widget_attendance_progress': '$attendanceProgress',
    'widget_date_key': dateKey,
  };

  /// Changes only when what the widget shows changes (not every minute), so
  /// the app writes to the widget on a timetable edit, a new day or a newly
  /// marked class, and not on every clock tick.
  String get fingerprint =>
      values.entries.map((entry) => '${entry.key}=${entry.value}').join('|');
}

abstract final class HomeWidgetProjectionBuilder {
  /// [days] are the attendance-engine days from today onward (holidays,
  /// closures, cancellations and one-day classes already applied); the first
  /// [homeWidgetScheduleDays] are used. [entryRooms] maps a timetable entry id
  /// to the room typed on that entry, which wins over the subject's room.
  static HomeWidgetProjection build({
    required DateTime now,
    required bool hasTimetable,
    required List<AttendanceDay> days,
    required AttendanceDay? attendanceDay,
    Map<int, String> entryRooms = const {},
  }) {
    final attendance = _attendance(attendanceDay);
    return HomeWidgetProjection(
      schedule: HomeWidgetSchedule(
        hasTimetable: hasTimetable,
        days: [
          for (final day in days.take(homeWidgetScheduleDays))
            _day(day, entryRooms),
        ],
      ),
      attendanceTitle: attendance.$1,
      attendanceSummary: attendance.$2,
      attendanceMeta: attendance.$3,
      attendanceStatus: attendance.$4,
      attendanceProgress: attendance.$5,
      dateKey: homeWidgetDateKey(now),
    );
  }

  static HomeWidgetDay _day(AttendanceDay day, Map<int, String> entryRooms) {
    final date = DateTime(day.date.year, day.date.month, day.date.day);
    final note = day.override?.note.trim() ?? '';
    switch (day.state) {
      case AttendanceDayState.holiday:
        return HomeWidgetDay(
          date: date,
          kind: HomeWidgetDayKind.holiday,
          note: note,
        );
      case AttendanceDayState.collegeClosed:
        return HomeWidgetDay(
          date: date,
          kind: HomeWidgetDayKind.closed,
          note: note,
        );
      case AttendanceDayState.outsideSemester:
        return HomeWidgetDay(date: date, kind: HomeWidgetDayKind.outside);
      default:
        break;
    }
    final classes =
        [
          for (final session in day.sessions)
            if (session.status != ClassAttendanceStatus.cancelled)
              HomeWidgetClass(
                start: session.startTime,
                end: session.endTime,
                subject: session.subject.name.trim(),
                room: _room(session, entryRooms),
                color: session.subject.displayColor,
              ),
        ]..sort((a, b) {
          final byStart = a.start.compareTo(b.start);
          return byStart != 0 ? byStart : a.end.compareTo(b.end);
        });
    return HomeWidgetDay(
      date: date,
      kind: classes.isEmpty
          ? HomeWidgetDayKind.free
          : HomeWidgetDayKind.classes,
      classes: classes,
    );
  }

  static String _room(
    ProjectedClassSession session,
    Map<int, String> entryRooms,
  ) {
    final entryRoom = session.timetableEntryId == null
        ? ''
        : entryRooms[session.timetableEntryId]?.trim() ?? '';
    return entryRoom.isNotEmpty ? entryRoom : session.subject.room.trim();
  }

  static (String, String, String, String, int) _attendance(AttendanceDay? day) {
    if (day == null) {
      return (
        'TODAY',
        'No active semester',
        'Open CollegeOS',
        'Unavailable',
        0,
      );
    }
    switch (day.state) {
      case AttendanceDayState.holiday:
        return (
          'TODAY',
          'Holiday',
          day.override?.note ?? 'No classes counted',
          'Holiday',
          100,
        );
      case AttendanceDayState.collegeClosed:
        return (
          'TODAY',
          'College closed',
          day.override?.note ?? 'No classes counted',
          'Closed',
          100,
        );
      case AttendanceDayState.noClasses:
        return (
          'TODAY',
          'No classes today',
          'Enjoy the open schedule',
          'Clear day',
          100,
        );
      case AttendanceDayState.outsideSemester:
        return (
          'TODAY',
          'Outside semester',
          'No attendance scheduled',
          'Outside semester',
          0,
        );
      default:
        break;
    }
    final present = _count(day, ClassAttendanceStatus.present);
    final absent = _count(day, ClassAttendanceStatus.absent);
    final cancelled = _count(day, ClassAttendanceStatus.cancelled);
    final unmarked = _count(day, ClassAttendanceStatus.unmarked);
    final summary = '$present present · $absent absent';
    final details = <String>[
      '$unmarked unmarked',
      if (cancelled > 0) '$cancelled cancelled',
    ].join(' · ');
    final eligible = present + absent + unmarked;
    final marked = present + absent;
    final progress = eligible == 0 ? 100 : (marked * 100 / eligible).round();
    final status = unmarked > 0
        ? '$unmarked pending'
        : switch (day.state) {
            AttendanceDayState.present => 'Fully present',
            AttendanceDayState.absent => 'Fully absent',
            AttendanceDayState.partial => 'Partial attendance',
            AttendanceDayState.unmarked => 'Not marked',
            _ => 'Today',
          };
    return ('TODAY\'S ATTENDANCE', summary, details, status, progress);
  }

  static int _count(AttendanceDay day, ClassAttendanceStatus status) =>
      day.sessions.where((session) => session.status == status).length;
}

String homeWidgetDateKey(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-'
    '${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';
