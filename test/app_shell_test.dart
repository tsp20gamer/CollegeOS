import 'package:college_os/app/app.dart';
import 'package:college_os/core/database/app_database.dart';
import 'package:college_os/core/database/database_providers.dart';
import 'package:college_os/core/routing/navigation_shell.dart';
import 'package:college_os/core/routing/route_names.dart';
import 'package:college_os/core/theme/animation_tokens.dart';
import 'package:college_os/core/theme/app_theme.dart';
import 'package:college_os/core/theme/color_tokens.dart';
import 'package:college_os/core/theme/dimensions.dart';
import 'package:college_os/core/theme/radius.dart';
import 'package:college_os/core/theme/spacing.dart';
import 'package:college_os/features/onboarding/data/drift_onboarding_repository.dart';
import 'package:college_os/features/onboarding/domain/college_setup.dart';
import 'package:college_os/shared/widgets/college_nav_icons.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

void main() {
  testWidgets('renders a floating glass dock with an expanding-label pill', (
    tester,
  ) async {
    final database = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(database.close);
    await database.settingsDao.save(
      const AppSettingsCompanion(onboardingCompleted: Value(true)),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(database)],
        child: const CollegeOsApp(enableStartupAnimation: false),
      ),
    );
    await _pumpUntilFound(
      tester,
      find.byKey(const Key('home_dashboard_ready')),
    );

    // The dock is one translucent glass strip that floats over the page.
    expect(find.byType(CollegeNavigationBar), findsOneWidget);
    expect(find.byKey(const Key('college-navigation-dock')), findsNothing);
    expect(find.byKey(const Key('navigation_shell_overlay')), findsNothing);
    expect(find.byKey(const Key('floating_navigation_dock')), findsNothing);
    final dockSurface = find.byKey(const Key('navigation_bar_surface'));
    // The dock owns the blur, and it sits inside the dock's own clip so the
    // rounded edge is not blurred away.
    expect(
      find.descendant(of: dockSurface, matching: find.byType(BackdropFilter)),
      findsOneWidget,
    );
    expect(
      find.byType(BackdropFilter),
      findsOneWidget,
      reason: 'the shell chrome carries exactly one blurred surface: the dock',
    );
    final barDecoration =
        tester.widget<DecoratedBox>(dockSurface).decoration as BoxDecoration;
    expect(
      barDecoration.color,
      Theme.of(tester.element(dockSurface)).brightness == Brightness.dark
          ? const Color(0x14FFFFFF)
          : const Color(0xBFFFFFFF),
      reason: 'the dock is translucent, not an opaque bar',
    );
    expect(barDecoration.gradient, isNull);
    expect(barDecoration.border, isNull);
    expect(barDecoration.boxShadow, hasLength(1));

    final navigationScaffold = tester.widget<Scaffold>(
      find.byKey(const Key('navigation_shell_scaffold')),
    );
    expect(navigationScaffold.extendBody, isTrue);
    // The bar is wrapped in the shell's hide-on-scroll animation.
    final bottomBar = navigationScaffold.bottomNavigationBar;
    expect(bottomBar, isNotNull);
    expect(
      find.descendant(
        of: find.byWidget(bottomBar!),
        matching: find.byType(CollegeNavigationBar),
      ),
      findsOneWidget,
    );

    // The dock floats clear of every screen edge instead of sitting flush.
    final screen = tester.getSize(find.byType(MaterialApp));
    final barRect = tester.getRect(dockSurface);
    expect(barRect.left, AppSpacing.md);
    expect(barRect.right, screen.width - AppSpacing.md);
    expect(barRect.bottom, screen.height - AppSpacing.sm);
    expect(barRect.top, greaterThan(0));
    // The dock's content height is pinned: 64 px, one small step above the
    // original 58 px and still taller than twice its corner radius.
    expect(AppLayout.navigationBarHeight, 64);
    expect(barRect.height, AppLayout.navigationBarHeight);
    // One smooth floating surface, not a pill clamped by the dock's height.
    expect(_dockRadius(tester), AppRadius.xl);
    expect(_dockRadius(tester) * 2, lessThan(barRect.height));

    // Scrolled content clears the dock *and* the gap it floats above, so the
    // last row of a screen is never left behind the glass.
    final contentPadding = tester.widget<SliverPadding>(
      find.byKey(const Key('app_scaffold_content_padding')).first,
    );
    final dockFootprint = barRect.height + (screen.height - barRect.bottom);
    expect(
      (contentPadding.padding as EdgeInsets).bottom,
      greaterThanOrEqualTo(dockFootprint + AppSpacing.xxs),
      reason: 'content must clear the dock plus the gap below it',
    );

    // Every destination is present. Only the selected one carries its name,
    // inside the pill; the rest are icons.
    for (final destination in CollegeNavigationBar.destinations) {
      expect(find.byKey(destination.key), findsOneWidget);
    }
    // Each destination draws its own CollegeOS glyph.
    expect(
      CollegeNavigationBar.destinations.map((d) => d.glyph).toSet(),
      hasLength(CollegeNavigationBar.destinations.length),
    );
    _expectExpanded(tester, 'Home');
    final homeLabelRect = tester.getRect(
      find.byKey(const Key('dock_label_Home')),
    );
    final homePillRect = tester.getRect(
      find.byKey(const Key('dock_pill_Home')),
    );
    expect(homePillRect.contains(homeLabelRect.center), isTrue);
    expect(homePillRect.left, greaterThanOrEqualTo(barRect.left));
    expect(homePillRect.right, lessThanOrEqualTo(barRect.right));
    expect(homePillRect.height, lessThan(barRect.height));
    expect(find.text('Home'), findsOneWidget);
    // Settings is no longer a destination.
    expect(find.byKey(const Key('nav_settings')), findsNothing);
    expect(find.text('More'), findsNothing);

    final theme = Theme.of(tester.element(find.byType(CollegeNavigationBar)));
    final colors = theme.colorScheme;
    // Every destination's glyph is painted in one colour: the pill's
    // foreground and solid when selected, a muted outline otherwise.
    expect(_dockIconTint(tester, 'Home'), _selectedTint(theme));
    expect(_dockIconActive(tester, 'Home'), 1.0);
    // The expanded slot is wider than the icon-only ones, which share the rest
    // of the row equally.
    final homeSlot = tester.getRect(find.byKey(const Key('nav_home')));
    final iconSlots = [
      for (final destination in CollegeNavigationBar.destinations.skip(1))
        tester.getRect(find.byKey(destination.key)).width,
    ];
    expect(homeSlot.width, greaterThan(iconSlots.first));
    for (final width in iconSlots) {
      expect(width, closeTo(iconSlots.first, .01));
      expect(width, greaterThanOrEqualTo(44));
    }
    for (final destination in CollegeNavigationBar.destinations.skip(1)) {
      _expectCollapsed(tester, destination.label);
      expect(
        _dockIconTint(tester, destination.label),
        colors.onSurfaceVariant,
        reason: 'inactive icons stay muted',
      );
      expect(
        _dockIconActive(tester, destination.label),
        0.0,
        reason: 'inactive icons are outlines',
      );
    }

    // Selecting a destination hands the pill over and runs the short page move.
    final tasksIconWidth = tester.getRect(find.byKey(const Key('nav_tasks')));
    await tester.tap(find.byKey(const Key('nav_tasks')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final pageOffset = tester
        .widget<SlideTransition>(find.byKey(const Key('dock_page_motion')))
        .position
        .value
        .dx;
    expect(pageOffset, greaterThan(0));
    expect(pageOffset, lessThan(.012));
    // Mid-flight both pills are on screen: Tasks growing, Home shrinking.
    expect(_pillOpacity(tester, 'Tasks'), inExclusiveRange(0, 1));
    expect(_pillOpacity(tester, 'Home'), inExclusiveRange(0, 1));
    expect(
      tester.getRect(find.byKey(const Key('nav_tasks'))).width,
      greaterThan(tasksIconWidth.width),
    );
    await _pumpFrames(tester);
    _expectExpanded(tester, 'Tasks');
    _expectCollapsed(tester, 'Home');
    expect(
      tester
          .widget<SlideTransition>(find.byKey(const Key('dock_page_motion')))
          .position
          .value,
      Offset.zero,
    );
    // Every destination resolves to the one Electric Cobalt accent.
    expect(_dockIconTint(tester, 'Tasks'), _selectedTint(theme));
    expect(_dockIconActive(tester, 'Tasks'), 1.0);
    expect(_dockIconActive(tester, 'Home'), 0.0);
    expect(
      Theme.of(
        tester.element(find.byKey(const Key('nav_tasks'))),
      ).extension<FeatureColors>()!.tasks.accent,
      Theme.of(
        tester.element(find.byKey(const Key('nav_tasks'))),
      ).extension<FeatureColors>()!.attendance.accent,
      reason: 'features share one accent instead of owning colours',
    );
    expect(
      find.text('Assignments and personal work, together.'),
      findsOneWidget,
    );

    // Search lives with the notes it searches. The header carries Settings
    // alone, so nothing competes with it and no shortcut has to be squeezed in
    // beside it on a compact phone.
    expect(find.byKey(const Key('open_notes_search_button')), findsNothing);
    expect(find.byKey(const Key('search_notes_fab')), findsNothing);
    final settingsRect = tester.getRect(
      find.byKey(const Key('open_settings_button')),
    );
    expect(
      settingsRect.bottom,
      lessThanOrEqualTo(barRect.top),
      reason: 'no header control reaches the dock',
    );
    await tester.tap(find.byKey(const Key('nav_timetable')));
    await _pumpFrames(tester);
    expect(find.text('A practical view of your week.'), findsOneWidget);
    _expectExpanded(tester, 'Timetable');
    _expectCollapsed(tester, 'Tasks');

    // Settings is reachable from every destination header, and it is the only
    // control there: the notes shortcut never appears on a tab again.
    for (final destination in CollegeNavigationBar.destinations) {
      await tester.tap(find.byKey(destination.key));
      await _pumpFrames(tester);
      expect(
        find.byKey(const Key('open_settings_button')),
        findsOneWidget,
        reason: 'Settings must be reachable from ${destination.label}',
      );
      expect(
        find.byKey(const Key('open_notes_search_button')),
        findsNothing,
        reason: 'no header search shortcut on ${destination.label}',
      );
    }

    // Tapping the destination you are already on returns it to its root.
    final router = GoRouter.of(
      tester.element(find.byKey(const Key('nav_home'))),
    );
    await tester.tap(find.byKey(const Key('nav_attendance')));
    await _pumpFrames(tester);
    // Both named entries on the Attendance screen open their own screen, and
    // both are on the screen rather than behind a header icon.
    await tester.tap(find.byKey(const Key('open_attendance_planner')));
    await _pumpUntilPath(tester, router, RoutePaths.attendancePlanner);
    await tester.tap(find.byKey(const Key('nav_attendance')));
    await _pumpUntilPath(tester, router, RoutePaths.attendance);
    await tester.tap(find.byKey(const Key('open_attendance_analytics')));
    await _pumpUntilPath(tester, router, RoutePaths.attendanceAnalytics);
    await tester.tap(find.byKey(const Key('nav_attendance')));
    await _pumpUntilPath(tester, router, RoutePaths.attendance);

    // It pushes over the shell, which is why it keeps a back button.
    await tester.tap(find.byKey(const Key('open_settings_button')));
    await _pumpUntilFound(
      tester,
      find.byKey(const Key('settings_college_profile')),
    );
    // Settings has its own AppBar, which supplies the back button automatically.
    expect(find.byType(BackButton), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await _pumpFrames(tester);
    expect(find.byKey(const Key('open_settings_button')), findsOneWidget);

    await _disposeApp(tester);
  });

  testWidgets('notes destination browses material and searches the library', (
    tester,
  ) async {
    final database = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(database.close);
    final subjectId = await _seedSemesterWithSubject(database);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(database)],
        child: const CollegeOsApp(enableStartupAnimation: false),
      ),
    );
    await _pumpUntilFound(
      tester,
      find.byKey(const Key('home_dashboard_ready')),
    );

    await tester.tap(find.byKey(const Key('nav_notes')));
    await _pumpFrames(tester);

    expect(find.byKey(const Key('notes_search_entry')), findsOneWidget);
    expect(find.byKey(ValueKey('notes_subject_$subjectId')), findsOneWidget);
    expect(find.text('Responsive Design Systems'), findsOneWidget);

    // The tab's own search field opens the unscoped search screen; with the
    // header shortcut gone it is the one way in.
    await tester.tap(find.byKey(const Key('notes_search_entry')));
    await _pumpFrames(tester);
    expect(find.text('Search PDFs'), findsOneWidget);
    // Search lives under the Notes branch, so the bar stays available.
    expect(find.byType(CollegeNavigationBar), findsOneWidget);
    _expectExpanded(tester, 'Notes');
    _expectCollapsed(tester, 'Home');

    // Unscoped search must not trigger per-subject indexing work, and must be
    // leavable without the Android back gesture.
    await tester.tap(find.byKey(const Key('app_back_button')).first);
    await _pumpFrames(tester);
    expect(find.byKey(const Key('notes_search_entry')), findsOneWidget);
    expect(tester.takeException(), isNull);

    await _disposeApp(tester);
  });

  testWidgets('navigation bar honors reduced-motion accessibility', (
    tester,
  ) async {
    Widget bar(int selectedIndex) => MaterialApp(
      home: MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: Scaffold(
          bottomNavigationBar: CollegeNavigationBar(
            selectedIndex: selectedIndex,
            onSelected: (_) {},
          ),
        ),
      ),
    );

    await tester.pumpWidget(bar(0));
    _expectExpanded(tester, 'Home');

    // With animations disabled the pill lands on the new destination in a
    // single frame instead of growing, and nothing is left animating.
    await tester.pumpWidget(bar(2));
    await tester.pump();
    _expectExpanded(tester, 'Timetable');
    _expectCollapsed(tester, 'Home');
    expect(tester.hasRunningAnimations, isFalse);

    // Reduced motion changes none of the glass: the dock keeps its blur and its
    // hairline rim.
    expect(
      find.descendant(
        of: find.byKey(const Key('navigation_bar_surface')),
        matching: find.byType(BackdropFilter),
      ),
      findsOneWidget,
    );
    final rimDecoration =
        tester
                .widget<DecoratedBox>(
                  find.byKey(const Key('navigation_bar_rim')),
                )
                .decoration
            as BoxDecoration;
    expect(rimDecoration.border, isNotNull);
    expect(rimDecoration.gradient, isNull);
    expect(rimDecoration.boxShadow, isNull);
  });

  testWidgets('a tap mid-motion retargets the pill without a jump', (
    tester,
  ) async {
    var selected = 0;
    late StateSetter setOuter;
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) {
            setOuter = setState;
            return Scaffold(
              bottomNavigationBar: CollegeNavigationBar(
                selectedIndex: selected,
                onSelected: (index) => setState(() => selected = index),
              ),
            );
          },
        ),
      ),
    );
    final barRect = tester.getRect(
      find.byKey(const Key('navigation_bar_surface')),
    );
    double rowWidth() => CollegeNavigationBar.destinations
        .map((d) => tester.getRect(find.byKey(d.key)).width)
        .fold(0, (sum, width) => sum + width);
    final fullRow = rowWidth();

    await tester.tap(find.byKey(const Key('nav_timetable')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    // The row always fills the dock exactly while slots trade width.
    expect(rowWidth(), closeTo(fullRow, .5));
    setOuter(() => selected = 4);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(rowWidth(), closeTo(fullRow, .5));
    expect(tester.takeException(), isNull);
    await tester.pumpAndSettle();
    _expectExpanded(tester, 'Notes');
    _expectCollapsed(tester, 'Timetable');
    _expectCollapsed(tester, 'Home');
    final pill = tester.getRect(find.byKey(const Key('dock_pill_Notes')));
    expect(pill.right, lessThanOrEqualTo(barRect.right));
  });

  testWidgets('the selected name stays inside the bar at a large text scale', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    for (var index = 0; index < 5; index++) {
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(2)),
            child: Scaffold(
              bottomNavigationBar: CollegeNavigationBar(
                selectedIndex: index,
                onSelected: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      final barRect = tester.getRect(
        find.byKey(const Key('navigation_bar_surface')),
      );
      final destination = CollegeNavigationBar.destinations[index];
      final label = find.byKey(Key('dock_label_${destination.label}'));
      expect(label, findsOneWidget, reason: '${destination.label} label');
      final labelRect = tester.getRect(label);
      final pillRect = tester.getRect(
        find.byKey(Key('dock_pill_${destination.label}')),
      );
      for (final rect in [labelRect, pillRect]) {
        expect(
          rect.right,
          lessThanOrEqualTo(barRect.right),
          reason: '${destination.label} must stay inside the bar',
        );
        expect(
          rect.left,
          greaterThanOrEqualTo(barRect.left),
          reason: '${destination.label} must stay inside the bar',
        );
      }
      // Icon-only slots never shrink below a comfortable touch target.
      for (final other in CollegeNavigationBar.destinations) {
        if (other.label == destination.label) continue;
        expect(
          tester.getRect(find.byKey(other.key)).width,
          greaterThanOrEqualTo(44),
        );
      }
    }
  });

  testWidgets('every destination names itself at one type size', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final sizes = <double?>{};
    for (var index = 0; index < 5; index++) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            bottomNavigationBar: CollegeNavigationBar(
              selectedIndex: index,
              onSelected: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final label = CollegeNavigationBar.destinations[index].label;
      sizes.add(
        tester
            .widget<Text>(find.byKey(Key('dock_label_$label')))
            .style!
            .fontSize,
      );
    }
    expect(sizes, hasLength(1));
    expect(sizes.single, isNotNull);
  });

  testWidgets('floats as a translucent glass dock in both themes', (
    tester,
  ) async {
    Widget dock(Brightness brightness) => MaterialApp(
      theme: brightness == Brightness.dark ? AppTheme.dark : AppTheme.light,
      home: Scaffold(
        bottomNavigationBar: CollegeNavigationBar(
          selectedIndex: 0,
          onSelected: (_) {},
        ),
      ),
    );

    for (final brightness in Brightness.values) {
      await tester.pumpWidget(dock(brightness));
      // MaterialApp cross-fades a theme change, so let it land before reading.
      await tester.pumpAndSettle();
      final surface = find.byKey(const Key('navigation_bar_surface'));
      final rendered = Theme.of(tester.element(surface));
      expect(rendered.brightness, brightness);
      final decoration =
          tester.widget<DecoratedBox>(surface).decoration as BoxDecoration;

      // Translucent glass with one soft shadow and no border on the outer box.
      expect(
        decoration.color,
        rendered.brightness == Brightness.dark
            ? const Color(0x14FFFFFF)
            : const Color(0xBFFFFFFF),
      );
      expect(
        decoration.color!.a,
        rendered.brightness == Brightness.dark ? lessThan(.1) : greaterThan(.7),
        reason: 'dark glass is a light wash, light glass a mostly-white fill',
      );
      expect(decoration.gradient, isNull);
      expect(decoration.border, isNull);
      expect(decoration.boxShadow, hasLength(1));
      expect(_dockRadius(tester), AppRadius.xl);

      // The blur belongs to the dock, and the hairline rim is painted above it
      // so the edge stays crisp.
      expect(
        find.descendant(of: surface, matching: find.byType(BackdropFilter)),
        findsOneWidget,
      );
      final rim =
          tester
                  .widget<DecoratedBox>(
                    find.byKey(const Key('navigation_bar_rim')),
                  )
                  .decoration
              as BoxDecoration;
      expect(rim.border, isNotNull);
      expect(rim.gradient, isNull);

      // The pill is a tinted stadium of the accent with a soft accent rim.
      final accent = rendered
          .extension<FeatureColors>()!
          .of(AppFeature.values.first)
          .accent;
      final pill =
          tester
                  .widget<DecoratedBox>(find.byKey(const Key('dock_pill_Home')))
                  .decoration
              as ShapeDecoration;
      expect(pill.shape, isA<StadiumBorder>());
      expect(pill.color!.a, inExclusiveRange(0, .3));
      expect(pill.color!.withValues(alpha: 1), accent.withValues(alpha: 1));

      // Every destination present, the selected pill and name inside the dock.
      final barRect = tester.getRect(surface);
      for (final destination in CollegeNavigationBar.destinations) {
        expect(find.byKey(destination.key), findsOneWidget);
      }
      final labelRect = tester.getRect(
        find.byKey(const Key('dock_label_Home')),
      );
      expect(labelRect.left, greaterThanOrEqualTo(barRect.left));
      expect(labelRect.right, lessThanOrEqualTo(barRect.right));
    }
  });
}

