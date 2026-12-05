import 'package:college_os/core/routing/navigation_shell.dart';
import 'package:college_os/core/routing/tab_swipe.dart';
import 'package:college_os/shared/widgets/college_nav_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

void main() {
  group('tab swipe maths', () {
    test('a drag past the commit share moves one tab', () {
      expect(
        tabSwipeTarget(current: 1, position: 1.4, velocity: 0, count: 5),
        2,
      );
      expect(
        tabSwipeTarget(current: 1, position: .6, velocity: 0, count: 5),
        0,
      );
      expect(
        tabSwipeTarget(current: 1, position: 1.2, velocity: 0, count: 5),
        1,
      );
    });

    test('a flick commits by direction, a flick back cancels', () {
      expect(
        tabSwipeTarget(current: 2, position: 2.1, velocity: 900, count: 5),
        3,
      );
      expect(
        tabSwipeTarget(current: 2, position: 1.9, velocity: -900, count: 5),
        1,
      );
      // Dragged most of the way, then flicked back: stay.
      expect(
        tabSwipeTarget(current: 2, position: 2.5, velocity: -900, count: 5),
        2,
      );
    });

    test('never leaves the first or last tab', () {
      expect(
        tabSwipeTarget(current: 0, position: -.15, velocity: -900, count: 5),
        0,
      );
      expect(
        tabSwipeTarget(current: 4, position: 4.15, velocity: 900, count: 5),
        4,
      );
    });

    test('the edges give a little and hold; one tab at most', () {
      expect(tabSwipePosition(current: 0, progress: -1, count: 5), -.15);
      expect(
        tabSwipePosition(current: 4, progress: .5, count: 5),
        closeTo(4.075, 1e-9),
      );
      expect(tabSwipePosition(current: 2, progress: 3, count: 5), 3);
      expect(tabSwipePosition(current: 2, progress: -.25, count: 5), 1.75);
    });
  });

  group('swipe between tabs', () {
    late List<String> haptics;

    setUp(() => haptics = []);

    Future<GoRouter> pumpShell(
      WidgetTester tester, {
      bool reduceMotion = false,
      double gestureInsetLeft = 0,
    }) async {
      tester.view
        ..physicalSize = const Size(1080, 2400)
        ..devicePixelRatio = 2.625;
      if (gestureInsetLeft > 0) {
        tester.view.systemGestureInsets = FakeViewPadding(
          left: gestureInsetLeft * 2.625,
          right: gestureInsetLeft * 2.625,
        );
      }
      addTearDown(tester.view.reset);
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'HapticFeedback.vibrate') {
            haptics.add(call.arguments as String);
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      final router = _router();
      addTearDown(router.dispose);
      await tester.pumpWidget(
        MaterialApp.router(
          theme: ThemeData(brightness: Brightness.dark),
          routerConfig: router,
          builder: (context, child) => reduceMotion
              ? MediaQuery(
                  data: MediaQuery.of(context).copyWith(disableAnimations: true),
                  child: child!,
                )
              : child!,
        ),
      );
      await tester.pumpAndSettle();
      return router;
    }

    String path(GoRouter router) => router.state.uri.path;

    // One tab's worth of finger travel on a 411 dp wide screen.
    double tabDistance(WidgetTester tester) =>
        tester.getSize(find.byKey(const Key('tab_swipe_detector'))).width *
        kTabSwipeDistanceFraction;

    Offset contentCentre(WidgetTester tester) =>
        tester.getCenter(find.byKey(const Key('tab_swipe_detector'))) -
        const Offset(0, 120);

    /// A slow drag (no fling) of [tabs] tab-widths, lifting after a pause.
    Future<TestGesture> slowDrag(
      WidgetTester tester,
      double tabs, {
      Offset? from,
      bool lift = true,
    }) async {
      final gesture = await tester.startGesture(from ?? contentCentre(tester));
      // Past the touch slop first, so the drag owns the pointer.
      final step = -tabs.sign * 4;
      await gesture.moveBy(Offset(step * 6, 0));
      await tester.pump(const Duration(milliseconds: 16));
      final total = -tabs * tabDistance(tester) - step * 6;
      for (var i = 0; i < 10; i++) {
        await gesture.moveBy(Offset(total / 10, 0));
        await tester.pump(const Duration(milliseconds: 16));
      }
      if (lift) {
        await tester.pump(const Duration(milliseconds: 200));
        await gesture.up();
      }
      return gesture;
    }

    testWidgets('a tap on another tab ticks once; re-tapping stays silent', (
      tester,
    ) async {
      final router = await pumpShell(tester);
      await tester.tap(find.byKey(const Key('nav_tasks')));
      await tester.pumpAndSettle();
      expect(path(router), '/t3');
      expect(haptics, ['HapticFeedbackType.selectionClick']);

      await tester.tap(find.byKey(const Key('nav_tasks')));
      await tester.pumpAndSettle();
      expect(path(router), '/t3');
      expect(haptics, hasLength(1), reason: 'same tab: no tick');
    });

    testWidgets('a flick left moves to the next tab and ticks once', (
      tester,
    ) async {
      final router = await pumpShell(tester);
      await tester.flingFrom(contentCentre(tester), const Offset(-160, 0), 1500);
      await tester.pumpAndSettle();
      expect(path(router), '/t1');
      expect(haptics, ['HapticFeedbackType.selectionClick']);
      expect(_active(tester, 'Attendance'), 1.0);
      expect(_active(tester, 'Home'), 0.0);

      await tester.flingFrom(contentCentre(tester), const Offset(160, 0), 1500);
      await tester.pumpAndSettle();
      expect(path(router), '/t0');
      expect(haptics, hasLength(2));
    });

    testWidgets('the pill follows the finger, then settles on release', (
      tester,
    ) async {
      final router = await pumpShell(tester);
      final homeWidth = tester.getSize(find.byKey(const Key('nav_home'))).width;
      final gesture = await slowDrag(tester, .5, lift: false);

      // Half way: Home and Attendance share the pill.
      expect(_active(tester, 'Home'), closeTo(.5, .03));
      expect(_active(tester, 'Attendance'), closeTo(.5, .03));
      expect(_active(tester, 'Timetable'), 0.0);
      expect(
        tester.getSize(find.byKey(const Key('nav_home'))).width,
        lessThan(homeWidth),
      );
      // The page drifts a little with the finger; no tab change yet.
      expect(
        tester
            .widget<Transform>(find.byKey(const Key('tab_swipe_drift')))
            .transform
            .getTranslation()
            .x,
        lessThan(0),
      );
      expect(path(router), '/t0');
      expect(haptics, isEmpty);

      await tester.pump(const Duration(milliseconds: 200));
      await gesture.up();
      await tester.pump();
      expect(path(router), '/t1');
      // Settles from where the finger left it, not from scratch.
      await tester.pump(const Duration(milliseconds: 60));
      expect(_active(tester, 'Attendance'), inExclusiveRange(.45, 1));
      await tester.pumpAndSettle();
      expect(_active(tester, 'Attendance'), 1.0);
      expect(_active(tester, 'Home'), 0.0);
      expect(haptics, hasLength(1));
    });

    testWidgets('a short drag snaps back without changing tab', (tester) async {
      final router = await pumpShell(tester);
      await slowDrag(tester, .2);
      await tester.pump();
      expect(_active(tester, 'Home'), lessThan(1));
      await tester.pumpAndSettle();
      expect(path(router), '/t0');
      expect(_active(tester, 'Home'), 1.0);
      expect(_active(tester, 'Attendance'), 0.0);
      expect(
        tester
            .widget<Transform>(find.byKey(const Key('tab_swipe_drift')))
            .transform
            .getTranslation()
            .x,
        0,
      );
      expect(haptics, isEmpty);
    });

    testWidgets('the first and last tabs do not wrap around', (tester) async {
      final router = await pumpShell(tester);
      await slowDrag(tester, -1);
      await tester.pumpAndSettle();
      expect(path(router), '/t0');

      await tester.tap(find.byKey(const Key('nav_notes')));
      await tester.pumpAndSettle();
      haptics.clear();
      await tester.flingFrom(contentCentre(tester), const Offset(-200, 0), 2000);
      await tester.pumpAndSettle();
      expect(path(router), '/t4');
      expect(haptics, isEmpty);
    });

    testWidgets('a horizontal scroller inside a screen keeps its own swipe', (
      tester,
    ) async {
      final router = await pumpShell(tester);
      final carousel = find.byKey(const Key('carousel'));
      await tester.flingFrom(
        tester.getCenter(carousel),
        const Offset(-200, 0),
        1500,
      );
      await tester.pumpAndSettle();
      expect(path(router), '/t0', reason: 'the carousel won the drag');
      final carouselScroll = tester.state<ScrollableState>(
        find.descendant(of: carousel, matching: find.byType(Scrollable)),
      );
      expect(carouselScroll.position.pixels, greaterThan(0));
      expect(haptics, isEmpty);
    });

    testWidgets('no tab swipe on a page pushed inside a tab', (tester) async {
      final router = await pumpShell(tester);
      router.go('/t0/detail');
      await tester.pumpAndSettle();
      expect(find.text('detail 0'), findsOneWidget);
      await tester.flingFrom(contentCentre(tester), const Offset(-200, 0), 1500);
      await tester.pumpAndSettle();
      expect(path(router), '/t0/detail');
      expect(haptics, isEmpty);
    });

    testWidgets('a touch in the system back-gesture strip is left alone', (
      tester,
    ) async {
      final router = await pumpShell(tester, gestureInsetLeft: 30);
      await tester.flingFrom(
        Offset(10, contentCentre(tester).dy),
        const Offset(200, 0),
        1500,
      );
      await tester.pumpAndSettle();
      // From the left edge, rightwards: that is Android's back, not ours.
      final width = tester.getSize(find.byType(MaterialApp)).width;
      await tester.flingFrom(
        Offset(width - 10, contentCentre(tester).dy),
        const Offset(-200, 0),
        1500,
      );
      await tester.pumpAndSettle();
      expect(path(router), '/t0');
      expect(haptics, isEmpty);
    });

    testWidgets('reduce motion: no follow, the swipe still switches tab', (
      tester,
    ) async {
      final router = await pumpShell(tester, reduceMotion: true);
      final gesture = await slowDrag(tester, .5, lift: false);
      expect(_active(tester, 'Home'), 1.0);
      expect(_active(tester, 'Attendance'), 0.0);
      expect(
        tester
            .widget<Transform>(find.byKey(const Key('tab_swipe_drift')))
            .transform
            .getTranslation()
            .x,
        0,
      );
      await tester.pump(const Duration(milliseconds: 200));
      await gesture.up();
      await tester.pump();
      await tester.pump();
      expect(path(router), '/t1');
      expect(_active(tester, 'Attendance'), 1.0);
      expect(_active(tester, 'Home'), 0.0);
      expect(haptics, ['HapticFeedbackType.selectionClick']);
    });
  });
}

