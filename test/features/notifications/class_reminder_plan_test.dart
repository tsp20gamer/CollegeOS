import 'package:college_os/core/database/database_enums.dart';
import 'package:college_os/core/services/notifications/notification_models.dart';
import 'package:college_os/features/attendance/domain/attendance_engine.dart';
import 'package:college_os/features/notifications/domain/class_reminder_plan.dart';
import 'package:college_os/features/notifications/domain/class_reminder_preset.dart';
import 'package:college_os/features/semesters/domain/semester_repository.dart';
import 'package:college_os/features/subjects/domain/subject_repository.dart';
import 'package:college_os/features/timetable/domain/timetable_repository.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // Monday, inside the semester.
  final now = DateTime(2026, 8, 10, 7, 30);

  test('projects every occurrence in the window and nothing else', () {
    final reminders = _plan(
      now: now,
      entries: [
        _entry(id: 1, weekday: DateTime.monday, start: 9 * 60, lead: 10),
        _entry(id: 2, weekday: DateTime.wednesday, start: 10 * 60, lead: 30),
        // No reminder chosen: never projected.
        _entry(id: 3, weekday: DateTime.tuesday, start: 11 * 60, lead: null),
      ],
    );

    // Two weeks of a Monday and a Wednesday class.
    expect(reminders, hasLength(4));
    expect(reminders.map((item) => classReminderEntryIdOf(item.entityId)), [
      1,
      2,
      1,
      2,
    ]);
    expect(
      reminders.every(
        (item) => item.type == NotificationEntityType.classReminder,
      ),
      isTrue,
    );
    final first = reminders.first;
    expect(first.scheduledAt, DateTime(2026, 8, 10, 8, 50));
    expect(first.title, 'Algorithms');
    // The locale's time format supplies its own separator space, so the test
    // pins the start time and the room instead of the exact spacing.
    expect(first.body, startsWith('Starts at 9:00'));
    expect(first.body, endsWith('• A-1'));
    expect(reminders.map((item) => item.scheduledAt), [
      DateTime(2026, 8, 10, 8, 50),
      DateTime(2026, 8, 12, 9, 30),
      DateTime(2026, 8, 17, 8, 50),
      DateTime(2026, 8, 19, 9, 30),
    ]);
  });

  test('skips holidays and college closures to the next occurrence', () {
    final reminders = _plan(
      now: now,
      entries: [
        _entry(id: 1, weekday: DateTime.monday, start: 9 * 60, lead: 10),
      ],
      overrides: [
        (
          id: 1,
          semesterId: 1,
          date: DateTime(2026, 8, 10),
          type: CalendarDayOverrideType.holiday,
          note: 'Holiday',
        ),
        (
          id: 2,
          semesterId: 1,
          date: DateTime(2026, 8, 17),
          type: CalendarDayOverrideType.collegeClosed,
          note: 'Closure',
        ),
      ],
    );

    expect(
      reminders,
      isEmpty,
      reason: 'both Mondays in the two-week window are skipped',
    );
  });

  test('a holiday skips only its own day', () {
    final reminders = _plan(
      now: now,
      entries: [
        _entry(id: 1, weekday: DateTime.monday, start: 9 * 60, lead: 10),
        _entry(id: 2, weekday: DateTime.tuesday, start: 9 * 60, lead: 10),
      ],
      overrides: [
        (
          id: 1,
          semesterId: 1,
          date: DateTime(2026, 8, 10),
          type: CalendarDayOverrideType.holiday,
          note: 'Holiday',
        ),
      ],
      horizonDays: 21,
    );

    expect(reminders.map((item) => item.scheduledAt), [
      DateTime(2026, 8, 11, 8, 50),
      DateTime(2026, 8, 17, 8, 50),
      DateTime(2026, 8, 18, 8, 50),
      DateTime(2026, 8, 24, 8, 50),
      DateTime(2026, 8, 25, 8, 50),
    ]);
  });

  test('skips a cancelled class and keeps every other occurrence', () {
    final reminders = _plan(
      now: now,
      entries: [
        _entry(id: 1, weekday: DateTime.monday, start: 9 * 60, lead: 10),
      ],
      attendance: [
        (
          id: 1,
          semesterId: 1,
          timetableEntryId: 1,
          subjectId: 1,
          date: DateTime(2026, 8, 10),
          startTime: 9 * 60,
          endTime: 10 * 60,
          status: ClassAttendanceStatus.cancelled,
          note: '',
          manuallyModified: false,
          createdAt: DateTime.utc(2026, 8, 10),
          updatedAt: DateTime.utc(2026, 8, 10),
        ),
      ],
    );

    expect(reminders, hasLength(1));
    expect(reminders.single.scheduledAt, DateTime(2026, 8, 17, 8, 50));
  });

  test('moves to the next occurrence once a reminder is in the past', () {
    final reminders = _plan(
      // Monday 09:05, so today's 08:50 reminder is gone.
      now: DateTime(2026, 8, 10, 9, 5),
      entries: [
        _entry(id: 1, weekday: DateTime.monday, start: 9 * 60, lead: 10),
      ],
    );

    expect(reminders.single.scheduledAt, DateTime(2026, 8, 17, 8, 50));
  });

  test('supports at-start and long custom lead times', () {
    final reminders = _plan(
      now: now,
      entries: [
        _entry(id: 1, weekday: DateTime.monday, start: 9 * 60, lead: 0),
        _entry(
          id: 2,
          weekday: DateTime.wednesday,
          start: 9 * 60,
          lead: 24 * 60,
        ),
      ],
    );

    expect(
      reminders
          .firstWhere((item) => classReminderEntryIdOf(item.entityId) == 1)
          .scheduledAt,
      DateTime(2026, 8, 10, 9),
    );
    expect(
      reminders
          .firstWhere((item) => classReminderEntryIdOf(item.entityId) == 2)
          .scheduledAt,
      DateTime(2026, 8, 11, 9),
      reason: 'a one-day lead is scheduled the previous morning',
    );
  });

  test('ignores archived subjects and classes past the semester end', () {
    final entry = _entry(
      id: 1,
      weekday: DateTime.friday,
      start: 9 * 60,
      lead: 10,
    );

    expect(_plan(now: now, entries: [entry], archived: true), isEmpty);

    expect(
      _plan(
        now: DateTime(2026, 8, 13, 7, 30),
        entries: [entry],
        semesterEnd: DateTime(2026, 8, 13),
      ),
      isEmpty,
      reason: 'the semester ends on Thursday, so Friday has no class',
    );
  });

  test('keeps the lookahead bounded while a long closure lasts', () {
    final closures = [
      for (var day = 0; day <= maxClassReminderLookaheadDays; day++)
        (
          id: day + 1,
          semesterId: 1,
          date: DateTime(2026, 8, 10).add(Duration(days: day)),
          type: CalendarDayOverrideType.holiday,
          note: 'Closure',
        ),
    ];

    expect(
      _plan(
        now: now,
        entries: [
          _entry(id: 1, weekday: DateTime.monday, start: 9 * 60, lead: 10),
        ],
        overrides: closures,
      ),
      isEmpty,
      reason: 'the next eligible occurrence is rebuilt on the next app run',
    );
  });

  test('the window follows the horizon and the semester end', () {
    final entries = [
      _entry(id: 1, weekday: DateTime.monday, start: 9 * 60, lead: 10),
    ];
    expect(_plan(now: now, entries: entries), hasLength(2));
    expect(_plan(now: now, entries: entries, horizonDays: 7), hasLength(1));
    expect(
      _plan(now: now, entries: entries, horizonDays: 28),
      hasLength(4),
      reason: 'the semester ends on Monday 31 August',
    );
  });

  test('every occurrence gets its own stable, collision-free id', () {
    // A dense week: six classes a day, Monday to Saturday, plus one entry with
    // a very large database id.
    final entries = [
      for (var day = DateTime.monday; day <= DateTime.saturday; day++)
        for (var slot = 0; slot < 6; slot++)
          _entry(
            id: (day - 1) * 6 + slot + 1,
            weekday: day,
            start: 8 * 60 + slot * 60,
            lead: 15,
          ),
      _entry(id: 30000000, weekday: DateTime.sunday, start: 10 * 60, lead: 10),
    ];
    final reminders = _plan(now: now, entries: entries, horizonDays: 21);
    final ids = [
      for (final reminder in reminders)
        notificationId(reminder.type, reminder.entityId),
    ];
    expect(ids.toSet(), hasLength(ids.length));
    for (final id in ids) {
      expect(id, greaterThan(classReminderNotificationIdBase));
      expect(id, lessThan(2147483000), reason: 'below the test ids');
    }
    final refresh = notificationId(
      NotificationEntityType.classReminder,
      classReminderRefreshKey,
    );
    expect(ids, isNot(contains(refresh)));

    // Recomputing later the same day keeps each occurrence's id, so Android
    // replaces alarms in place instead of stacking duplicates.
    final later = _plan(
      now: now.add(const Duration(minutes: 20)),
      entries: entries,
      horizonDays: 21,
    );
    final byTime = {
      for (final reminder in reminders) reminder.scheduledAt: reminder.entityId,
    };
    for (final reminder in later) {
      expect(byTime[reminder.scheduledAt], reminder.entityId);
    }
  });

  test('occurrence keys round-trip and differ day to day', () {
    final keys = {
      for (var day = 0; day < classReminderOccurrenceSpan; day++)
        classReminderOccurrenceKey(5, DateTime(2026, 8, 10 + day)),
    };
    expect(keys, hasLength(classReminderOccurrenceSpan));
    expect(keys.map(classReminderEntryIdOf).toSet(), {5});
    expect(classReminderEntryIdOf(classReminderRefreshKey), isNull);
  });

  test('keeps only the soonest reminders when the cap is reached', () {
    final reminders = _plan(
      now: now,
      entries: [
        for (var day = DateTime.monday; day <= DateTime.friday; day++)
          _entry(id: day, weekday: day, start: 9 * 60, lead: 10),
      ],
      maxReminders: 3,
    );
    expect(reminders.map((item) => item.scheduledAt), [
      DateTime(2026, 8, 10, 8, 50),
      DateTime(2026, 8, 11, 8, 50),
      DateTime(2026, 8, 12, 8, 50),
    ]);
  });

  test('a refresh nudge lands before the window runs out', () {
    final reminders = _plan(
      now: now,
      entries: [
        _entry(id: 1, weekday: DateTime.monday, start: 9 * 60, lead: 10),
        _entry(id: 2, weekday: DateTime.friday, start: 9 * 60, lead: 10),
      ],
    );
    final nudge = ClassReminderPlan.refreshNudge(
      reminders: reminders,
      now: now,
    );
    expect(nudge, isNotNull);
    expect(nudge!.entityId, classReminderRefreshKey);
    expect(nudge.type, NotificationEntityType.classReminder);
    // Two days before the window closes (22 August, 7 pm), pulled earlier to
    // a day before the last scheduled reminder (Friday 21 August, 8:50).
    expect(nudge.scheduledAt, DateTime(2026, 8, 20, 8, 50));
    expect(nudge.scheduledAt.isBefore(reminders.last.scheduledAt), isTrue);

    expect(
      ClassReminderPlan.refreshNudge(reminders: const [], now: now),
      isNull,
    );
  });
}

