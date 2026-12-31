import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:manusa_app/core/fit_words.dart';

import 'helpers.dart';

void main() {
  setUpAll(loadFonts);

  const style = TextStyle(fontFamily: 'Atkinson', fontSize: 40);

  Future<RenderFitWords> pumpText(WidgetTester tester, String text, double width, {bool intrinsic = false}) async {
    final child = FitWords.text(text, style: style);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: SizedBox(
            width: width,
            child: intrinsic
                ? IntrinsicHeight(
                    child: Row(children: [Expanded(child: child)]),
                  )
                : child,
          ),
        ),
      ),
    );
    return tester.renderObject<RenderFitWords>(find.byType(FitWords));
  }

  testWidgets('textul care încape rămâne la mărimea lui', (tester) async {
    final box = await pumpText(tester, 'Înregistrarea e bună', 400);
    expect(box.scale, 1);
    expect(box.size.height, tester.getSize(find.byType(Text)).height);
  });

  testWidgets('numărul nu se desparte de „%”', (tester) async {
    final box = await pumpText(tester, 'Cu 33 % mai mare', 130);
    final paragraph = box.child! as RenderParagraph;
    final sign = paragraph.text.toPlainText().indexOf('%');
    double lineOf(int at) => paragraph.getBoxesForSelection(TextSelection(baseOffset: at, extentOffset: at + 1)).single.top;
    expect(box.size.height, greaterThan(80), reason: 'textul trece pe mai multe rânduri');
    expect(lineOf(sign), lineOf(sign - 2));
  });

  testWidgets('chineza, fără spații, trece pe rândul următor în loc să se micșoreze', (tester) async {
    final box = await pumpText(tester, '手机只询问一次，下次会自动连接。', 200);
    expect(box.scale, 1);
    expect(box.size.height, greaterThan(80));
    expect(box.getMinIntrinsicWidth(double.infinity), 4 * 40);
  });

  testWidgets('cuvântul prea lung micșorează textul exact cât trebuie, fără să se rupă', (tester) async {
    for (final intrinsic in [false, true]) {
      final box = await pumpText(tester, 'Înregistrarea e bună', 150, intrinsic: intrinsic);
      expect(box.scale, inExclusiveRange(0.4, 0.95));
      expect(box.size.width, lessThanOrEqualTo(150));
      final paragraph = box.child!;
      expect(paragraph.size.width, greaterThanOrEqualTo(paragraph.getMinIntrinsicWidth(double.infinity)));
      // Două rânduri („Înregistrarea” și „e bună”), nu trei.
      expect(box.size.height, closeTo(paragraph.size.height * box.scale, 0.01));
      expect(paragraph.size.height, lessThan(3 * 40));
      expect(tester.takeException(), isNull);
    }
  });
}
