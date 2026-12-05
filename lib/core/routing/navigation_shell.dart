import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:college_os/core/routing/tab_swipe.dart';
import 'package:college_os/core/theme/animation_tokens.dart';
import 'package:college_os/core/theme/color_tokens.dart';
import 'package:college_os/core/theme/dimensions.dart';
import 'package:college_os/core/theme/radius.dart';
import 'package:college_os/core/theme/spacing.dart';
import 'package:college_os/shared/widgets/college_nav_icons.dart';
import 'package:college_os/shared/widgets/press_scale.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

/// Text scaling ceiling for destination labels.
const double _maxLabelTextScaleFactor = 1.3;

/// Tracking applied to every destination label.
const double _dockLabelLetterSpacing = .1;

/// Corner radius of the dock.
///
/// Large enough that the strip reads as one smooth floating surface, and well
/// clear of a pill radius, which would clamp to half the dock's height.
const double _dockRadius = AppRadius.xl;

/// How far the dock floats from the left and right screen edges.
const double _dockHorizontalMargin = AppSpacing.md;

/// How far the dock floats above the system navigation area.
const double _dockBottomGap = AppSpacing.sm;

/// Blur applied to whatever passes behind the dock.
const double _glassBlurSigma = 24;

/// Blur radius of the one soft shadow that lifts the dock off the page.
const double _dockShadowBlur = 24;

/// Dock fill.
///
/// A light translucency lets the page tint the glass on the dark theme; the
/// light theme needs the opposite, an almost-opaque white that stays legible
/// over a near-white page without turning into a solid bar.
const Color _darkGlassFill = Color(0x14FFFFFF);
const Color _lightGlassFill = Color(0xBFFFFFFF);

/// Hairline rim: a whisper of white over dark glass, of black over light.
const Color _darkGlassRim = Color(0x14FFFFFF);
const Color _lightGlassRim = Color(0x0F000000);

/// Height of the selected destination's pill.
const double _pillHeight = 44;

/// Room between the pill's edge and its icon or name.
const double _pillHorizontalPadding = 12;

/// Space between the selected icon and its name.
const double _pillIconLabelGap = 8;

/// Size of every destination's glyph box.
const double _pillIconSize = 24;

/// Extra width a slot gains beyond its name, so the pill never touches the
/// neighbouring icons.
const double _pillSlack = 20;

/// Smallest gap kept between a pill and its slot's edges.
const double _pillOuterInset = 2;

/// Share of a pill's opening before its name starts to fade in.
const double _labelRevealStart = .5;

/// How far the name slides in from behind the icon.
const double _pillLabelSlide = 8;

/// Type size of the name inside the pill.
const double _pillLabelFontSize = 13;

/// Horizontal room between the dock's rim and the first and last slots.
const double _dockInnerPadding = 6;

/// Narrowest an icon-only slot may get before names are capped.
const double _minSlotWidth = 44;

/// How far the page drifts with the finger during a tab swipe, at a full tab.
///
/// Only a hint of movement: the page itself does not slide out, the nav pill
/// is what tracks the finger.
const double _swipeContentDrift = 28;

/// The feature each destination represents, in navigation order.
AppFeature featureForIndex(int index) => AppFeature.values[index];

// ─── Navigation Shell ───────────────────────────────────────────────────────

class NavigationShell extends StatefulWidget {
  const NavigationShell({required this.navigationShell, super.key});

  final StatefulNavigationShell navigationShell;

  @override
  State<NavigationShell> createState() => _NavigationShellState();
}

