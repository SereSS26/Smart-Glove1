import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Nu lasă un cuvânt lung să se rupă la mijloc: dacă nu încape pe rând, textul se micșorează exact cât e nevoie.
/// Când încape, nu schimbă nimic, deci textul rămâne la mărimea aleasă de utilizator.
class FitWords extends SingleChildRenderObjectWidget {
  const FitWords({super.key, required Widget super.child});

  FitWords.text(String text, {super.key, TextStyle? style, TextAlign? textAlign})
    : super(
        child: Text(together(text), style: style, textAlign: textAlign),
      );

  @override
  RenderFitWords createRenderObject(BuildContext context) => RenderFitWords();
}

/// Numărul și semnul „%” rămân pe același rând.
String together(String text) => text.replaceAll(' %', '\u00A0%');

/// Cât ocupă cel mai lat dintre [texts], la mărimea de text din telefon: rândul întreg și cuvântul cel mai lung.
({double line, double word}) widestOf(BuildContext context, Iterable<String> texts, TextStyle style, {double maxScale = double.infinity}) {
  final painter = TextPainter(
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: maxScale),
  );
  var line = 0.0, word = 0.0;
  for (final text in texts) {
    painter
      ..text = TextSpan(text: text, style: DefaultTextStyle.of(context).style.merge(style))
      ..layout();
    line = math.max(line, painter.width);
    word = math.max(word, painter.minIntrinsicWidth);
  }
  painter.dispose();
  return (line: line, word: word);
}

class RenderFitWords extends RenderProxyBox {
  /// Cât s-a micșorat textul (1 = deloc).
  double get scale => _scale;
  double _scale = 1;

  static final _noSpaces = RegExp('[\u3040-\u30FF\u3400-\u9FFF]');

  /// Cel mai lung cuvânt. Chineza și japoneza nu au spații și se rup între semne (iar Flutter le raportează
  /// ca pe un singur cuvânt): acolo ajung patru semne pe rând.
  double get _word {
    final child = this.child!;
    if (child is RenderParagraph && _noSpaces.hasMatch(child.text.toPlainText())) {
      final four = 4 * child.textScaler.scale(child.text.style?.fontSize ?? 14);
      final all = child.getMaxIntrinsicWidth(double.infinity);
      return four < all ? four : all;
    }
    return child.getMinIntrinsicWidth(double.infinity);
  }

  /// Lățimea în care se așază textul și cât trebuie micșorat apoi, ca să încapă în [width].
  (double, double) _fit(double width) {
    final word = _word.ceilToDouble();
    return width > 0 && word > width ? (word, width / word) : (width, 1);
  }

  BoxConstraints _inner(BoxConstraints c, double width, double scale) => scale == 1
      ? c
      : BoxConstraints(
          minWidth: (c.minWidth / scale).clamp(0, width),
          maxWidth: width,
          minHeight: c.minHeight / scale,
          maxHeight: c.maxHeight / scale,
        );

  double _height(double width, double Function(double width) of) {
    final (inner, scale) = _fit(width);
    return of(inner) * scale;
  }

  @override
  double computeMinIntrinsicWidth(double height) => _word;

  @override
  double computeMinIntrinsicHeight(double width) => _height(width, child!.getMinIntrinsicHeight);

  @override
  double computeMaxIntrinsicHeight(double width) => _height(width, child!.getMaxIntrinsicHeight);

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final (width, scale) = _fit(constraints.maxWidth);
    return constraints.constrain(child!.getDryLayout(_inner(constraints, width, scale)) * scale);
  }

  @override
  double? computeDryBaseline(BoxConstraints constraints, TextBaseline baseline) {
    final (width, scale) = _fit(constraints.maxWidth);
    final distance = child!.getDryBaseline(_inner(constraints, width, scale), baseline);
    return distance == null ? null : distance * scale;
  }

  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) {
    final distance = child!.getDistanceToActualBaseline(baseline);
    return distance == null ? null : distance * _scale;
  }

  @override
  void performLayout() {
    final (width, scale) = _fit(constraints.maxWidth);
    _scale = scale;
    child!.layout(_inner(constraints, width, scale), parentUsesSize: true);
    size = constraints.constrain(child!.size * scale);
  }

  Matrix4 get _transform => Matrix4.diagonal3Values(_scale, _scale, 1);

  @override
  void paint(PaintingContext context, Offset offset) {
    if (_scale == 1) {
      layer = null;
      super.paint(context, offset);
    } else {
      layer = context.pushTransform(needsCompositing, offset, _transform, super.paint, oldLayer: layer as TransformLayer?);
    }
  }

  @override
  void applyPaintTransform(RenderObject child, Matrix4 transform) => transform.multiply(_transform);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) => result.addWithPaintTransform(
    transform: _transform,
    position: position,
    hitTest: (result, position) => super.hitTestChildren(result, position: position),
  );
}
