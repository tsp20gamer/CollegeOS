import 'package:college_os/core/database/database_enums.dart';
import 'package:college_os/features/attendance/domain/attendance_engine.dart';
import 'package:college_os/features/home_widget/domain/home_widget_projection.dart';
import 'package:college_os/features/subjects/domain/subject_repository.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2026, 8, 13, 10, 0);
  final maths = _subject(1, 'Mathematics', room: 'A-101');
  final physics = _subject(2, 'Physics', room: '', color: 0xFFF59E0B);

  group('schedule', () {
    test('carries today and the following days for the widget', () {
      final projection = HomeWidgetProjectionBuilder.build(
        now: now,
        hasTimetable: true,
        days: [
          _day(DateTime(2026, 8, 13), AttendanceDayState.partial, [
            _session(physics, ClassAttendanceStatus.unmarked, 690, entry: 7),
            _session(maths, ClassAttendanceStatus.present, 570, entry: 3),
            _session(maths, ClassAttendanceStatus.cancelled, 630, entry: 4),
          ]),
          _day(DateTime(2026, 8, 14), AttendanceDayState.holiday, [
            _session(maths, ClassAttendanceStatus.unmarked, 570),
          ], note: 'Independence Day'),
          _day(DateTime(2026, 8, 15), AttendanceDayState.noClasses, const []),
          _day(
            DateTime(2026, 8, 16),
            AttendanceDayState.collegeClosed,
            const [],
          ),
          _day(
            DateTime(2026, 8, 17),
            AttendanceDayState.outsideSemester,
            const [],
          ),
        ],
        attendanceDay: null,
        entryRooms: const {3: 'B-204', 7: ''},
      );

      final days = projection.schedule.days;
      expect(projection.schedule.hasTimetable, isTrue);
      expect(days.map((day) => day.kind), [
        HomeWidgetDayKind.classes,
        HomeWidgetDayKind.holiday,
        HomeWidgetDayKind.free,
        HomeWidgetDayKind.closed,
        HomeWidgetDayKind.outside,
      ]);
      // Cancelled class dropped, sorted by start, entry room beats subject.
      expect(days.first.classes, const [
        HomeWidgetClass(
          start: 570,
          end: 630,
          subject: 'Mathematics',
          room: 'B-204',
          color: 0xFF4758D6,
        ),
        HomeWidgetClass(
          start: 690,
          end: 750,
          subject: 'Physics',
          room: '',
          color: 0xFFF59E0B,
        ),
      ]);
      expect(days[1].note, 'Independence Day');
      expect(days[1].classes, isEmpty);
      expect(projection.dateKey, '2026-08-13');
    });

    test('keeps at most a week and a day', () {
      final projection = HomeWidgetProjectionBuilder.build(
        now: now,
        hasTimetable: true,
        days: [
          for (var i = 0; i < 12; i++)
            _day(DateTime(2026, 8, 13 + i), AttendanceDayState.noClasses, []),
        ],
        attendanceDay: null,
      );
      expect(projection.schedule.days, hasLength(homeWidgetScheduleDays));
    });

    test('round-trips through the JSON the Android widget reads', () {
      final schedule = HomeWidgetSchedule(
        hasTimetable: true,
        days: [
          HomeWidgetDay(
            date: DateTime(2026, 8, 13),
            kind: HomeWidgetDayKind.classes,
            classes: const [
              HomeWidgetClass(
                start: 570,
                end: 620,
                subject: 'Data Structures',
                room: 'B-204',
                color: 0xFF8B7CF6,
              ),
            ],
          ),
          HomeWidgetDay(
            date: DateTime(2026, 8, 14),
            kind: HomeWidgetDayKind.holiday,
            note: 'Diwali',
          ),
        ],
      );
      final encoded = schedule.encode();
      expect(encoded, contains('"v":$homeWidgetScheduleVersion'));
      expect(encoded, contains('"d":"2026-08-13"'));
      expect(encoded, contains('"k":4287331574'));

      final decoded = HomeWidgetSchedule.decode(encoded)!;
      expect(decoded.hasTimetable, isTrue);
      expect(decoded.days.first.date, DateTime(2026, 8, 13));
      expect(
        decoded.days.first.classes.single,
        schedule.days.first.classes.single,
      );
      expect(decoded.days.last.kind, HomeWidgetDayKind.holiday);
      expect(decoded.days.last.note, 'Diwali');
    });

    test('ignores a missing, broken or other-version payload', () {
      expect(HomeWidgetSchedule.decode(null), isNull);
      expect(HomeWidgetSchedule.decode(''), isNull);
      expect(HomeWidgetSchedule.decode('{not json'), isNull);
      expect(HomeWidgetSchedule.decode('{"v":1,"days":[]}'), isNull);
      expect(HomeWidgetSchedule.decode('{"v":2,"days":"x"}'), isNull);
    });

    test('fingerprint ignores the clock within a day', () {
      HomeWidgetProjection at(DateTime time) =>
          HomeWidgetProjectionBuilder.build(
            now: time,
            hasTimetable: true,
            days: [
              _day(DateTime(2026, 8, 13), AttendanceDayState.unmarked, [
                _session(maths, ClassAttendanceStatus.unmarked, 570),
              ]),
            ],
            attendanceDay: null,
          );
      expect(
        at(DateTime(2026, 8, 13, 9)).fingerprint,
        at(DateTime(2026, 8, 13, 14, 37)).fingerprint,
      );
    });
  });

  group('attendance', () {
    test('summarises mixed attendance', () {
      final projection = HomeWidgetProjectionBuilder.build(
        now: now,
        hasTimetable: true,
        days: const [],
        attendanceDay: _day(now, AttendanceDayState.partial, [
          _session(maths, ClassAttendanceStatus.present, 570),
          _session(maths, ClassAttendanceStatus.absent, 630),
          _session(maths, ClassAttendanceStatus.unmarked, 690),
          _session(maths, ClassAttendanceStatus.cancelled, 750),
        ]),
      );

      expect(projection.attendanceSummary, '1 present · 1 absent');
      expect(projection.attendanceMeta, '1 unmarked · 1 cancelled');
      expect(projection.attendanceStatus, '1 pending');
      expect(projection.attendanceProgress, 67);
    });

    test('reports no active semester', () {
      final projection = HomeWidgetProjectionBuilder.build(
        now: now,
        hasTimetable: false,
        days: const [],
        attendanceDay: null,
      );
      expect(projection.attendanceSummary, 'No active semester');
      expect(projection.schedule.hasTimetable, isFalse);
    });

    test('holiday is not counted', () {
      final projection = HomeWidgetProjectionBuilder.build(
        now: now,
        hasTimetable: true,
        days: const [],
        attendanceDay: _day(now, AttendanceDayState.holiday, [
          _session(maths, ClassAttendanceStatus.absent, 570),
        ], note: 'Independence Day'),
      );
      expect(projection.attendanceSummary, 'Holiday');
      expect(projection.attendanceStatus, 'Holiday');
      expect(projection.attendanceProgress, 100);
      expect(projection.attendanceMeta, 'Independence Day');
    });
  });
}