double _active(WidgetTester tester, String label) => tester
    .widget<CollegeNavIcon>(find.byKey(ValueKey('dock_icon_$label')))
    .active;

GoRouter _router() => GoRouter(
  initialLocation: '/t0',
  routes: [
    StatefulShellRoute.indexedStack(
      builder: (context, state, shell) => NavigationShell(navigationShell: shell),
      branches: [
        for (var i = 0; i < 5; i++)
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/t$i',
                builder: (context, state) => _TabPage(i),
                routes: [
                  GoRoute(
                    path: 'detail',
                    builder: (context, state) =>
                        Scaffold(body: Center(child: Text('detail $i'))),
                  ),
                ],
              ),
            ],
          ),
      ],
    ),
  ],
);

class _TabPage extends StatelessWidget {
  const _TabPage(this.index);

  final int index;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: ListView(
        children: [
          const SizedBox(height: 80),
          if (index == 0)
            SizedBox(
              key: const Key('carousel'),
              height: 120,
              child: ListView.builder(
                scrollDirection: Axis.horizontal,
                itemCount: 12,
                itemBuilder: (context, i) => SizedBox(
                  width: 160,
                  child: Card(child: Center(child: Text('card $i'))),
                ),
              ),
            ),
          for (var row = 0; row < 30; row++)
            ListTile(title: Text('tab $index row $row')),
        ],
      ),
    );
  }
}
