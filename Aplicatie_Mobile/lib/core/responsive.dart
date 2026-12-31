import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// Lățimile la care se schimbă așezarea: telefon, telefon lat sau pliabil, tabletă.
abstract final class AppBreakpoints {
  /// Sub ea e un telefon ținut drept.
  static const compact = 600.0;

  /// De aici încap două coloane, iar meniul trece în lateral.
  static const expanded = 840.0;

  /// De aici meniul lateral are loc și de nume lângă iconițe.
  static const wide = 1080.0;

  /// Sub înălțimea asta e un telefon ținut culcat: o bară de jos ar lua prea mult din ecran.
  static const _short = 500.0;

  static bool hasSideMenu(Size size) => size.width >= expanded || (size.width >= compact && size.height < _short);

  static bool hasWideMenu(Size size) => size.width >= wide && size.height >= _short;

  /// Marginea din stânga și din dreapta unei pagini.
  static double margin(double width) => width >= expanded ? 28 : (width >= compact ? 22 : 16);

  /// Marginile care pun la mijloc un conținut de cel mult [maxWidth].
  static EdgeInsets page(double width, {double maxWidth = 720, double top = 16, double bottom = 24}) {
    final side = math.max(margin(width), (width - maxWidth) / 2);
    return EdgeInsets.fromLTRB(side, top, side, bottom);
  }
}

/// Ține la mijloc, cel mult [maxWidth], ce nu e o listă (formulare, butoane, bara de jos).
class ResponsiveContainer extends StatelessWidget {
  const ResponsiveContainer({super.key, required this.child, this.maxWidth = 720, this.alignment = Alignment.topCenter, this.heightFactor});

  final Widget child;
  final double maxWidth;
  final AlignmentGeometry alignment;

  /// 1 = cât conținutul; implicit, toată înălțimea disponibilă.
  final double? heightFactor;

  @override
  Widget build(BuildContext context) => Align(
    alignment: alignment,
    heightFactor: heightFactor,
    child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: child,
    ),
  );
}

/// Două coloane pe ecran lat, una sub alta pe telefon. [first] e ce se citește întâi.
class TwoColumns extends StatelessWidget {
  const TwoColumns({
    super.key,
    required this.first,
    required this.second,
    this.from = 720,
    this.spacing = 14,
    this.runSpacing = 12,
    this.sameHeight = false,
    this.align = CrossAxisAlignment.start,
  });

  final Widget first;
  final Widget second;

  /// Lățimea de la care coloanele stau una lângă alta (la text normal; crește odată cu textul).
  final double from;
  final double spacing;
  final double runSpacing;

  /// Două cartonașe care se termină la aceeași linie.
  final bool sameHeight;

  /// Cum stau una față de alta coloanele de înălțimi diferite.
  final CrossAxisAlignment align;

  static bool fits(BuildContext context, double width, {double from = 720}) =>
      width >= from * math.max(1, MediaQuery.textScalerOf(context).scale(16) / 16);

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      if (!fits(context, constraints.maxWidth, from: from)) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            first,
            SizedBox(height: runSpacing),
            second,
          ],
        );
      }
      if (sameHeight) return _EqualColumns(spacing: spacing, textDirection: Directionality.of(context), children: [first, second]);
      return Row(
        crossAxisAlignment: align,
        children: [
          Expanded(child: first),
          SizedBox(width: spacing),
          Expanded(child: second),
        ],
      );
    },
  );
}

/// Coloane egale și ca înălțime. Spre deosebire de `IntrinsicHeight`, merge și cu un conținut care se așază singur după
/// lățime (`LayoutBuilder`): întâi se află cea mai înaltă, apoi celelalte se întind cât ea.
class _EqualColumns extends MultiChildRenderObjectWidget {
  const _EqualColumns({required super.children, required this.spacing, required this.textDirection});

  final double spacing;
  final TextDirection textDirection;

  @override
  _RenderEqualColumns createRenderObject(BuildContext context) => _RenderEqualColumns(spacing, textDirection);

  @override
  void updateRenderObject(BuildContext context, _RenderEqualColumns renderObject) => renderObject
    ..spacing = spacing
    ..textDirection = textDirection;
}

class _EqualColumnsData extends ContainerBoxParentData<RenderBox> {}

class _RenderEqualColumns extends RenderBox
    with ContainerRenderObjectMixin<RenderBox, _EqualColumnsData>, RenderBoxContainerDefaultsMixin<RenderBox, _EqualColumnsData> {
  _RenderEqualColumns(this._spacing, this._textDirection);

  double _spacing;
  set spacing(double value) {
    if (value == _spacing) return;
    _spacing = value;
    markNeedsLayout();
  }

  TextDirection _textDirection;
  set textDirection(TextDirection value) {
    if (value == _textDirection) return;
    _textDirection = value;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _EqualColumnsData) child.parentData = _EqualColumnsData();
  }

  @override
  void performLayout() {
    final children = getChildrenAsList();
    final width = (constraints.maxWidth - _spacing * (children.length - 1)) / children.length;
    var height = 0.0;
    for (final child in children) {
      child.layout(BoxConstraints.tightFor(width: width), parentUsesSize: true);
      height = math.max(height, child.size.height);
    }
    for (final (i, child) in children.indexed) {
      if (child.size.height < height) child.layout(BoxConstraints.tight(Size(width, height)), parentUsesSize: true);
      final column = _textDirection == TextDirection.ltr ? i : children.length - 1 - i;
      (child.parentData! as _EqualColumnsData).offset = Offset(column * (width + _spacing), 0);
    }
    size = constraints.constrain(Size(constraints.maxWidth, height));
  }

  @override
  void paint(PaintingContext context, Offset offset) => defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) => defaultHitTestChildren(result, position: position);
}