class _NavigationShellState extends State<NavigationShell>
    with TickerProviderStateMixin {
  late final _transition = AnimationController(
    vsync: this,
    duration: AppDurations.fast,
    value: 1,
  );

  /// Where the incoming page starts: from the right when moving to a later
  /// tab, from the left when moving to an earlier one.
  final _slideTween = Tween<Offset>(
    begin: const Offset(AppMotion.dockPageSlideFraction, 0),
    end: Offset.zero,
  );
  late final _slide = _slideTween
      .chain(CurveTween(curve: AppCurves.standard))
      .animate(_transition);
  late final _fade = Tween<double>(
    begin: AppMotion.dockPageFadeOutOpacity,
    end: 1.0,
  ).chain(CurveTween(curve: AppCurves.standard)).animate(_transition);

  /// Tracks the dock's visibility for hide-on-scroll.
  final ValueNotifier<bool> _dockVisible = ValueNotifier(true);

  /// A horizontal swipe on the content, shared with the dock so its pill
  /// follows the finger.
  final _swipe = TabSwipeController();

  /// Brings the page's small swipe drift back to rest when a swipe is let go
  /// without changing tab.
  late final _driftBack = AnimationController(
    vsync: this,
    duration: AppDurations.dockExpand,
  );
  double _driftAtRelease = 0;

  @override
  void initState() {
    super.initState();
    _swipe.addListener(_handleSwipe);
  }

  bool get _reduceMotion =>
      MediaQuery.disableAnimationsOf(context) ||
      MediaQuery.accessibleNavigationOf(context);

  @override
  void didUpdateWidget(covariant NavigationShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    final from = oldWidget.navigationShell.currentIndex;
    final to = widget.navigationShell.currentIndex;
    if (from != to && !_reduceMotion) {
      final towardsLater = to > from;
      final ltr = Directionality.of(context) == TextDirection.ltr;
      _slideTween.begin = Offset(
        (towardsLater == ltr ? 1 : -1) * AppMotion.dockPageSlideFraction,
        0,
      );
      _transition.forward(from: 0);
      // Always show dock when switching tabs.
      _dockVisible.value = true;
    }
  }

  @override
  void dispose() {
    _swipe
      ..removeListener(_handleSwipe)
      ..dispose();
    _driftBack.dispose();
    _transition.dispose();
    _dockVisible.dispose();
    super.dispose();
  }

  /// The page's sideways drift for the swipe in progress (or settling).
  double get _drift {
    if (_reduceMotion) return 0;
    final position = _swipe.position;
    if (position != null) {
      final ltr = Directionality.of(context) == TextDirection.ltr;
      final delta = position - widget.navigationShell.currentIndex;
      return (ltr ? -1 : 1) * delta.clamp(-1.0, 1.0) * _swipeContentDrift;
    }
    if (!_driftBack.isAnimating) return 0;
    return _driftAtRelease *
        (1 - AppCurves.dockExpand.transform(_driftBack.value));
  }

  void _handleSwipe() {
    if (_swipe.isDragging) {
      _lastDragPosition = _swipe.position!;
      // The dock may be tucked away by hide-on-scroll; a swipe brings it back
      // so the pill can be seen following the finger.
      _dockVisible.value = true;
      _driftBack.stop();
      return;
    }
    final settlingHere =
        _swipe.settleTarget == widget.navigationShell.currentIndex;
    if (settlingHere && !_reduceMotion) {
      // Let go short of the next tab: ease the page back to rest. (A swipe
      // that changes tab hands over to the incoming page's own motion.)
      final ltr = Directionality.of(context) == TextDirection.ltr;
      _driftAtRelease = _lastDrift(ltr);
      _driftBack.forward(from: 0);
    }
  }

  double _lastDragPosition = 0;

  double _lastDrift(bool ltr) {
    final delta = _lastDragPosition - widget.navigationShell.currentIndex;
    return (ltr ? -1 : 1) * delta.clamp(-1.0, 1.0) * _swipeContentDrift;
  }

  /// Whether a touch at [globalPosition] may start a tab swipe.
  ///
  /// Only on a tab's own root page (a detail page pushed inside the tab keeps
  /// its own horizontal gestures and back behaviour), and never inside the
  /// strips Android reserves for its back gesture.
  bool _canStartSwipe(Offset globalPosition) {
    final shell = widget.navigationShell;
    final branch = shell.route.branches[shell.currentIndex];
    if (branch.navigatorKey.currentState?.canPop() ?? false) return false;
    final width = MediaQuery.sizeOf(context).width;
    final gestureInsets = MediaQuery.systemGestureInsetsOf(context);
    if (globalPosition.dx < gestureInsets.left) return false;
    if (globalPosition.dx > width - gestureInsets.right) return false;
    return true;
  }

  bool _handleScrollNotification(ScrollNotification notification) {
    if (_reduceMotion) return false;
    if (notification is UserScrollNotification) {
      switch (notification.direction) {
        case ScrollDirection.forward:
          _dockVisible.value = true;
        case ScrollDirection.reverse:
          _dockVisible.value = false;
        case ScrollDirection.idle:
          break;
      }
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final currentIndex = widget.navigationShell.currentIndex;
    return NotificationListener<ScrollNotification>(
      onNotification: _handleScrollNotification,
      child: Scaffold(
        key: const Key('navigation_shell_scaffold'),
        extendBody: true,
        body: TabSwipeDetector(
          key: const Key('tab_swipe_detector'),
          controller: _swipe,
          currentIndex: currentIndex,
          count: CollegeNavigationBar.destinations.length,
          canStart: _canStartSwipe,
          onSwipe: _selectDestination,
          child: ClipRect(
            child: AnimatedBuilder(
              animation: Listenable.merge([_swipe, _driftBack]),
              builder: (context, child) {
                return Transform.translate(
                  key: const Key('tab_swipe_drift'),
                  offset: Offset(_drift, 0),
                  child: child,
                );
              },
              child: FadeTransition(
                opacity: _fade,
                child: SlideTransition(
                  key: const Key('dock_page_motion'),
                  position: _slide,
                  child: RepaintBoundary(child: widget.navigationShell),
                ),
              ),
            ),
          ),
        ),
        bottomNavigationBar: _AnimatedDockVisibility(
          visible: _dockVisible,
          reduceMotion: _reduceMotion,
          child: CollegeNavigationBar(
            selectedIndex: currentIndex,
            onSelected: _selectDestination,
            swipe: _swipe,
          ),
        ),
      ),
    );
  }

  /// Every tab change, by tap or by swipe, goes through here.
  ///
  /// A light selection tick marks a real change of tab; re-tapping the open
  /// tab (which returns it to its first page) stays silent. The app has no
  /// in-app haptics switch, and Android itself drops this tick when the
  /// phone's touch-feedback setting is off.
  void _selectDestination(int index) {
    final current = widget.navigationShell.currentIndex;
    if (index != current) HapticFeedback.selectionClick();
    widget.navigationShell.goBranch(index, initialLocation: index == current);
  }
}

// ─── Dock hide/show on scroll ───────────────────────────────────────────────

class _AnimatedDockVisibility extends StatelessWidget {
  const _AnimatedDockVisibility({
    required this.visible,
    required this.reduceMotion,
    required this.child,
  });

  final ValueNotifier<bool> visible;
  final bool reduceMotion;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: visible,
      builder: (context, isVisible, child) {
        return AnimatedSlide(
          offset: isVisible ? Offset.zero : const Offset(0, 1.5),
          duration: reduceMotion ? Duration.zero : AppDurations.slow,
          curve: isVisible ? AppCurves.dockReveal : Curves.easeInCubic,
          child: AnimatedOpacity(
            opacity: isVisible ? 1.0 : 0.0,
            duration: reduceMotion
                ? Duration.zero
                : const Duration(milliseconds: 200),
            child: child!,
          ),
        );
      },
      child: child,
    );
  }
}

