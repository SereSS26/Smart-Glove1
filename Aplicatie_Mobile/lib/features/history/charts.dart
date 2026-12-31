import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../l10n/messages.dart';
import '../../core/theme.dart';
import '../../ui/chart_touch.dart';

/// O bară din graficul Istoric; [value] null = nicio sesiune în acea zi/oră.
class BarDatum {
  const BarDatum(this.label, this.value, {this.highlight = false, this.dose = false, this.detail});
  final String label;
  final double? value;
  final bool highlight;

  /// O doză luată în acel interval: o mică pastilă sub bară.
  final bool dose;

  /// Ziua sau ora întreagă, pentru eticheta care apare la atingere; implicit [label].
  final String? detail;
}

/// Grafic cu bare (0–100), în culoarea treptei de tremor, și linia punctată a pragului de alertă.
/// Atins, arată valoarea exactă a unei zile sau a unei ore.
class IndexBarChart extends StatelessWidget {
  const IndexBarChart({super.key, required this.bars, this.threshold, required this.semanticsLabel, this.height = 184});

  final List<BarDatum> bars;
  final int? threshold;
  final String semanticsLabel;
  final double height;

  @override
  Widget build(BuildContext context) {
    final painter = _BarPainter(bars, threshold);
    return ChartTouch(
      semanticsLabel: semanticsLabel,
      height: height,
      color: AppColors.text,
      painter: painter,
      points: (size) => [
        for (final (i, b) in bars.indexed)
          ChartPoint(painter.top(i, size), b.value == null ? null : '${b.value!.round()}', b.detail ?? b.label),
      ],
    );
  }
}

class _BarPainter extends CustomPainter {
  _BarPainter(this.bars, this.threshold);

  final List<BarDatum> bars;
  final int? threshold;

  static const _left = 30.0;
  static const _top = 20.0;
  static const _bottomPad = 34.0;

  double _y(double v, Size size) => size.height - _bottomPad - (v.clamp(0, 100) / 100) * (size.height - _bottomPad - _top);

  /// Vârful barei [i].
  Offset top(int i, Size size) {
    final slot = (size.width - _left) / bars.length;
    return Offset(_left + slot * i + slot / 2, _y(bars[i].value ?? 0, size));
  }

  /// Scrie [s] și întoarce cât loc ocupă.
  double _text(Canvas c, String s, Offset at, {double size = 14, Color? color, bool bold = false, TextAlign align = TextAlign.center}) {
    final tp = TextPainter(
      text: TextSpan(
        text: s,
        style: TextStyle(
          fontFamily: UiMessages.fontFamily,
          fontSize: size,
          color: color ?? AppColors.textMuted,
          fontWeight: bold ? FontWeight.w800 : FontWeight.w400,
        ),
      ),
      textDirection: TextDirection.ltr,
      textAlign: align,
    )..layout();
    final dx = switch (align) {
      TextAlign.center => at.dx - tp.width / 2,
      TextAlign.right || TextAlign.end => at.dx - tp.width,
      _ => at.dx,
    };
    tp.paint(c, Offset(dx, at.dy - tp.height / 2));
    return tp.width;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final bottom = size.height - _bottomPad;
    double y(double v) => _y(v, size);

    final grid = Paint()
      ..color = AppColors.border
      ..strokeWidth = 0.7;
    // Pe un grafic scund, liniile 20 și 40 s-ar înghesui; rămân 40 și 80.
    for (final v in [if (bottom - _top >= 100) 20, 40, 80]) {
      canvas.drawLine(Offset(_left, y(v.toDouble())), Offset(size.width, y(v.toDouble())), grid);
      _text(canvas, '$v', Offset(_left - 8, y(v.toDouble())), align: TextAlign.right);
    }
    canvas.drawLine(Offset(_left, bottom), Offset(size.width, bottom), grid..color = AppColors.borderStrong);

    // Linia punctată a pragului. Numele ei stă sus, în dreapta: lângă linie, cifrele de pe bare l-ar acoperi.
    if (threshold case final threshold?) {
      final dash = Paint()
        ..color = AppColors.recording
        ..strokeWidth = 1.4
        ..strokeCap = StrokeCap.round;
      void dashes(double from, double to, double y) {
        for (var x = from; x < to; x += 8) {
          canvas.drawLine(Offset(x, y), Offset((x + 3).clamp(0, to), y), dash);
        }
      }

      const top = 8.0;
      dashes(_left, size.width, y(threshold.toDouble()));
      final name = _text(
        canvas,
        tr('prag {0}', [threshold]),
        Offset(size.width, top),
        size: 13,
        color: AppColors.badFg,
        bold: true,
        align: TextAlign.right,
      );
      dashes(size.width - name - 21, size.width - name - 6, top);
    }

    if (bars.isEmpty) return;
    final barW = ((size.width - _left) / bars.length * 0.5).clamp(6.0, 22.0);
    for (var i = 0; i < bars.length; i++) {
      final b = bars[i];
      final cx = top(i, size).dx;
      if (b.value == null) {
        canvas.drawLine(
          Offset(cx - barW / 3, bottom - 4),
          Offset(cx + barW / 3, bottom - 4),
          Paint()
            ..color = AppColors.borderStrong
            ..strokeWidth = 3
            ..strokeCap = StrokeCap.round,
        );
      } else {
        // Capete rotunjite; o valoare foarte mică rămâne totuși un punct, nu dispare.
        final rect = RRect.fromRectAndRadius(
          Rect.fromLTRB(cx - barW / 2, math.min(y(b.value!), bottom - barW), cx + barW / 2, bottom),
          Radius.circular(barW / 2),
        );
        final over = threshold != null && b.value! > threshold!;
        final color = Severity.fromIndex(b.value!.round()).dot;
        canvas.drawRRect(rect, Paint()..color = b.highlight ? color : color.withValues(alpha: 0.55));
        if (bars.length <= 12) {
          final at = Offset(cx, y(b.value!) - 11);
          // Fără fond, linia punctată a pragului ar trece prin cifre. Dacă abia o atinge, fondul o acoperă toată,
          // altfel ar rămâne pe jumătate tăiată.
          var back = Rect.fromCenter(center: at, width: 24, height: 16);
          if (threshold case final threshold?) {
            final line = y(threshold.toDouble());
            if ((line - back.top).abs() < 4) back = Rect.fromLTRB(back.left, line - 2, back.right, back.bottom);
          }
          canvas.drawRRect(RRect.fromRectAndRadius(back, const Radius.circular(4)), Paint()..color = AppColors.surface);
          _text(canvas, b.value!.round().toString(), at, size: 14, color: over ? AppColors.badFg : AppColors.text, bold: true);
        }
      }
      if (b.dose) {
        final pill = RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(cx, bottom + 4), width: 12, height: 6),
          const Radius.circular(3),
        );
        canvas.drawRRect(pill, Paint()..color = AppColors.accentDark);
      }
      _text(
        canvas,
        b.label,
        Offset(cx, bottom + 18),
        size: 15,
        color: b.highlight ? AppColors.text : AppColors.textMuted,
        bold: b.highlight,
      );
    }
  }

  @override
  bool shouldRepaint(_BarPainter old) => old.bars != bars || old.threshold != threshold;
}