/// Corner radius the dock's glass is clipped to.
double _dockRadius(WidgetTester tester) {
  final clip = tester.widget<ClipRRect>(
    find.descendant(
      of: find.byKey(const Key('navigation_bar_surface')),
      matching: find.byType(ClipRRect),
    ),
  );
  return (clip.borderRadius as BorderRadius).topLeft.x;
}

/// The colour the selected icon and name are drawn in.
Color _selectedTint(ThemeData theme) {
  final accent =
      theme.extension<FeatureColors>()?.of(AppFeature.values.first).accent ??
      theme.colorScheme.primary;
  return theme.brightness == Brightness.dark
      ? Color.lerp(accent, Colors.white, .55)!
      : accent;
}

/// The colour a destination's glyph is painted in.
Color _dockIconTint(WidgetTester tester, String label) => tester
    .widget<CollegeNavIcon>(find.byKey(ValueKey('dock_icon_$label')))
    .color;

/// How solid a destination's glyph is drawn: 0 outline, 1 solid.
double _dockIconActive(WidgetTester tester, String label) => tester
    .widget<CollegeNavIcon>(find.byKey(ValueKey('dock_icon_$label')))
    .active;

/// Opacity the destination's pill paints with, 0 when it has no pill.
double _pillOpacity(WidgetTester tester, String label) {
  final pill = find.byKey(Key('dock_pill_$label'));
  if (pill.evaluate().isEmpty) return 0;
  return tester
      .widget<Opacity>(
        find.ancestor(of: pill, matching: find.byType(Opacity)).first,
      )
      .opacity;
}

