import 'package:college_os/features/home_widget/domain/home_widget_projection.dart';
import 'package:college_os/features/home_widget/domain/home_widget_timeline.dart';
import 'package:flutter_test/flutter_test.dart';

// Thu 13 Aug 2026.
final _today = DateTime(2026, 8, 13);

HomeWidgetClass _class(
  int start,
  int end,
  String subject, {
  String room = '',
}) => HomeWidgetClass(
  start: start,
  end: end,
  subject: subject,
  room: room,
  color: 0xFF8B7CF6,
);

final _ds = _class(600, 650, 'Data Structures', room: 'B-204');
final _de = _class(660, 710, 'Digital Electronics', room: 'Lab 2');
final _em = _class(720, 770, 'Engineering Maths', room: 'A-101');
final _tw = _class(870, 920, 'Technical Writing');

HomeWidgetSchedule _week({
  List<HomeWidgetClass>? today,
  HomeWidgetDayKind todayKind = HomeWidgetDayKind.classes,
  String note = '',
  List<HomeWidgetDay> later = const [],
}) => HomeWidgetSchedule(
  hasTimetable: true,
  days: [
    HomeWidgetDay(
      date: _today,
      kind: todayKind,
      note: note,
      classes: today ?? [_ds, _de, _em, _tw],
    ),
    ...later,
  ],
);

HomeWidgetDay _laterDay(int offset, List<HomeWidgetClass> classes) =>
    HomeWidgetDay(
      date: DateTime(2026, 8, 13 + offset),
      kind: classes.isEmpty
          ? HomeWidgetDayKind.free
          : HomeWidgetDayKind.classes,
      classes: classes,
    );

DateTime _at(int hour, int minute) => DateTime(2026, 8, 13, hour, minute);

