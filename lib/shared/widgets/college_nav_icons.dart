import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// The navigation dock's five destinations, as CollegeOS's own glyphs.
enum CollegeNavGlyph { home, attendance, timetable, tasks, notes }

/// One CollegeOS navigation icon, drawn as vector strokes on a 24×24 grid.
///
/// The set shares one construction so it reads as a family: a 1.75 unit
/// stroke (at 24 dp) with round caps and joins, ~3 unit corner radii, and
/// every glyph optically sized inside a 3–21 unit live area.
///
/// [active] morphs the glyph from its outline (0) to its solid form (1): the
/// silhouette fills in while its inner details (door, tick, class blocks,
/// lines of writing) are cut through to whatever sits behind, so the solid
/// form stays legible on the tinted pill and on bare glass. Mid-morph the
/// glyph swells by up to [CollegeNavIcon.pulse] and settles back, so a value
/// that jumps straight from 0 to 1 (reduce motion) shows no movement at all.
class CollegeNavIcon extends StatelessWidget {
  const CollegeNavIcon({
    super.key,
    required this.glyph,
    required this.color,
    this.active = 0,
    this.size = 24,
  });

  /// How far the glyph swells at the middle of its outline-to-solid morph.
  static const double pulse = .08;

  /// Stroke width in grid units; equals dp when drawn at 24 dp.
  static const double strokeWidth = 1.75;

  final CollegeNavGlyph glyph;
  final Color color;

  /// 0 draws the outline, 1 the solid active form; values between morph.
  final double active;
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: CustomPaint(
      painter: CollegeNavIconPainter(
        glyph: glyph,
        color: color,
        active: active,
      ),
    ),
  );
}

/// Paints one [CollegeNavGlyph]; see [CollegeNavIcon].
class CollegeNavIconPainter extends CustomPainter {
  CollegeNavIconPainter({
    required this.glyph,
    required this.color,
    this.active = 0,
  });

  final CollegeNavGlyph glyph;
  final Color color;
  final double active;

  @override
  void paint(Canvas canvas, Size size) {
    final art = _art[glyph]!;
    final a = active.clamp(0.0, 1.0);
    final scale = size.shortestSide / 24;
    final swell = 1 + CollegeNavIcon.pulse * math.sin(math.pi * a);

    canvas
      ..save()
      ..translate(size.width / 2, size.height / 2)
      ..scale(scale * swell)
      ..translate(-12, -12);
    // Draw opaque inside a layer and apply the colour's own alpha once, so
    // overlapping strokes never darken where they meet, and so the cut-outs
    // erase only this glyph, never the pill behind it.
    canvas.saveLayer(
      const Rect.fromLTWH(-2, -2, 28, 28),
      Paint()..color = Color.fromRGBO(0, 0, 0, color.a),
    );
    final ink = color.withValues(alpha: 1);
    final stroke = _strokePaint(CollegeNavIcon.strokeWidth)..color = ink;
    if (a > 0) {
      final fill = Paint()..color = ink.withValues(alpha: a);
      for (final path in art.fills) {
        canvas.drawPath(path, fill);
      }
    }
    for (final path in art.strokes) {
      canvas.drawPath(path, stroke);
    }
    if (a > 0) {
      for (final cut in art.cuts) {
        final eraser =
            (cut.fill
                  ? (Paint()..style = PaintingStyle.fill)
                  : _strokePaint(cut.width))
              ..blendMode = BlendMode.dstOut
              ..color = Color.fromRGBO(0, 0, 0, a * cut.strength);
        canvas.drawPath(cut.path, eraser);
      }
    }
    for (final path in art.top) {
      canvas.drawPath(path, stroke);
    }
    canvas
      ..restore()
      ..restore();
  }

  static Paint _strokePaint(double width) => Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = width
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  @override
  bool shouldRepaint(CollegeNavIconPainter oldDelegate) =>
      oldDelegate.glyph != glyph ||
      oldDelegate.color != color ||
      oldDelegate.active != active;
}

/// A detail erased from the solid form.
class _Cut {
  const _Cut(
    this.path, {
    this.fill = false,
    this.width = CollegeNavIcon.strokeWidth,
    this.strength = 1,
  });

  final Path path;

  /// Erase the path's area instead of a stroke along it.
  final bool fill;
  final double width;

  /// 1 cuts all the way through; less leaves a tinted, duotone area.
  final double strength;
}