List<CollegeOsNotification> _plan({
  required DateTime now,
  required List<TimetableEntry> entries,
  List<ExplicitClassAttendance> attendance = const [],
  List<DayOverride> overrides = const [],
  bool archived = false,
  DateTime? semesterEnd,
  int horizonDays = classReminderHorizonDays,
  int maxReminders = maxScheduledClassReminders,
}) => ClassReminderPlan.next(
  snapshot: AttendanceEngineSnapshot(
    subjects: [_subject(archived: archived)],
    timetable: [
      for (final entry in entries)
        (
          id: entry.id,
          semesterId: entry.semesterId,
          subjectId: entry.subjectId,
          weekday: entry.weekday,
          startTime: entry.startTime,
          endTime: entry.endTime,
          effectiveFrom: null,
          effectiveUntil: null,
        ),
    ],
    attendance: attendance,
    overrides: overrides,
  ),
  semester: semesterEnd == null ? _semester : _semesterEnding(semesterEnd),
  entries: entries,
  now: now,
  horizonDays: horizonDays,
  maxReminders: maxReminders,
);

Subject _subject({required bool archived}) => (
  id: 1,
  semesterId: 1,
  name: 'Algorithms',
  shortCode: 'CS201',
  professor: 'Dr Rao',
  room: 'A-1',
  attendanceTarget: 0.75,
  displayColor: 0xFF2563EB,
  isArchived: archived,
  createdAt: DateTime.utc(2026, 8, 1),
  updatedAt: DateTime.utc(2026, 8, 1),
);

TimetableEntry _entry({
  required int id,
  required int weekday,
  required int start,
  required int? lead,
}) => (
  id: id,
  semesterId: 1,
  subjectId: 1,
  weekday: weekday,
  startTime: start,
  endTime: start + 60,
  room: '',
  note: '',
  reminderMinutesBefore: lead,
);

final Semester _semester = (
  id: 1,
  name: 'Semester 1',
  semesterNumber: 1,
  academicYear: '2026-2027',
  startDate: DateTime(2026, 8, 1),
  endDate: DateTime(2026, 8, 31),
  isActive: true,
  createdAt: DateTime.utc(2026, 8, 1),
  updatedAt: DateTime.utc(2026, 8, 1),
);

Semester _semesterEnding(DateTime endDate) => (
  id: _semester.id,
  name: _semester.name,
  semesterNumber: _semester.semesterNumber,
  academicYear: _semester.academicYear,
  startDate: _semester.startDate,
  endDate: endDate,
  isActive: _semester.isActive,
  createdAt: _semester.createdAt,
  updatedAt: _semester.updatedAt,
);