void main() {
  group('next class', () {
    test('counts down and lists the rest of today', () {
      final view = HomeWidgetTimeline.resolve(_week(), _at(9, 35));
      expect(view.state, HomeWidgetState.next);
      expect(view.label, 'UP NEXT');
      expect(view.title, 'Data Structures');
      expect(view.time, '10:00 – 10:50 AM');
      expect(view.meta, 'B-204');
      expect(view.badge, 'in 25 min');
      expect(view.isLive, isFalse);
      expect(view.laterToday, [_de, _em, _tw]);
      expect((view.classesDone, view.classesToday), (0, 4));
      // Under an hour the countdown changes every minute.
      expect(view.nextRefresh, _at(9, 36));
    });

    test('rounds long waits down to 5 minutes and redraws when they drop', () {
      final view = HomeWidgetTimeline.resolve(_week(), _at(8, 16));
      expect(view.badge, 'in 1 h 40 min'); // really 1 h 44 min
      // Shows "1 h 40" until 99 minutes are left, at 8:21.
      expect(view.nextRefresh, _at(8, 21));
      expect(
        HomeWidgetTimeline.resolve(_week(), _at(8, 21)).badge,
        'in 1 h 35 min',
      );
      expect(HomeWidgetTimeline.resolve(_week(), _at(8, 0)).badge, 'in 2 h');
      expect(HomeWidgetTimeline.resolve(_week(), _at(9, 0)).badge, 'in 1 h');
      expect(
        HomeWidgetTimeline.resolve(_week(), _at(9, 0)).nextRefresh,
        _at(9, 1),
      );
      expect(HomeWidgetTimeline.resolve(_week(), _at(9, 59)).badge, 'in 1 min');
    });

    test('between classes points at the next one', () {
      final view = HomeWidgetTimeline.resolve(_week(), _at(10, 52));
      expect(view.title, 'Digital Electronics');
      expect(view.badge, 'in 8 min');
      expect(view.laterToday, [_em, _tw]);
      expect((view.classesDone, view.classesToday), (1, 4));
    });
  });

  group('class in progress', () {
    test('shows now until it ends', () {
      final view = HomeWidgetTimeline.resolve(_week(), _at(10, 10));
      expect(view.state, HomeWidgetState.current);
      expect(view.label, 'IN CLASS');
      expect(view.badge, 'now');
      expect(view.isLive, isTrue);
      expect(view.title, 'Data Structures');
      expect(view.laterToday, [_de, _em, _tw]);
      expect(view.nextRefresh, _at(10, 50));
    });

    test(
      'overlapping classes: the later-started one wins, refresh at next start',
      () {
        final lab = _class(600, 720, 'Physics Lab');
        final talk = _class(630, 660, 'Seminar');
        final view = HomeWidgetTimeline.resolve(
          _week(today: [lab, talk, _em]),
          _at(10, 15),
        );
        expect(view.title, 'Physics Lab');
        expect(view.nextRefresh, _at(10, 30));
        final later = HomeWidgetTimeline.resolve(
          _week(today: [lab, talk, _em]),
          _at(10, 40),
        );
        expect(later.title, 'Seminar');
        expect(later.laterToday, [_em]);
      },
    );

    test('a class that just ended is no longer now', () {
      final view = HomeWidgetTimeline.resolve(_week(), _at(10, 50));
      expect(view.state, HomeWidgetState.next);
      expect(view.title, 'Digital Electronics');
    });
  });

  group('empty states', () {
    test('no more classes today names tomorrow', () {
      final view = HomeWidgetTimeline.resolve(
        _week(
          later: [
            _laterDay(1, [_ds]),
          ],
        ),
        _at(16, 0),
      );
      expect(view.state, HomeWidgetState.doneForToday);
      expect(view.title, 'No more classes today');
      expect(view.time, 'Tomorrow · 10:00 AM');
      expect(view.meta, 'Data Structures · B-204');
      expect(view.badge, isNull);
      expect(view.laterToday, isEmpty);
      expect(view.nextRefresh, DateTime(2026, 8, 14));
    });

    test('skips free days and names the weekday', () {
      final view = HomeWidgetTimeline.resolve(
        _week(
          later: [
            _laterDay(1, const []),
            _laterDay(2, const []),
            _laterDay(4, [_tw]),
          ],
        ),
        _at(18, 0),
      );
      expect(view.time, 'Mon · 2:30 PM'); // 17 Aug 2026 is a Monday
      expect(view.meta, 'Technical Writing');
    });

    test('nothing else this week', () {
      final view = HomeWidgetTimeline.resolve(_week(), _at(18, 0));
      expect(view.time, 'Nothing else this week');
      expect(view.meta, '');
    });

    test('holiday uses its note', () {
      final view = HomeWidgetTimeline.resolve(
        _week(
          today: const [],
          todayKind: HomeWidgetDayKind.holiday,
          note: 'Independence Day',
          later: [
            _laterDay(1, [_ds]),
          ],
        ),
        _at(9, 0),
      );
      expect(view.state, HomeWidgetState.dayOff);
      expect(view.label, 'HOLIDAY');
      expect(view.title, 'Independence Day');
      expect(view.time, 'Tomorrow · 10:00 AM');
    });

    test('college closed and free days', () {
      expect(
        HomeWidgetTimeline.resolve(
          _week(today: const [], todayKind: HomeWidgetDayKind.closed),
          _at(9, 0),
        ).title,
        'College closed',
      );
      expect(
        HomeWidgetTimeline.resolve(
          _week(today: const [], todayKind: HomeWidgetDayKind.free),
          _at(9, 0),
        ).title,
        'No classes today',
      );
    });

    test('no timetable yet', () {
      final view = HomeWidgetTimeline.resolve(
        const HomeWidgetSchedule(hasTimetable: false, days: []),
        _at(9, 0),
      );
      expect(view.state, HomeWidgetState.noTimetable);
      expect(view.title, 'No timetable yet');
      expect(view.time, 'Tap to add your classes');
    });

    test('nothing written yet, or a week out of date', () {
      expect(
        HomeWidgetTimeline.resolve(null, _at(9, 0)).state,
        HomeWidgetState.notSetUp,
      );
      final stale = HomeWidgetTimeline.resolve(
        _week(),
        DateTime(2026, 8, 25, 9),
      );
      expect(stale.state, HomeWidgetState.stale);
      expect(stale.title, 'Open CollegeOS');
    });

    test('decoded payload resolves the same as the original', () {
      final schedule = _week(
        later: [
          _laterDay(1, [_ds]),
        ],
      );
      final decoded = HomeWidgetSchedule.decode(schedule.encode());
      for (final time in [_at(8, 16), _at(10, 10), _at(16, 0)]) {
        final a = HomeWidgetTimeline.resolve(schedule, time);
        final b = HomeWidgetTimeline.resolve(decoded, time);
        expect(
          [b.title, b.time, b.badge, b.nextRefresh],
          [a.title, a.time, a.badge, a.nextRefresh],
        );
      }
    });
  });

  test('time formatting', () {
    expect(HomeWidgetTimeline.formatRange(570, 620), '9:30 – 10:20 AM');
    expect(HomeWidgetTimeline.formatRange(690, 740), '11:30 AM – 12:20 PM');
    expect(HomeWidgetTimeline.formatRange(780, 830), '1:00 – 1:50 PM');
    expect(HomeWidgetTimeline.formatTime(0), '12:00 AM');
    expect(HomeWidgetTimeline.formatTime(720), '12:00 PM');
    expect(HomeWidgetTimeline.countdown(0), 'now');
    expect(HomeWidgetTimeline.countdown(59), 'in 59 min');
    expect(HomeWidgetTimeline.countdown(125), 'in 2 h 5 min');
  });

  test('the countdown never runs past midnight', () {
    final view = HomeWidgetTimeline.resolve(
      _week(today: [_class(1430, 1439, 'Night lab')]),
      _at(22, 0),
    );
    expect(view.badge, 'in 1 h 50 min');
    expect(view.nextRefresh.isAfter(DateTime(2026, 8, 14)), isFalse);
  });
}