Subject _subject(
  int id,
  String name, {
  String room = 'A-101',
  int color = 0xFF4758D6,
}) => (
  id: id,
  semesterId: 1,
  name: name,
  shortCode: name.substring(0, 3).toUpperCase(),
  professor: 'Dr Rao',
  room: room,
  attendanceTarget: 0.75,
  displayColor: color,
  isArchived: false,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

AttendanceDay _day(
  DateTime date,
  AttendanceDayState state,
  List<ProjectedClassSession> sessions, {
  String? note,
}) => AttendanceDay(
  date: date,
  state: state,
  sessions: sessions,
  override: note == null
      ? null
      : (
          id: 1,
          semesterId: 1,
          date: date,
          type: state == AttendanceDayState.collegeClosed
              ? CalendarDayOverrideType.collegeClosed
              : CalendarDayOverrideType.holiday,
          note: note,
        ),
  isInsideSemester: state != AttendanceDayState.outsideSemester,
);

ProjectedClassSession _session(
  Subject subject,
  ClassAttendanceStatus status,
  int startTime, {
  int? entry,
}) => ProjectedClassSession(
  date: DateTime(2026, 8, 13),
  subject: subject,
  startTime: startTime,
  endTime: startTime + 60,
  status: status,
  note: '',
  manuallyModified: false,
  timetableEntryId: entry,
);