/// The vector art for one glyph, in 24×24 grid units.
class _GlyphArt {
  const _GlyphArt({
    required this.strokes,
    required this.fills,
    required this.cuts,
    required this.top,
  });

  /// The outline, drawn in both states.
  final List<Path> strokes;

  /// Areas filled in as the glyph turns solid.
  final List<Path> fills;

  /// Details erased from the solid form.
  final List<_Cut> cuts;

  /// Strokes drawn last, over the cuts (calendar rings).
  final List<Path> top;
}

// Generated from the same geometry as the exported SVGs
// (files/collegeos-navbar/icons/*.svg), so the app and the sheet agree.
final Map<CollegeNavGlyph, _GlyphArt> _art = {
  // Home: House with a rounded roof and an arched doorway; active: solid house, doorway cut through to the glass.
  CollegeNavGlyph.home: _GlyphArt(
    strokes: [
      Path()
        ..moveTo(4.5, 10.4)
        ..lineTo(10.55, 5.15)
        ..quadraticBezierTo(12, 3.9, 13.45, 5.15)
        ..lineTo(19.5, 10.4)
        ..lineTo(19.5, 17.25)
        ..quadraticBezierTo(19.5, 20, 16.75, 20)
        ..lineTo(7.25, 20)
        ..quadraticBezierTo(4.5, 20, 4.5, 17.25)
        ..close(),
      Path()
        ..moveTo(9.75, 20)
        ..lineTo(9.75, 16)
        ..quadraticBezierTo(9.75, 13.75, 12, 13.75)
        ..quadraticBezierTo(14.25, 13.75, 14.25, 16)
        ..lineTo(14.25, 20),
    ],
    fills: [
      Path()
        ..moveTo(4.5, 10.4)
        ..lineTo(10.55, 5.15)
        ..quadraticBezierTo(12, 3.9, 13.45, 5.15)
        ..lineTo(19.5, 10.4)
        ..lineTo(19.5, 17.25)
        ..quadraticBezierTo(19.5, 20, 16.75, 20)
        ..lineTo(7.25, 20)
        ..quadraticBezierTo(4.5, 20, 4.5, 17.25)
        ..close(),
    ],
    cuts: [
      _Cut(
        Path()
          ..moveTo(10.6, 21.5)
          ..lineTo(10.6, 16.2)
          ..quadraticBezierTo(10.6, 14.6, 12, 14.6)
          ..quadraticBezierTo(13.4, 14.6, 13.4, 16.2)
          ..lineTo(13.4, 21.5)
          ..close(),
        fill: true,
      ),
    ],
    top: const [],
  ),
  // Attendance: A student (head + shoulders) with a tick beside them — 'present'; active: solid student, tick stays a line.
  CollegeNavGlyph.attendance: _GlyphArt(
    strokes: [
      Path()..addOval(
        Rect.fromCircle(center: const Offset(9.25, 7.75), radius: 3.5),
      ),
      Path()
        ..moveTo(3, 19.75)
        ..cubicTo(3, 16.3, 5.7, 14, 9.25, 14)
        ..cubicTo(12.8, 14, 15.5, 16.3, 15.5, 19.75)
        ..close(),
      Path()
        ..moveTo(15.25, 10.75)
        ..lineTo(17.6, 13.1)
        ..lineTo(21.5, 9.1),
    ],
    fills: [
      Path()..addOval(
        Rect.fromCircle(center: const Offset(9.25, 7.75), radius: 3.5),
      ),
      Path()
        ..moveTo(3, 19.75)
        ..cubicTo(3, 16.3, 5.7, 14, 9.25, 14)
        ..cubicTo(12.8, 14, 15.5, 16.3, 15.5, 19.75)
        ..close(),
    ],
    cuts: const [],
    top: const [],
  ),
  // Timetable: Calendar page with binder rings and two staggered class blocks — a weekly schedule; active: solid page, header + blocks cut out.
  CollegeNavGlyph.timetable: _GlyphArt(
    strokes: [
      Path()..addRRect(
        RRect.fromLTRBR(3.5, 5.25, 20.5, 20.5, const Radius.circular(3)),
      ),
      Path()
        ..moveTo(3.5, 10)
        ..lineTo(20.5, 10),
      Path()
        ..moveTo(7.5, 13.75)
        ..lineTo(12.5, 13.75),
      Path()
        ..moveTo(11.5, 17)
        ..lineTo(16.5, 17),
    ],
    fills: [
      Path()..addRRect(
        RRect.fromLTRBR(3.5, 5.25, 20.5, 20.5, const Radius.circular(3)),
      ),
    ],
    cuts: [
      _Cut(
        Path()
          ..moveTo(3.5, 10)
          ..lineTo(20.5, 10),
      ),
      _Cut(
        Path()
          ..moveTo(7.5, 13.75)
          ..lineTo(12.5, 13.75),
      ),
      _Cut(
        Path()
          ..moveTo(11.5, 17)
          ..lineTo(16.5, 17),
      ),
      _Cut(
        Path()
          ..moveTo(8, 3.25)
          ..lineTo(8, 7),
        width: 4.25,
      ),
      _Cut(
        Path()
          ..moveTo(16, 3.25)
          ..lineTo(16, 7),
        width: 4.25,
      ),
    ],
    top: [
      Path()
        ..moveTo(8, 3.25)
        ..lineTo(8, 7),
      Path()
        ..moveTo(16, 3.25)
        ..lineTo(16, 7),
    ],
  ),
  // Tasks: Rounded checkbox with a bold tick — a to-do done; active: solid box, tick cut out.
  CollegeNavGlyph.tasks: _GlyphArt(
    strokes: [
      Path()..addRRect(
        RRect.fromLTRBR(4.25, 4.25, 19.75, 19.75, const Radius.circular(4.25)),
      ),
      Path()
        ..moveTo(8.25, 12.25)
        ..lineTo(10.85, 14.85)
        ..lineTo(15.85, 9.75),
    ],
    fills: [
      Path()..addRRect(
        RRect.fromLTRBR(4.25, 4.25, 19.75, 19.75, const Radius.circular(4.25)),
      ),
    ],
    cuts: [
      _Cut(
        Path()
          ..moveTo(8.25, 12.25)
          ..lineTo(10.85, 14.85)
          ..lineTo(15.85, 9.75),
      ),
    ],
    top: const [],
  ),
  // Notes: A page with a folded corner and two lines of writing; active: solid page, fold and lines cut out.
  CollegeNavGlyph.notes: _GlyphArt(
    strokes: [
      Path()
        ..moveTo(7.75, 3.5)
        ..lineTo(13.5, 3.5)
        ..lineTo(19, 9)
        ..lineTo(19, 17.75)
        ..quadraticBezierTo(19, 20.5, 16.25, 20.5)
        ..lineTo(7.75, 20.5)
        ..quadraticBezierTo(5, 20.5, 5, 17.75)
        ..lineTo(5, 6.25)
        ..quadraticBezierTo(5, 3.5, 7.75, 3.5)
        ..close(),
      Path()
        ..moveTo(13.5, 3.5)
        ..lineTo(13.5, 7)
        ..quadraticBezierTo(13.5, 9, 15.5, 9)
        ..lineTo(19, 9),
      Path()
        ..moveTo(8.5, 13)
        ..lineTo(15.5, 13),
      Path()
        ..moveTo(8.5, 16.5)
        ..lineTo(12.5, 16.5),
    ],
    fills: [
      Path()
        ..moveTo(7.75, 3.5)
        ..lineTo(13.5, 3.5)
        ..lineTo(19, 9)
        ..lineTo(19, 17.75)
        ..quadraticBezierTo(19, 20.5, 16.25, 20.5)
        ..lineTo(7.75, 20.5)
        ..quadraticBezierTo(5, 20.5, 5, 17.75)
        ..lineTo(5, 6.25)
        ..quadraticBezierTo(5, 3.5, 7.75, 3.5)
        ..close(),
    ],
    cuts: [
      _Cut(
        Path()
          ..moveTo(13.5, 3.5)
          ..lineTo(19, 9)
          ..lineTo(15.5, 9)
          ..quadraticBezierTo(13.5, 9, 13.5, 7)
          ..close(),
        fill: true,
        strength: 0.55,
      ),
      _Cut(
        Path()
          ..moveTo(13.5, 3.5)
          ..lineTo(13.5, 7)
          ..quadraticBezierTo(13.5, 9, 15.5, 9)
          ..lineTo(19, 9),
        width: 1,
      ),
      _Cut(
        Path()
          ..moveTo(8.5, 13)
          ..lineTo(15.5, 13),
      ),
      _Cut(
        Path()
          ..moveTo(8.5, 16.5)
          ..lineTo(12.5, 16.5),
      ),
    ],
    top: const [],
  ),
};
