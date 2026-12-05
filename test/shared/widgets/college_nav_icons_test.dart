import 'package:college_os/shared/widgets/college_nav_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('every glyph paints in outline, mid-morph and solid', (
    tester,
  ) async {
    for (final active in [0.0, .5, 1.0]) {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Row(
            children: [
              for (final glyph in CollegeNavGlyph.values)
                CollegeNavIcon(
                  key: ValueKey(glyph),
                  glyph: glyph,
                  color: const Color(0xFF2563EB),
                  active: active,
                ),
            ],
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      for (final glyph in CollegeNavGlyph.values) {
        expect(tester.getSize(find.byKey(ValueKey(glyph))), const Size(24, 24));
      }
    }
  });

  test('repaints only when what it draws changes', () {
    CollegeNavIconPainter painter({
      CollegeNavGlyph glyph = CollegeNavGlyph.home,
      Color color = const Color(0xFF2563EB),
      double active = 0,
    }) => CollegeNavIconPainter(glyph: glyph, color: color, active: active);

    expect(painter().shouldRepaint(painter()), isFalse);
    expect(painter().shouldRepaint(painter(active: .4)), isTrue);
    expect(painter().shouldRepaint(painter(color: Colors.white)), isTrue);
    expect(
      painter().shouldRepaint(painter(glyph: CollegeNavGlyph.notes)),
      isTrue,
    );
  });

  test('the set shares one stroke and a subtle mid-morph swell', () {
    expect(CollegeNavIcon.strokeWidth, 1.75);
    expect(CollegeNavIcon.pulse, inInclusiveRange(0, .1));
  });
}