// ─── Floating Glass Dock: Expanding Label ────────────────────────────────

/// The app's floating navigation dock, in the "expanding label" style.
///
/// A translucent, blurred strip that hovers above the content. The selected
/// destination grows into a tinted pill that carries its icon and its name;
/// every other destination shrinks to a plain icon:
/// - choosing a destination widens its pill while the old pill narrows, both
///   in one motion, so the row never jumps and the dock keeps its width;
/// - the old label fades out first and the new one slides in once its pill
///   has room, so two names are never fighting for the same space;
/// - the icon turns from outline to solid as its pill opens (and back as it
///   closes), with a slight swell mid-way;
/// - reduced motion swaps instantly, with no width, fade or icon animation.
class CollegeNavigationBar extends StatefulWidget {
  const CollegeNavigationBar({
    required this.selectedIndex,
    required this.onSelected,
    this.swipe,
    super.key,
  });

  final int selectedIndex;
  final ValueChanged<int> onSelected;

  /// A swipe across the content. While a finger is down the pill follows it:
  /// its place and width, the icon fill and the name all track the drag; on
  /// release it settles with the usual 360 ms motion. Under reduce motion the
  /// pill stays put during the drag and simply switches on release.
  final TabSwipeController? swipe;

  // Each destination carries its CollegeOS glyph (college_nav_icons.dart): one
  // hand-drawn family on a 24-unit grid with a shared 1.75 dp stroke, round
  // caps and joins and matched optical size. A destination's glyph is its
  // outline while it is an icon-only slot and turns solid as its pill opens,
  // driven by the same expansion as the pill, so the icon never runs ahead of
  // or behind the motion around it (and simply snaps under reduce motion).
  static const destinations =
      <({String label, CollegeNavGlyph glyph, Key key})>[
        (label: 'Home', glyph: CollegeNavGlyph.home, key: Key('nav_home')),
        (
          label: 'Attendance',
          glyph: CollegeNavGlyph.attendance,
          key: Key('nav_attendance'),
        ),
        (
          label: 'Timetable',
          glyph: CollegeNavGlyph.timetable,
          key: Key('nav_timetable'),
        ),
        (label: 'Tasks', glyph: CollegeNavGlyph.tasks, key: Key('nav_tasks')),
        (label: 'Notes', glyph: CollegeNavGlyph.notes, key: Key('nav_notes')),
      ];