/// The destination is the full pill with its name showing.
void _expectExpanded(WidgetTester tester, String label) {
  expect(_pillOpacity(tester, label), 1.0, reason: '$label pill');
  expect(find.byKey(Key('dock_label_$label')), findsOneWidget);
}

/// The destination is a plain icon: no pill, no name.
void _expectCollapsed(WidgetTester tester, String label) {
  expect(find.byKey(Key('dock_pill_$label')), findsNothing, reason: label);
  expect(find.byKey(Key('dock_label_$label')), findsNothing, reason: label);
}

/// Advances past the selection animation and the Scaffold's FAB segue.
///
/// The first frame installs the new target, so the implicit animations only
/// start after it, and the FAB's exit segue additionally resolves on a later
/// frame than the one that completes it.
Future<void> _pumpFrames(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(AppDurations.medium);
  await tester.pump(AppDurations.medium);
}

Future<void> _pumpUntilPath(
  WidgetTester tester,
  GoRouter router,
  String path,
) async {
  for (
    var attempt = 0;
    attempt < 30 && router.routeInformationProvider.value.uri.path != path;
    attempt++
  ) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  expect(router.routeInformationProvider.value.uri.path, path);
}

Future<void> _pumpUntilFound(WidgetTester tester, Finder finder) async {
  for (var attempt = 0; attempt < 50 && finder.evaluate().isEmpty; attempt++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  expect(finder, findsOneWidget);
}

Future<int> _seedSemesterWithSubject(AppDatabase database) async {
  await DriftOnboardingRepository(database).completeSetup(
    CollegeSetup(
      studentName: 'Alexandria Student',
      collegeName: 'City College of Engineering and Technology',
      course: 'Bachelor of Technology',
      branch: 'Computer Science and Engineering',
      semesterNumber: 5,
      academicYear: '2026-2027',
      semesterStartDate: DateTime(2026, 8, 1),
      semesterEndDate: DateTime(2026, 12, 20),
      defaultAttendanceTarget: 0.75,
    ),
  );
  final semester = (await database.semestersDao.findActive())!;
  return database
      .into(database.subjects)
      .insert(
        SubjectsCompanion.insert(
          semesterId: semester.id,
          name: 'Responsive Design Systems',
          shortCode: const Value('RDS'),
          professor: const Value('Professor Alexandria Johnson'),
          room: const Value('Innovation Laboratory 204'),
          attendanceTarget: const Value(0.75),
          displayColor: 0xFF4758D6,
        ),
      );
}

Future<void> _disposeApp(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 1));
}
