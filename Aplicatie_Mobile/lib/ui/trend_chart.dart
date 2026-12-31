import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../l10n/messages.dart';
import 'chart_touch.dart';

/// Linia cu arie a indicelui (0–100, cea mai nouă valoare la dreapta), cu linia punctată a pragului.
/// Bucățile de peste prag se colorează în roșu, ca să se vadă dintr-o privire.
class TrendChart extends StatelessWidget {
  const TrendChart({
    super.key,
    required this.values,
    this.threshold,
    this.height = 72,
    this.semanticsLabel,
    this.lastDot = true,
    this.color,
    this.pointDetail,
  });

  final List<double> values;
  final int? threshold;
  final double height;

  /// Implicit: tremorul din ultimele 30 de secunde.
  final String? semanticsLabel;
  final bool lastDot;

  /// Implicit: culoarea tremorului.
  final Color? color;

  /// Ora sau ziua unui punct. Cu ea, graficul se poate atinge ca să afli valoarea exactă.
  final String Function(int i)? pointDetail;

  @override
  Widget build(BuildContext context) {
    final label = semanticsLabel ?? translationsOf(context)('Intensitatea tremorului în ultimele 30 de secunde');
    final painter = _TrendPainter(
      values: values,
      threshold: threshold,
      line: color ?? AppColors.healthRed,
      danger: AppColors.bad,
      base: AppColors.border,
      lastDot: lastDot,
    );
    if (pointDetail case final detail?) {
      return ChartTouch(
        semanticsLabel: label,
        height: height,
        color: painter.line,
        painter: painter,
        points: (size) => [for (var i = 0; i < values.length; i++) ChartPoint(painter.point(i, size), '${values[i].round()}', detail(i))],
      );
    }
    return Semantics(
      label: label,
      excludeSemantics: true,
      child: SizedBox(
        height: height,
        width: double.infinity,
        child: CustomPaint(painter: painter),
      ),
    );
  }
}

class _TrendPainter extends CustomPainter {
  _TrendPainter({
    required this.values,
    required this.threshold,
    required this.line,
    required this.danger,
    required this.base,
    required this.lastDot,
  });

  final List<double> values;
  final int? threshold;
  final Color line, danger, base;
  final bool lastDot;

  static const _top = 6.0;

  double _y(double v, Size size) => size.height - 4 - (v.clamp(0, 100) / 100) * (size.height - 4 - _top);

  Offset point(int i, Size size) => Offset(values.length < 2 ? 0 : i * size.width / (values.length - 1), _y(values[i], size));

  @override
  void paint(Canvas canvas, Size size) {
    final bottom = size.height - 4;

    canvas.drawLine(
      Offset(0, bottom),
      Offset(size.width, bottom),
      Paint()
        ..color = base
        ..strokeWidth = 0.8,
    );

    double? ty;
    if (threshold != null) {
      ty = _y(threshold!.toDouble(), size);
      final dash = Paint()
        ..color = danger.withValues(alpha: 0.75)
        ..strokeWidth = 1.2
        ..strokeCap = StrokeCap.round;
      for (var x = 1.0; x < size.width; x += 8) {
        canvas.drawLine(Offset(x, ty), Offset((x + 3).clamp(0, size.width), ty), dash);
      }
    }
    if (values.length < 2) return;

    final path = Path()..addPolygon([for (var i = 0; i < values.length; i++) point(i, size)], false);
    final area = Path.from(path)
      ..lineTo(size.width, bottom)
      ..lineTo(0, bottom)
      ..close();
    canvas.drawPath(
      area,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [line.withValues(alpha: 0.22), line.withValues(alpha: 0.02)],
        ).createShader(Rect.fromLTRB(0, _top, size.width, bottom)),
    );
    final stroke = Paint()
      ..color = line
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    canvas.drawPath(path, stroke);
    if (ty != null) {
      canvas.save();
      canvas.clipRect(Rect.fromLTRB(0, 0, size.width, ty));
      canvas.drawPath(path, stroke..color = danger);
      canvas.restore();
    }
    if (lastDot) {
      final last = point(values.length - 1, size) - const Offset(4, 0);
      final over = ty != null && last.dy < ty;
      canvas.drawCircle(last, 7, Paint()..color = AppColors.surface);
      canvas.drawCircle(last, 5, Paint()..color = over ? danger : line);
    }
  }

  @override
  bool shouldRepaint(_TrendPainter old) =>
      !listEquals(old.values, values) ||
      old.threshold != threshold ||
      old.line != line ||
      old.danger != danger ||
      old.base != base ||
      old.lastDot != lastDot;
}
