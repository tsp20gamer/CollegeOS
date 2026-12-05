import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

/// How far a finger travels, as a share of the screen width, to carry the
/// selection one whole tab over. The pill follows the finger at this rate.
const double kTabSwipeDistanceFraction = .6;

/// Share of a tab the drag must cover, on release, to commit to the
/// neighbour. Anything shorter snaps back.
const double kTabSwipeCommitFraction = .35;

/// A quick flick commits even when it is short.
const double kTabSwipeFlingVelocity = 650;

/// How far the edge tabs give before they stop: a drag past the first or last
/// tab moves the pill this share of the finger, then holds.
const double kTabSwipeEdgeResistance = .15;

/// Live state of a horizontal swipe between tabs, shared by the content
/// detector and the nav bar so the pill can follow the finger.
///
/// [position] is the selection as a fractional tab index (1.4 = 40% of the way
/// from tab 1 to tab 2) while a finger is down, and null otherwise. When the
/// finger lifts, [settleTarget] names the tab the pill is now heading to, so
/// the bar animates from where the finger left it straight there.
class TabSwipeController extends ChangeNotifier {
  double? _position;
  int? _settleTarget;

  double? get position => _position;
  int? get settleTarget => _settleTarget;
  bool get isDragging => _position != null;

  void update(double position) {
    _position = position;
    _settleTarget = null;
    notifyListeners();
  }

  /// The finger lifted: the pill settles on [target].
  void release(int target) {
    if (_position == null) return;
    _position = null;
    _settleTarget = target;
    notifyListeners();
  }

  /// A drag that ended without a gesture outcome (cancelled).
  void cancel(int current) => release(current);
}

/// The tab a swipe lands on when the finger lifts.
///
/// [position] is the fractional index under the finger; [velocity] is the
/// finger's horizontal speed in logical px/s, already signed so that a
/// positive value moves towards higher indexes. One swipe moves one tab.
@visibleForTesting
int tabSwipeTarget({
  required int current,
  required double position,
  required double velocity,
  required int count,
}) {
  final delta = position - current;
  var target = current;
  if (velocity.abs() >= kTabSwipeFlingVelocity) {
    // A flick decides by direction, unless it is clearly flicked back.
    if (velocity > 0 && delta > -kTabSwipeCommitFraction) target = current + 1;
    if (velocity < 0 && delta < kTabSwipeCommitFraction) target = current - 1;
  } else if (delta >= kTabSwipeCommitFraction) {
    target = current + 1;
  } else if (delta <= -kTabSwipeCommitFraction) {
    target = current - 1;
  }
  return target.clamp(0, count - 1);
}

/// Turns a raw finger offset into the fractional tab index the pill shows.
///
/// [dx] is how far the finger moved (positive = towards the next tab), as a
/// share of one tab's swipe distance. Past the first or last tab the pill
/// gives a little and stops.
@visibleForTesting
double tabSwipePosition({
  required int current,
  required double progress,
  required int count,
}) {
  final raw = current + progress.clamp(-1.0, 1.0);
  if (raw < 0) return math.max(raw * kTabSwipeEdgeResistance, -.15);
  final last = (count - 1).toDouble();
  if (raw > last) {
    return math.min(last + (raw - last) * kTabSwipeEdgeResistance, last + .15);
  }
  return raw;
}

/// Swipe left/right anywhere on the shell's content to move to the
/// neighbouring tab.
///
/// The detector joins the gesture arena *outside* every screen, so any
/// horizontal scroller, carousel, text field, slider or zoomed viewer inside a
/// screen claims the drag first and keeps it. It only starts when [canStart]
/// allows the touch (the tab is on its root page, the touch is clear of the
/// system back-gesture edges), and it never moves more than one tab per
/// swipe.
class TabSwipeDetector extends StatefulWidget {
  const TabSwipeDetector({
    required this.controller,
    required this.currentIndex,
    required this.count,
    required this.canStart,
    required this.onSwipe,
    required this.child,
    super.key,
  });

  final TabSwipeController controller;
  final int currentIndex;
  final int count;

  /// Asked on every touch-down whether a tab swipe may begin from it.
  final bool Function(Offset globalPosition) canStart;

  /// Called on release with the neighbouring tab the swipe committed to.
  final ValueChanged<int> onSwipe;
  final Widget child;

  @override
  State<TabSwipeDetector> createState() => _TabSwipeDetectorState();
}

class _TabSwipeDetectorState extends State<TabSwipeDetector> {
  double _downX = 0;
  double _width = 1;
  int _from = 0;

  /// +1 when a leftward finger means the next tab (left-to-right layouts).
  double get _sign =>
      Directionality.of(context) == TextDirection.rtl ? 1.0 : -1.0;

  // The pill tracks the finger from where it first touched, so the few
  // pixels of touch slop before the drag is recognised are not lost.
  void _down(DragDownDetails details) => _downX = details.globalPosition.dx;

  void _start(DragStartDetails details) {
    _from = widget.currentIndex;
    _width = math.max(1, (context.size?.width ?? 1) * kTabSwipeDistanceFraction);
    widget.controller.update(_from.toDouble());
  }

  void _update(DragUpdateDetails details) {
    final dx = details.globalPosition.dx - _downX;
    widget.controller.update(
      tabSwipePosition(
        current: _from,
        progress: _sign * dx / _width,
        count: widget.count,
      ),
    );
  }

  void _end(DragEndDetails details) {
    final position = widget.controller.position ?? _from.toDouble();
    final target = tabSwipeTarget(
      current: _from,
      position: position,
      velocity: _sign * (details.primaryVelocity ?? 0),
      count: widget.count,
    );
    widget.controller.release(target);
    if (target != _from) widget.onSwipe(target);
  }

  void _cancel() => widget.controller.cancel(_from);

  @override
  Widget build(BuildContext context) {
    return RawGestureDetector(
      behavior: HitTestBehavior.translucent,
      gestures: {
        _TabSwipeRecognizer: GestureRecognizerFactoryWithHandlers<
          _TabSwipeRecognizer
        >(() => _TabSwipeRecognizer(debugOwner: this), (recognizer) {
          recognizer
            ..allowed = widget.canStart
            ..onDown = _down
            ..onStart = _start
            ..onUpdate = _update
            ..onEnd = _end
            ..onCancel = _cancel;
        }),
      },
      child: widget.child,
    );
  }
}

/// A horizontal drag that only competes for touches the shell allows, and
/// only for touch/stylus (a mouse or trackpad drag on content stays content).
class _TabSwipeRecognizer extends HorizontalDragGestureRecognizer {
  _TabSwipeRecognizer({super.debugOwner})
    : super(
        supportedDevices: const {
          PointerDeviceKind.touch,
          PointerDeviceKind.stylus,
          PointerDeviceKind.invertedStylus,
        },
      );

  bool Function(Offset globalPosition) allowed = _always;

  static bool _always(Offset _) => true;

  @override
  bool isPointerAllowed(PointerEvent event) =>
      super.isPointerAllowed(event) && allowed(event.position);
}
