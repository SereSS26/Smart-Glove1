import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// O piesă care ocupă tot locul ([child]) și una mai mică lângă ea ([side]). Când rândul ar strivi textul
/// (ecran îngust, text mare sau cuvinte lungi), cea mică trece dedesubt, iar cu [sideFirst], deasupra.
class AdaptiveRow extends MultiChildRenderObjectWidget {
  AdaptiveRow({super.key, required Widget child, required Widget side, this.minChildWidth = 0, this.spacing = 12, this.sideFirst = false})
    : super(children: [child, side]);

  /// Cea mai mică lățime la care [child] arată bine, la text normal; crește odată cu textul.
  /// Oricum nu scade sub cel mai lung cuvânt al lui.
  final double minChildWidth;
  final double spacing;
  final bool sideFirst;

  /// Câte coloane de cel puțin [columnWidth] (la text normal) încap în [width].
  static int columns(BuildContext context, double width, double columnWidth) => (width / (columnWidth * _scaleOf(context))).floor();

  static double _scaleOf(BuildContext context) => MediaQuery.textScalerOf(context).scale(16) / 16;

  @override
  RenderAdaptiveRow createRenderObject(BuildContext context) => RenderAdaptiveRow(
    minChildWidth: minChildWidth * _scaleOf(context),
    spacing: spacing,
    sideFirst: sideFirst,
    textDirection: Directionality.of(context),
  );

  @override
  void updateRenderObject(BuildContext context, RenderAdaptiveRow renderObject) => renderObject
    ..minChildWidth = minChildWidth * _scaleOf(context)
    ..spacing = spacing
    ..sideFirst = sideFirst
    ..textDirection = Directionality.of(context);
}

class _RowParentData extends ContainerBoxParentData<RenderBox> {}

class RenderAdaptiveRow extends RenderBox
    with ContainerRenderObjectMixin<RenderBox, _RowParentData>, RenderBoxContainerDefaultsMixin<RenderBox, _RowParentData> {
  RenderAdaptiveRow({required this._minChildWidth, required this._spacing, required this._sideFirst, required this._textDirection});

  double _minChildWidth;
  set minChildWidth(double value) {
    if (value == _minChildWidth) return;
    _minChildWidth = value;
    markNeedsLayout();
  }

  double _spacing;
  set spacing(double value) {
    if (value == _spacing) return;
    _spacing = value;
    markNeedsLayout();
  }

  bool _sideFirst;
  set sideFirst(bool value) {
    if (value == _sideFirst) return;
    _sideFirst = value;
    markNeedsLayout();
  }

  TextDirection _textDirection;
  set textDirection(TextDirection value) {
    if (value == _textDirection) return;
    _textDirection = value;
    markNeedsLayout();
  }

  RenderBox get _child => firstChild!;
  RenderBox get _side => lastChild!;

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _RowParentData) child.parentData = _RowParentData();
  }

  double get _childMin {
    final word = _child.getMinIntrinsicWidth(double.infinity);
    return word > _minChildWidth ? word : _minChildWidth;
  }

  /// Lățimea rămasă pentru [_child] pe același rând, sau null când piesele trec una sub alta.
  double? _beside(double width) {
    final left = width - _spacing - _side.getMaxIntrinsicWidth(double.infinity);
    return left >= _childMin ? left : null;
  }

  @override
  double computeMinIntrinsicWidth(double height) {
    final side = _side.getMinIntrinsicWidth(double.infinity), child = _child.getMinIntrinsicWidth(double.infinity);
    return side > child ? side : child;
  }

  @override
  double computeMaxIntrinsicWidth(double height) =>
      _child.getMaxIntrinsicWidth(double.infinity) + _spacing + _side.getMaxIntrinsicWidth(double.infinity);

  double _height(double width, double Function(RenderBox box, double width) of) {
    final beside = _beside(width);
    if (beside == null) return of(_child, width) + _spacing + of(_side, width);
    final child = of(_child, beside), side = of(_side, width - _spacing - beside);
    return child > side ? child : side;
  }

  @override
  double computeMinIntrinsicHeight(double width) => _height(width, (box, w) => box.getMinIntrinsicHeight(w));

  @override
  double computeMaxIntrinsicHeight(double width) => _height(width, (box, w) => box.getMaxIntrinsicHeight(w));

  @override
  Size computeDryLayout(BoxConstraints constraints) => _arrange(constraints, (box, c) => box.getDryLayout(c), (_, _) {});

  @override
  void performLayout() {
    size = _arrange(
      constraints,
      (box, c) => (box..layout(c, parentUsesSize: true)).size,
      (box, offset) => (box.parentData! as _RowParentData).offset = offset,
    );
  }

  Size _arrange(BoxConstraints constraints, Size Function(RenderBox, BoxConstraints) layout, void Function(RenderBox, Offset) place) {
    final width = constraints.hasBoundedWidth ? constraints.maxWidth : computeMaxIntrinsicWidth(double.infinity);
    final ltr = _textDirection == TextDirection.ltr;
    if (_beside(width) != null) {
      final side = layout(_side, BoxConstraints(maxWidth: width - _spacing - _childMin));
      final child = layout(_child, BoxConstraints.tightFor(width: width - _spacing - side.width));
      final height = child.height > side.height ? child.height : side.height;
      final sideOnLeft = _sideFirst == ltr;
      place(_side, Offset(sideOnLeft ? 0 : width - side.width, (height - side.height) / 2));
      place(_child, Offset(sideOnLeft ? side.width + _spacing : 0, (height - child.height) / 2));
      return constraints.constrain(Size(width, height));
    }
    final side = layout(_side, BoxConstraints(maxWidth: width));
    final child = layout(_child, BoxConstraints.tightFor(width: width));
    final sideX = ltr ? 0.0 : width - side.width;
    place(_side, Offset(sideX, _sideFirst ? 0 : child.height + _spacing));
    place(_child, Offset(0, _sideFirst ? side.height + _spacing : 0));
    return constraints.constrain(Size(width, child.height + _spacing + side.height));
  }

  @override
  void paint(PaintingContext context, Offset offset) => defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) => defaultHitTestChildren(result, position: position);
}