/// Graficul unei sesiuni: indicele în timp, pragul și punctele de alertă.
class SessionChart extends StatelessWidget {
  const SessionChart({super.key, required this.values, required this.alertPositions, required this.threshold});

  /// Indicele pe secunde.
  final List<double> values;

  /// Poziția alertelor, ca fracție 0–1 din durată.
  final List<double> alertPositions;
  final int threshold;

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    final painter = _SessionPainter(values, alertPositions, threshold);
    // Cel mult câte o valoare la doi pixeli are rost să fie aleasă cu degetul.
    final step = (values.length / 150).ceil().clamp(1, 1 << 30);
    return ChartTouch(
      semanticsLabel: tr('Indicele de tremor pe durata sesiunii, cu {0} alerte', [alertPositions.length]),
      height: 130,
      color: AppColors.healthRed,
      painter: painter,
      points: (size) => [
        for (var i = 0; i < values.length; i += step)
          ChartPoint(painter.point(i, size), '${values[i].round()}', '${i ~/ 60}:${'${i % 60}'.padLeft(2, '0')}'),
      ],
    );
  }
}

class _SessionPainter extends CustomPainter {
  _SessionPainter(this.values, this.alerts, this.threshold);

  final List<double> values;
  final List<double> alerts;
  final int threshold;

  static const _top = 8.0;

  double _y(double v, Size size) => size.height - 8 - (v.clamp(0, 100) / 100) * (size.height - 8 - _top);

  Offset point(int i, Size size) => Offset(values.length < 2 ? 0 : size.width * i / (values.length - 1), _y(values[i], size));

  @override
  void paint(Canvas canvas, Size size) {
    final bottom = size.height - 8;
    canvas.drawLine(
      Offset(0, bottom),
      Offset(size.width, bottom),
      Paint()
        ..color = AppColors.borderStrong
        ..strokeWidth = 0.8,
    );
    if (values.length >= 2) {
      // Cel mult ~200 de puncte, ca graficul să rămână lizibil și pentru sesiuni lungi.
      final step = (values.length / 200).ceil();
      final pts = <Offset>[for (var i = 0; i < values.length; i += step) point(i, size)];
      final line = Path()..addPolygon(pts, false);
      final area = Path.from(line)
        ..lineTo(pts.last.dx, bottom)
        ..lineTo(0, bottom)
        ..close();
      canvas.drawPath(
        area,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [AppColors.healthRed.withValues(alpha: 0.22), AppColors.healthRed.withValues(alpha: 0.02)],
          ).createShader(Rect.fromLTRB(0, _top, size.width, bottom)),
      );
      canvas.drawPath(
        line,
        Paint()
          ..color = AppColors.healthRed
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.6
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    }
    final ty = _y(threshold.toDouble(), size);
    final dash = Paint()
      ..color = AppColors.recording
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round;
    for (var x = 1.0; x < size.width; x += 8) {
      canvas.drawLine(Offset(x, ty), Offset((x + 3).clamp(0, size.width), ty), dash);
    }
    for (final a in alerts) {
      final x = a.clamp(0.0, 1.0) * size.width;
      final i = (a.clamp(0.0, 1.0) * (values.length - 1)).round().clamp(0, values.isEmpty ? 0 : values.length - 1);
      final cy = values.isEmpty ? ty : _y(values[i], size);
      canvas.drawCircle(Offset(x, cy), 7, Paint()..color = AppColors.surface);
      canvas.drawCircle(Offset(x, cy), 5.5, Paint()..color = AppColors.recording);
    }
  }

  @override
  bool shouldRepaint(_SessionPainter old) => old.values != values || old.alerts != alerts || old.threshold != threshold;
}
