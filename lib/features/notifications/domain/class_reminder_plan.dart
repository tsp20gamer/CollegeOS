import 'package:college_os/core/database/database_enums.dart';
import 'package:college_os/core/services/notifications/notification_models.dart';
import 'package:college_os/features/attendance/domain/attendance_engine.dart';
import 'package:college_os/features/notifications/domain/class_reminder_preset.dart';
import 'package:college_os/features/semesters/domain/semester_repository.dart';
import 'package:college_os/features/subjects/domain/subject_repository.dart';
import 'package:college_os/features/timetable/domain/timetable_repository.dart';
import 'package:intl/intl.dart';

/// Projects class reminders into Android alarms over a rolling window.
///
/// Every eligible occurrence in the next [classReminderHorizonDays] days gets
/// its own alarm with a stable id (see [classReminderOccurrenceKey]), so
/// reminders keep arriving even when CollegeOS is not opened for days. The
/// projection reads the same day model attendance uses, so holidays,
/// college-closed days, cancelled classes, one-day exceptions, archived
/// subjects and semester breaks are all respected without a second calendar.
/// The window is rebuilt whenever the app runs, which is what keeps a stale
/// projection from firing after the timetable changes.
abstract final class ClassReminderPlan {
  static List<CollegeOsNotification> next({
    required AttendanceEngineSnapshot snapshot,
    required Semester semester,
    required Iterable<TimetableEntry> entries,
    required DateTime now,
    int horizonDays = classReminderHorizonDays,
    int maxReminders = maxScheduledClassReminders,
  }) {
    final entryById = <int, TimetableEntry>{};
    for (final entry in entries) {
      if (entry.reminderMinutesBefore == null) continue;
      entryById[entry.id] = entry;
    }
    if (entryById.isEmpty) return const [];

    final subjectsById = {
      for (final subject in snapshot.subjects)
        if (!subject.isArchived) subject.id: subject,
    };
    final today = DateTime(now.year, now.month, now.day);
    final semesterStart = DateTime(
      semester.startDate.year,
      semester.startDate.month,
      semester.startDate.day,
    );
    final semesterEnd = DateTime(
      semester.endDate.year,
      semester.endDate.month,
      semester.endDate.day,
    );
    // Deliveries are kept inside the window; class dates may sit a little
    // beyond it because a reminder can lead its class by up to a week.
    final deliveryLimit = DateTime(
      today.year,
      today.month,
      today.day + horizonDays,
    );
    final leadDays = (maxClassReminderLeadMinutes / Duration.minutesPerDay)
        .ceil();
    final horizon = DateTime(
      today.year,
      today.month,
      today.day + horizonDays + leadDays,
    );
    final lastDay = horizon.isBefore(semesterEnd) ? horizon : semesterEnd;
    final firstDay = today.isBefore(semesterStart) ? semesterStart : today;
    if (firstDay.isAfter(lastDay)) return const [];

    final scheduled = <int, CollegeOsNotification>{};
    for (
      var date = firstDay;
      !date.isAfter(lastDay);
      date = DateTime(date.year, date.month, date.day + 1)
    ) {
      final day = AttendanceScheduleEngine.day(
        snapshot: snapshot,
        semester: semester,
        date: date,
      );
      // A holiday or college-closed day has no class to remind about.
      if (day.state == AttendanceDayState.holiday ||
          day.state == AttendanceDayState.collegeClosed) {
        continue;
      }
      for (final session in day.sessions) {
        final entryId = session.timetableEntryId;
        if (entryId == null ||
            session.status == ClassAttendanceStatus.cancelled) {
          continue;
        }
        final entry = entryById[entryId];
        if (entry == null) continue;
        final subject = subjectsById[session.subject.id];
        if (subject == null) continue;
        final delivery = DateTime(
          date.year,
          date.month,
          date.day,
          0,
          session.startTime - entry.reminderMinutesBefore!,
        );
        // A reminder that already passed does not block later occurrences.
        if (!delivery.isAfter(now) || !delivery.isBefore(deliveryLimit)) {
          continue;
        }
        final int key;
        try {
          key = classReminderOccurrenceKey(entryId, date);
        } on ArgumentError {
          continue;
        }
        scheduled.putIfAbsent(
          key,
          () => (
            type: NotificationEntityType.classReminder,
            entityId: key,
            title: subject.name,
            body: _body(session, entry, subject),
            scheduledAt: delivery,
          ),
        );
      }
    }
    final notifications = scheduled.values.toList()
      ..sort((a, b) => a.scheduledAt.compareTo(b.scheduledAt));
    return notifications.length > maxReminders
        ? notifications.sublist(0, maxReminders)
        : List.unmodifiable(notifications);
  }

  /// A quiet reminder to open CollegeOS shortly before the scheduled window
  /// runs out, or `null` when no class reminder is scheduled.
  ///
  /// Each launch pushes it forward again, so it is only ever seen by someone
  /// who has not opened the app for most of the window. Tapping it opens the
  /// timetable, which tops the window back up.
  static CollegeOsNotification? refreshNudge({
    required List<CollegeOsNotification> reminders,
    required DateTime now,
    int horizonDays = classReminderHorizonDays,
  }) {
    if (reminders.isEmpty) return null;
    final last = reminders
        .map((reminder) => reminder.scheduledAt)
        .reduce((a, b) => a.isAfter(b) ? a : b);
    // Two days before the window ends, in the evening.
    var at = DateTime(now.year, now.month, now.day + horizonDays - 2, 19);
    final beforeLast = last.subtract(const Duration(days: 1));
    if (beforeLast.isBefore(at)) at = beforeLast;
    if (!at.isAfter(now)) return null;
    return (
      type: NotificationEntityType.classReminder,
      entityId: classReminderRefreshKey,
      title: 'Keep class reminders coming',
      body:
          'Open CollegeOS once so it can schedule your next two weeks of '
          'class reminders.',
      scheduledAt: at,
    );
  }

  static String _body(
    ProjectedClassSession session,
    TimetableEntry entry,
    Subject subject,
  ) {
    final start = DateFormat.jm().format(
      DateTime(2000, 1, 1, session.startTime ~/ 60, session.startTime % 60),
    );
    final room = (entry.room.trim().isNotEmpty ? entry.room : subject.room)
        .trim();
    return room.isEmpty ? 'Starts at $start' : 'Starts at $start • $room';
  }
}