  /// The label style every pill uses, before the dock's text-scale clamp.
  static TextStyle labelStyle(ThemeData theme) =>
      (theme.textTheme.labelLarge ?? const TextStyle()).copyWith(
        fontSize: _pillLabelFontSize,
        fontWeight: FontWeight.w600,
        letterSpacing: _dockLabelLetterSpacing,
        height: 1.1,
      );

  @override
  State<CollegeNavigationBar> createState() => _CollegeNavigationBarState();
}

class _CollegeNavigationBarState extends State<CollegeNavigationBar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _expand = AnimationController(
    vsync: this,
    duration: AppDurations.dockExpand,
    value: 1,
  );

  /// How expanded each destination was when the current motion started.
  late List<double> _from = _expansionsFor(widget.selectedIndex);

  /// How expanded each destination is when the current motion ends.
  late List<double> _to = _from;

  static List<double> _expansionsFor(int selected) => [
    for (var i = 0; i < CollegeNavigationBar.destinations.length; i++)
      i == selected ? 1.0 : 0.0,
  ];

  bool get _reduceMotion =>
      MediaQuery.disableAnimationsOf(context) ||
      MediaQuery.accessibleNavigationOf(context);

  /// The last expansions drawn under the finger, so a release settles from
  /// exactly where the pill was left.
  List<double>? _underFinger;

  /// Expansions with the selection at fractional [position]: the two tabs
  /// either side of the finger share one pill between them.
  static List<double> _expansionsAt(double position) => [
    for (var i = 0; i < CollegeNavigationBar.destinations.length; i++)
      (1 - (position - i).abs()).clamp(0.0, 1.0),
  ];

  @override
  void initState() {
    super.initState();
    widget.swipe?.addListener(_handleSwipe);
  }

  void _handleSwipe() {
    final swipe = widget.swipe!;
    if (swipe.isDragging) {
      if (_reduceMotion) return;
      _expand.stop();
      _underFinger = _expansionsAt(swipe.position!);
      return;
    }
    // Released: settle from under the finger to the tab the swipe chose.
    final target = swipe.settleTarget ?? widget.selectedIndex;
    _from = _underFinger ?? _expansions;
    _underFinger = null;
    _to = _expansionsFor(target);
    if (_reduceMotion) {
      _expand.value = 1;
    } else {
      _expand.forward(from: 0);
    }
  }

  /// Current expansion of every destination, 0 (icon only) to 1 (full pill).
  List<double> get _expansions {
    final underFinger = _underFinger;
    if (underFinger != null) return underFinger;
    final t = AppCurves.dockExpand.transform(_expand.value);
    return [
      for (var i = 0; i < _to.length; i++) _from[i] + (_to[i] - _from[i]) * t,
    ];
  }

  @override
  void didUpdateWidget(covariant CollegeNavigationBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.swipe != widget.swipe) {
      oldWidget.swipe?.removeListener(_handleSwipe);
      widget.swipe?.addListener(_handleSwipe);
    }
    if (oldWidget.selectedIndex == widget.selectedIndex) return;
    // A swipe already sent the pill on its way to this tab.
    if (listEquals(_to, _expansionsFor(widget.selectedIndex)) &&
        _underFinger == null) {
      return;
    }
    // Start from wherever the row is now, so a tap mid-motion retargets
    // smoothly instead of snapping back first.
    _from = _expansions;
    _to = _expansionsFor(widget.selectedIndex);
    if (_reduceMotion) {
      _expand.value = 1;
    } else {
      _expand.forward(from: 0);
    }
  }

  @override
  void dispose() {
    widget.swipe?.removeListener(_handleSwipe);
    _expand.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    // Every feature resolves to the one Electric Cobalt accent; mounting the
    // dock without the app theme still yields the primary colour.
    final accent =
        theme
            .extension<FeatureColors>()
            ?.of(featureForIndex(widget.selectedIndex))
            .accent ??
        theme.colorScheme.primary;
    final palette = _PillPalette.resolve(
      accent: accent,
      isDark: isDark,
      inactive: theme.colorScheme.onSurfaceVariant,
    );
    final systemInset = MediaQuery.paddingOf(context).bottom;
    final textScaler = MediaQuery.textScalerOf(
      context,
    ).clamp(maxScaleFactor: _maxLabelTextScaleFactor);
    final labelStyle = CollegeNavigationBar.labelStyle(
      theme,
    ).copyWith(color: palette.foreground);
    const destinations = CollegeNavigationBar.destinations;

    return Semantics(
      container: true,
      label: 'Main navigation',
      child: Padding(
        // The dock floats: it keeps its distance from the screen edges and from
        // the system navigation area rather than sitting flush with either.
        padding: EdgeInsets.fromLTRB(
          _dockHorizontalMargin,
          0,
          _dockHorizontalMargin,
          systemInset + _dockBottomGap,
        ),
        child: DecoratedBox(
          key: const Key('navigation_bar_surface'),
          decoration: BoxDecoration(
            color: isDark ? _darkGlassFill : _lightGlassFill,
            borderRadius: BorderRadius.circular(_dockRadius),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? .30 : .08),
                blurRadius: _dockShadowBlur,
                spreadRadius: -8,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          // The blur sits inside the rounded clip and the hairline rim is
          // painted on top of it: a border on the outer box would be buried
          // under the blurred layer.
          child: ClipRRect(
            borderRadius: BorderRadius.circular(_dockRadius),
            child: BackdropFilter(
              filter: ImageFilter.blur(
                sigmaX: _glassBlurSigma,
                sigmaY: _glassBlurSigma,
              ),
              child: DecoratedBox(
                key: const Key('navigation_bar_rim'),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(_dockRadius),
                  border: Border.all(
                    color: isDark ? _darkGlassRim : _lightGlassRim,
                  ),
                ),
                child: SizedBox(
                  height: AppLayout.navigationBarHeight,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: _dockInnerPadding,
                    ),
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final labelWidths = _labelWidths(
                          style: labelStyle,
                          textScaler: textScaler,
                          rowWidth: constraints.maxWidth,
                        );
                        return AnimatedBuilder(
                          animation: Listenable.merge([_expand, widget.swipe]),
                          builder: (context, _) {
                            final expansions = _expansions;
                            final slots = _slotWidths(
                              rowWidth: constraints.maxWidth,
                              labelWidths: labelWidths,
                              expansions: expansions,
                            );
                            return Row(
                              children: [
                                for (
                                  var index = 0;
                                  index < destinations.length;
                                  index++
                                )
                                  SizedBox(
                                    width: slots[index],
                                    child: _ExpandingDestination(
                                      key: destinations[index].key,
                                      index: index,
                                      label: destinations[index].label,
                                      glyph: destinations[index].glyph,
                                      selected: widget.selectedIndex == index,
                                      expansion: expansions[index],
                                      labelWidth: labelWidths[index],
                                      labelStyle: labelStyle,
                                      palette: palette,
                                      onTap: () => widget.onSelected(index),
                                    ),
                                  ),
                              ],
                            );
                          },
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The width each destination's name needs inside its pill.
  ///
  /// Names are measured at the clamped text scale the pill renders with. If
  /// the screen is too narrow for the widest name next to four icon slots,
  /// every name is capped to the room there is (and drawn scaled down), so the
  /// row never overflows; with no room at all the dock falls back to icons.
  List<double> _labelWidths({
    required TextStyle style,
    required TextScaler textScaler,
    required double rowWidth,
  }) {
    const destinations = CollegeNavigationBar.destinations;
    final cap =
        rowWidth -
        destinations.length * _minSlotWidth -
        _pillIconLabelGap -
        _pillSlack;
    final painter = TextPainter(
      textDirection: TextDirection.ltr,
      maxLines: 1,
      textScaler: textScaler,
    );
    final widths = <double>[];
    for (final destination in destinations) {
      painter.text = TextSpan(text: destination.label, style: style);
      painter.layout();
      final measured = painter.width.ceilToDouble();
      widths.add(cap <= 0 ? 0 : math.min(measured, cap));
    }
    painter.dispose();
    return widths;
  }

  /// Splits the row between the destinations for the current expansions.
  ///
  /// Each destination gets an equal share of what is left after the expanded
  /// pills take their extra room, so the row always fills the dock exactly —
  /// one pill growing is paid for by every other slot narrowing a little.
  List<double> _slotWidths({
    required double rowWidth,
    required List<double> labelWidths,
    required List<double> expansions,
  }) {
    final extras = [
      for (var i = 0; i < labelWidths.length; i++)
        labelWidths[i] <= 0
            ? 0.0
            : (labelWidths[i] + _pillIconLabelGap + _pillSlack) * expansions[i],
    ];
    final totalExtra = extras.fold<double>(0, (sum, extra) => sum + extra);
    final base = math.max(0.0, (rowWidth - totalExtra) / labelWidths.length);
    return [for (final extra in extras) base + extra];
  }
}

/// The colours the pill and its contents are drawn in.
class _PillPalette {
  const _PillPalette({
    required this.fill,
    required this.border,
    required this.foreground,
    required this.inactive,
  });

  /// The dark theme lets the cobalt glow through a deeper tint and lifts the
  /// selected icon and name towards white, as the glass does around it; the
  /// light theme keeps a pale wash with cobalt type for contrast on white.
  factory _PillPalette.resolve({
    required Color accent,
    required bool isDark,
    required Color inactive,
  }) {
    return isDark
        ? _PillPalette(
            fill: accent.withValues(alpha: .20),
            border: accent.withValues(alpha: .42),
            foreground: Color.lerp(accent, Colors.white, .55)!,
            inactive: inactive,
          )
        : _PillPalette(
            fill: accent.withValues(alpha: .10),
            border: accent.withValues(alpha: .26),
            foreground: accent,
            inactive: inactive,
          );
  }

  final Color fill;
  final Color border;
  final Color foreground;
  final Color inactive;
}

// ─── Expanding Destination ───────────────────────────────────────────────

class _ExpandingDestination extends StatelessWidget {
  const _ExpandingDestination({
    required this.index,
    required this.label,
    required this.glyph,
    required this.selected,
    required this.expansion,
    required this.labelWidth,
    required this.labelStyle,
    required this.palette,
    required this.onTap,
    super.key,
  });

  final int index;
  final String label;
  final CollegeNavGlyph glyph;
  final bool selected;

  /// 0 is a plain icon, 1 is the full pill with its name.
  final double expansion;

  /// Room the name takes inside the full pill.
  final double labelWidth;
  final TextStyle labelStyle;
  final _PillPalette palette;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = expansion.clamp(0.0, 1.0);
    final hasLabel = labelWidth > 0;
    // The name only appears once its pill is more than half open, and is the
    // first thing to go when the pill closes. Half way between two tabs (a tap
    // mid-flight, or a finger held mid-swipe) both pills are icon-only, so no
    // half-cut name is ever left on screen.
    final reveal = const Interval(_labelRevealStart, 1).transform(t);
    final labelOpacity = Curves.easeOut.transform(reveal);
    final iconTint = Color.lerp(palette.inactive, palette.foreground, t)!;
    // The pill opens around its icon first and makes room for the name only
    // as the name appears, so it never carries an empty tail.
    final contentWidth =
        _pillIconSize +
        (hasLabel ? (_pillIconLabelGap + labelWidth) * reveal : 0);

    return IndexedSemantics(
      index: index,
      child: Semantics(
        button: true,
        selected: selected,
        label: label,
        child: ExcludeSemantics(
          child: PressScale(
            pressedScale: .94,
            child: InkWell(
              key: ValueKey('dock_tap_${label.toLowerCase()}'),
              onTap: onTap,
              customBorder: const StadiumBorder(),
              splashColor: palette.foreground.withValues(alpha: .10),
              highlightColor: Colors.transparent,
              child: SizedBox(
                height: AppLayout.navigationBarHeight,
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final pillWidth = math.min(
                      constraints.maxWidth - _pillOuterInset * 2,
                      contentWidth + _pillHorizontalPadding * 2,
                    );
                    return Stack(
                      alignment: Alignment.center,
                      children: [
                        // The pill: grows with its name and fades as it closes.
                        if (t > 0)
                          Opacity(
                            opacity: t,
                            child: DecoratedBox(
                              key: Key('dock_pill_$label'),
                              decoration: ShapeDecoration(
                                color: palette.fill,
                                shape: StadiumBorder(
                                  side: BorderSide(color: palette.border),
                                ),
                              ),
                              child: SizedBox(
                                width: math.max(0, pillWidth),
                                height: _pillHeight,
                              ),
                            ),
                          ),
                        // Icon, then the name sliding out beside it. The pill's
                        // own extent is the only clip, so the name is never
                        // cut short inside a pill that already has room.
                        ClipRect(
                          child: SizedBox(
                            width: math.max(0, pillWidth - _pillOuterInset * 2),
                            height: _pillHeight,
                            child: Center(
                              child: SizedBox(
                                width: contentWidth,
                                child: OverflowBox(
                                  alignment: Alignment.centerLeft,
                                  maxWidth: double.infinity,
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      CollegeNavIcon(
                                        key: ValueKey('dock_icon_$label'),
                                        glyph: glyph,
                                        color: iconTint,
                                        active: t,
                                        size: _pillIconSize,
                                      ),
                                      if (hasLabel && reveal > 0) ...[
                                        SizedBox(
                                          width: _pillIconLabelGap * reveal,
                                        ),
                                        SizedBox(
                                          width: labelWidth * reveal,
                                          child: _PillLabel(
                                            label: label,
                                            width: labelWidth,
                                            style: labelStyle,
                                            opacity: labelOpacity,
                                            slide:
                                                (1 - labelOpacity) *
                                                -_pillLabelSlide,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ─── Pill Label ──────────────────────────────────────────────────────────

class _PillLabel extends StatelessWidget {
  const _PillLabel({
    required this.label,
    required this.width,
    required this.style,
    required this.opacity,
    required this.slide,
  });

  final String label;

  /// Full width of the name; the pill reveals it from the left.
  final double width;
  final TextStyle style;
  final double opacity;

  /// Horizontal offset, so the name slides out from behind the icon.
  final double slide;

  @override
  Widget build(BuildContext context) {
    return OverflowBox(
      alignment: Alignment.centerLeft,
      minWidth: width,
      maxWidth: width,
      child: Transform.translate(
        offset: Offset(slide, 0),
        child: Opacity(
          opacity: opacity,
          child: MediaQuery.withClampedTextScaling(
            maxScaleFactor: _maxLabelTextScaleFactor,
            child: SizedBox(
              width: width,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  label,
                  key: Key('dock_label_$label'),
                  style: style,
                  maxLines: 1,
                  softWrap: false,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
