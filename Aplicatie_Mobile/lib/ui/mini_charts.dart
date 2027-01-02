import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';

import '../core/theme.dart';
import 'chart_touch.dart';

/// Bare mici, fără cifre: ultimele valori, cu cea mai nouă colorată. Cifra ei e scrisă alături, în text.
class MiniBars extends StatelessWidget {
  const MiniBars({super.key, required this.values, required this.color, this.height = 50});

  /// De la cea mai veche la cea mai nouă; null = nemăsurat.
  final List<double?> values;
  final Color color;
  final double height;

  static const _bar = 9.0, _gap = 5.0;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: CustomPaint(
      size: Size(math.max(values.length * (_bar + _gap) - _gap, 0), height),
      painter: _MiniBarsPainter(values, color, AppColors.borderStrong),
    ),
  );
}

class _MiniBarsPainter extends CustomPainter {
  _MiniBarsPainter(this.values, this.color, this.rest);

  final List<double?> values;
  final Color color, rest;

  @override
  void paint(Canvas canvas, Size size) {
    final top = values.nonNulls.fold(0.0, math.max);
    final last = values.lastIndexWhere((v) => v != null);
    for (final (i, v) in values.indexed) {
      final h = v == null || top <= 0 ? 3.0 : math.max(size.height * v / top, 5.0);
      final x = i * (MiniBars._bar + MiniBars._gap);
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(x, size.height - h, MiniBars._bar, h), Radius.circular(math.min(3, h / 2))),
        Paint()..color = i == last ? color : rest,
      );
    }
  }

  @override
  bool shouldRepaint(_MiniBarsPainter old) => !listEquals(old.values, values) || old.color != color || old.rest != rest;
}

/// Grafic subțire din capsule: fiecare arată între ce valori a stat ceva într-un interval, iar cea mai nouă are un cerc.
/// Scara se strânge în jurul valorilor, ca schimbările mici să se vadă; cifrele exacte apar la atingere.
class CapsuleChart extends StatelessWidget {
  const CapsuleChart({
    super.key,
    required this.bars,
    required this.slots,
    required this.color,
    required this.semanticsLabel,
    required this.read,
    required this.from,
    required this.to,
    this.threshold,
    this.fromZero = false,
    this.height = 74,
  });

  /// De la cea mai veche la cea mai nouă: (cea mai mică valoare, cea mai mare).
  final List<(double, double)> bars;

  /// Câte capsule încap; când sunt mai puține, locul gol e în stânga.
  final int slots;
  final Color color;
  final String semanticsLabel;

  /// Ce scrie în eticheta capsulei [i]: valoarea și momentul.
  final (String, String) Function(int i) read;

  /// Ce scrie la capete, sub grafic.
  final String from, to;
  final int? threshold;

  /// Capsulele pornesc de jos: se compară mărimi, nu intervale.
  final bool fromZero;
  final double height;

  @override
  Widget build(BuildContext context) {
    final painter = _CapsulePainter(
      bars: bars,
      slots: slots,
      threshold: threshold,
      fromZero: fromZero,
      color: color,
      danger: AppColors.bad,
      scale: AppColors.mutedDot.withValues(alpha: 0.5),
      page: AppColors.background,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ChartTouch(
          semanticsLabel: semanticsLabel,
          height: height,
          color: color,
          painter: painter,
          points: (size) => [
            for (var i = 0; i < bars.length; i++)
              if (read(i) case (final value, final detail)) ChartPoint(painter.top(i, size), value, detail),
          ],
        ),
        const SizedBox(height: 3),
        ExcludeSemantics(
          // Graficul merge de la stânga la dreapta în toate limbile, deci și capetele lui.
          child: Row(
            textDirection: TextDirection.ltr,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (final end in [from, to])
                Flexible(
                  child: Text(
                    end,
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: AppColors.textMuted),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _CapsulePainter extends CustomPainter {
  _CapsulePainter({
    required this.bars,
    required this.slots,
    required this.threshold,
    required this.fromZero,
    required this.color,
    required this.danger,
    required this.scale,
    required this.page,
  }) {
    final low = bars.isEmpty || fromZero ? 0.0 : bars.map((b) => b.$1).reduce(math.min);
    final high = bars.isEmpty ? 1.0 : bars.map((b) => b.$2).reduce(math.max);
    // Cel puțin 18 puncte pe înălțime: altfel un tremor liniștit ar părea agitat.
    final spare = fromZero ? 0.0 : math.max(0, 18 - (high - low)) / 2;
    _low = math.max(0, low - spare);
    _high = fromZero ? math.max(high, 0.1) : math.max(high + spare, _low + 18);
  }

  final List<(double, double)> bars;
  final int slots;
  final int? threshold;
  final bool fromZero;
  final Color color, danger, scale, page;
  late final double _low, _high;

  static const _base = 9.0;

  double _y(double v, Size size) => size.height - _base - 6 - (v - _low) / (_high - _low) * (size.height - _base - 14);

  double _x(int i, Size size) => size.width / slots * (slots - bars.length + i + 0.5);

  Offset top(int i, Size size) => Offset(_x(i, size), _y(bars[i].$2, size));

  @override
  void paint(Canvas canvas, Size size) {
    // Jos, intervalele: câte un punct pentru fiecare, cu o linie la capete.
    final tick = Paint()..color = scale;
    for (var i = 0; i < slots; i++) {
      canvas.drawCircle(Offset(size.width / slots * (i + 0.5), size.height - 3), 1.1, tick);
    }
    for (final x in [0.0, size.width - 1.5]) {
      canvas.drawRect(Rect.fromLTWH(x, size.height - 7, 1.5, 7), tick);
    }
    final limit = threshold?.toDouble();
    if (limit != null && limit > _low && limit < _high) {
      final dash = Paint()
        ..color = danger.withValues(alpha: 0.7)
        ..strokeWidth = 1.2
        ..strokeCap = StrokeCap.round;
      for (var x = 1.0; x < size.width; x += 8) {
        canvas.drawLine(Offset(x, _y(limit, size)), Offset(math.min(x + 3, size.width), _y(limit, size)), dash);
      }
    }
    final width = (size.width / slots * 0.58).clamp(3.0, 11.0);
    for (final (i, (low, high)) in bars.indexed) {
      final over = limit != null && high > limit;
      final now = i == bars.length - 1;
      final paint = Paint()..color = (over ? danger : color).withValues(alpha: now ? 1 : 0.42);
      final at = top(i, size);
      canvas.drawRRect(
        RRect.fromLTRBR(at.dx - width / 2, at.dy - width / 2, at.dx + width / 2, _y(low, size) + width / 2, Radius.circular(width / 2)),
        paint,
      );
      if (now) {
        canvas.drawCircle(at, math.max(5.5, width / 2 + 1), paint);
        canvas.drawCircle(at, 2.4, Paint()..color = page);
      }
    }
  }

  @override
  bool shouldRepaint(_CapsulePainter old) =>
      !listEquals(old.bars, bars) || old.slots != slots || old.threshold != threshold || old.color != color || old.page != page;
}