/// Marginea paginii în care stă o piesă; o pune `AppPage`.
class PageMargin extends InheritedWidget {
  const PageMargin({super.key, required this.value, required super.child});

  final double value;

  static double? maybeOf(BuildContext context) => context.dependOnInheritedWidgetOfExactType<PageMargin>()?.value;

  @override
  bool updateShouldNotify(PageMargin old) => old.value != value;
}

/// Iese din marginile paginii, până la marginea ecranului: pentru rândurile care se trag cu degetul.
class EdgeToEdge extends SingleChildRenderObjectWidget {
  const EdgeToEdge({super.key, required this.margin, required Widget super.child});

  final double margin;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderEdgeToEdge(margin);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) => (renderObject as _RenderEdgeToEdge).margin = margin;
}

class _RenderEdgeToEdge extends RenderShiftedBox {
  _RenderEdgeToEdge(this._margin) : super(null);

  double _margin;
  set margin(double value) {
    if (value == _margin) return;
    _margin = value;
    markNeedsLayout();
  }

  @override
  void performLayout() {
    child!.layout(BoxConstraints.tightFor(width: constraints.maxWidth + 2 * _margin), parentUsesSize: true);
    (child!.parentData! as BoxParentData).offset = Offset(-_margin, 0);
    size = constraints.constrain(Size(constraints.maxWidth, child!.size.height));
  }
}

/// Cartonașe pe două coloane pe ecran lat (pe rând, stânga și dreapta), unul sub altul pe telefon.
class CardColumns extends StatelessWidget {
  const CardColumns({super.key, required this.children, this.from = 780, this.spacing = 12});

  final List<Widget> children;
  final double from;
  final double spacing;

  @override
  Widget build(BuildContext context) {
    Widget column(Iterable<Widget> cards) =>
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: spacing, children: cards.toList());
    return LayoutBuilder(
      builder: (context, constraints) => TwoColumns.fits(context, constraints.maxWidth, from: from) && children.length > 1
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: spacing,
              children: [
                for (final side in [0, 1])
                  Expanded(
                    child: column([
                      for (final (i, card) in children.indexed)
                        if (i % 2 == side) card,
                    ]),
                  ),
              ],
            )
          : column(children),
    );
  }
}

/// O coloană cât ecranul, în care o singură piesă ([flexible]) ia tot locul rămas, dar cel puțin [min]. Când nici așa nu
/// încape tot (telefon mic, text mărit), coloana e mai înaltă decât ecranul, iar pagina se derulează.
class StretchColumn extends MultiChildRenderObjectWidget {
  const StretchColumn({super.key, required super.children, required this.height, required this.flexible, required this.min});

  final double height;
  final int flexible;
  final double min;

  @override
  RenderStretchColumn createRenderObject(BuildContext context) => RenderStretchColumn(height, flexible, min);

  @override
  void updateRenderObject(BuildContext context, RenderStretchColumn renderObject) => renderObject.update(height, flexible, min);
}

class _ColumnData extends ContainerBoxParentData<RenderBox> {}

class RenderStretchColumn extends RenderBox
    with ContainerRenderObjectMixin<RenderBox, _ColumnData>, RenderBoxContainerDefaultsMixin<RenderBox, _ColumnData> {
  RenderStretchColumn(this._height, this._flexible, this._min);

  double _height, _min;
  int _flexible;

  void update(double height, int flexible, double min) {
    if (height == _height && flexible == _flexible && min == _min) return;
    _height = height;
    _flexible = flexible;
    _min = min;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _ColumnData) child.parentData = _ColumnData();
  }

  @override
  void performLayout() {
    final children = getChildrenAsList();
    final width = constraints.maxWidth;
    var used = 0.0;
    for (final (i, child) in children.indexed) {
      if (i == _flexible) continue;
      child.layout(BoxConstraints.tightFor(width: width), parentUsesSize: true);
      used += child.size.height;
    }
    children[_flexible].layout(BoxConstraints.tight(Size(width, math.max(_min, _height - used))), parentUsesSize: true);
    var y = 0.0;
    for (final child in children) {
      (child.parentData! as _ColumnData).offset = Offset(0, y);
      y += child.size.height;
    }
    size = constraints.constrain(Size(width, y));
  }

  @override
  void paint(PaintingContext context, Offset offset) => defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) => defaultHitTestChildren(result, position: position);
}
