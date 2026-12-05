import 'dart:async';

import 'package:college_os/features/home_widget/data/college_home_widget_service.dart';
import 'package:college_os/features/home_widget/domain/home_widget_projection.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUp(() => debugDefaultTargetPlatformOverride = TargetPlatform.android);
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  test('sync stores projection and skips an unchanged projection', () async {
    final adapter = _FakeAdapter();
    final service = CollegeHomeWidgetService(adapter);

    expect(await service.sync(_projection()), isTrue);
    expect(adapter.saved, hasLength(7));
    expect(adapter.saved['widget_schedule'], contains('"t":"Mathematics"'));
    expect(adapter.updates, 1);

    expect(await service.sync(_projection()), isFalse);
    expect(adapter.saved, hasLength(7));
    expect(adapter.updates, 1);
  });

  test('sync writes and redraws when visible content changes', () async {
    final adapter = _FakeAdapter();
    final service = CollegeHomeWidgetService(adapter);
    await service.sync(_projection());

    final changed = _projection(classTitle: 'Physics');
    expect(await service.sync(changed), isTrue);
    expect(adapter.updates, 2);
    expect(adapter.saved['widget_schedule'], contains('"t":"Physics"'));
  });

  test(
    'a widget tap opens the timetable, at launch and while running',
    () async {
      final adapter = _FakeAdapter()..initial = collegeHomeWidgetTimetableUri;
      final service = CollegeHomeWidgetService(adapter);
      var opened = 0;
      final subscription = await service.listenForLaunches(() => opened++);
      expect(opened, 1);

      adapter.clicks
        ..add(Uri.parse('collegeos://widget/timetable'))
        ..add(null)
        ..add(Uri.parse('https://example.com/timetable'));
      await Future<void>.delayed(Duration.zero);
      expect(opened, 2);
      await subscription?.cancel();
    },
  );

  test('no widget plugin: nothing is listened to', () async {
    final adapter = _FakeAdapter()..probeFails = true;
    final service = CollegeHomeWidgetService(adapter);
    var opened = 0;
    expect(await service.listenForLaunches(() => opened++), isNull);
    expect(adapter.clicks.hasListener, isFalse);
    expect(opened, 0);
  });

  test('a normal launch does not open the timetable', () async {
    final service = CollegeHomeWidgetService(_FakeAdapter());
    var opened = 0;
    final subscription = await service.listenForLaunches(() => opened++);
    expect(opened, 0);
    await subscription?.cancel();
  });

  test('pin request reports launcher capability', () async {
    final supportedAdapter = _FakeAdapter();
    final supported = CollegeHomeWidgetService(supportedAdapter);
    expect(await supported.requestPin(), HomeWidgetPinResult.requested);
    expect(supportedAdapter.pinRequests, 1);

    final unsupportedAdapter = _FakeAdapter()..pinSupported = false;
    final unsupported = CollegeHomeWidgetService(unsupportedAdapter);
    expect(await unsupported.requestPin(), HomeWidgetPinResult.unsupported);
    expect(unsupportedAdapter.pinRequests, 0);
  });
}

HomeWidgetProjection _projection({String classTitle = 'Mathematics'}) =>
    HomeWidgetProjection(
      schedule: HomeWidgetSchedule(
        hasTimetable: true,
        days: [
          HomeWidgetDay(
            date: DateTime(2026, 8, 13),
            kind: HomeWidgetDayKind.classes,
            classes: [
              HomeWidgetClass(
                start: 570,
                end: 630,
                subject: classTitle,
                room: 'A-201',
                color: 0xFF4758D6,
              ),
            ],
          ),
        ],
      ),
      attendanceTitle: 'TODAY\'S ATTENDANCE',
      attendanceSummary: '2 present · 0 absent',
      attendanceMeta: '1 unmarked',
      attendanceStatus: '1 pending',
      attendanceProgress: 67,
      dateKey: '2026-08-13',
    );

final class _FakeAdapter implements HomeWidgetPlatformAdapter {
  final saved = <String, String>{};
  var updates = 0;
  var pinRequests = 0;
  var pinSupported = true;

  @override
  Future<void> save(String key, String value) async => saved[key] = value;

  @override
  Future<void> update() async => updates++;

  @override
  Future<bool> supportsPinning() async => pinSupported;

  @override
  Future<void> requestPin() async => pinRequests++;

  Uri? initial;
  final clicks = StreamController<Uri?>.broadcast();
  var probeFails = false;

  @override
  Future<Uri?> initialLaunchUri() async {
    if (probeFails) throw MissingPluginException();
    return initial;
  }

  @override
  Stream<Uri?> get launches => clicks.stream;
}
