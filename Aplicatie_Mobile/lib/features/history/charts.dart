import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../l10n/messages.dart';
import '../../core/strings.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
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

/// Grafic cu bare, în culoarea treptei de tremor, cu scara în dreapta și linia punctată a pragului de alertă.
/// Atins, arată valoarea exactă a unei zile sau a unei ore.
class IndexBarChart extends StatelessWidget {
  const IndexBarChart({
    super.key,
    required this.bars,
    this.threshold,
    required this.semanticsLabel,
    this.height = 184,
    this.ground,
    this.onRead,
  });

  final List<BarDatum> bars;
  final int? threshold;
  final String semanticsLabel;
  final double height;

  /// Fondul pe care stă graficul; implicit, un cartonaș.
  final Color? ground;

  /// Apare sau dispare eticheta unei valori.
  final ValueChanged<bool>? onRead;

  @override
  Widget build(BuildContext context) {
    final painter = _BarPainter(bars, threshold, ground ?? CardTone.of(context));
    return ChartTouch(
      semanticsLabel: semanticsLabel,
      height: height,
      color: AppColors.text,
      painter: painter,
      bars: true,
      onRead: onRead,
      points: (size) => [
        for (final (i, b) in bars.indexed)
          ChartPoint(painter.top(i, size), b.value == null ? null : '${b.value!.round()}', b.detail ?? b.label),
      ],
    );
  }
}

class _BarPainter extends CustomPainter {
  _BarPainter(this.bars, this.threshold, this.ground);

  final List<BarDatum> bars;
  final int? threshold;
  final Color ground;

  static const _right = 30.0;
  static const _top = 24.0;
  static const _bottomPad = 30.0;

  /// Scara urcă până la 80; până la 100, doar când are ce arăta acolo.
  late final int _scale = [for (final b in bars) b.value ?? 0.0, (threshold ?? 0).toDouble()].any((v) => v > 74) ? 100 : 80;

  double _y(double v, Size size) => size.height - _bottomPad - (v.clamp(0, _scale) / _scale) * (size.height - _bottomPad - _top);

  /// Vârful barei [i].
  Offset top(int i, Size size) {
    final slot = (size.width - _right) / bars.length;
    return Offset(slot * i + slot / 2, _y(bars[i].value ?? 0, size));
  }

  /// Scrie [s] și întoarce cât loc ocupă.
  double _text(Canvas c, String s, Offset at, {double size = 13, Color? color, bool bold = false, TextAlign align = TextAlign.center}) {
    final tp = TextPainter(
      text: TextSpan(
        text: s,
        style: TextStyle(
          fontFamily: UiMessages.fontFamily,
          fontSize: size,
          color: color ?? AppColors.textMuted,
          fontWeight: bold ? FontWeight.w600 : FontWeight.w400,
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

  void _dashes(Canvas canvas, Offset from, Offset to, Paint paint, {double on = 3, double off = 5}) {
    final length = (to - from).distance, step = (to - from) / length;
    for (var at = 0.0; at < length; at += on + off) {
      canvas.drawLine(from + step * at, from + step * math.min(at + on, length), paint);
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final bottom = size.height - _bottomPad, end = size.width - _right;
    final grid = Paint()
      ..color = AppColors.borderStrong.withValues(alpha: 0.8)
      ..strokeWidth = 0.6;
    // Pe un grafic scund, liniile s-ar înghesui: rămâne una din două.
    final step = bottom - _top < 110 ? 40 : 20;
    for (var v = 0; v <= _scale; v += step) {
      canvas.drawLine(Offset(0, _y(v.toDouble(), size)), Offset(end, _y(v.toDouble(), size)), grid);
      _text(canvas, '$v', Offset(end + 7, _y(v.toDouble(), size)), align: TextAlign.left);
    }
    // Zilele sunt despărțite de linii punctate, abia văzute.
    if (bars.length <= 12) {
      for (var i = 0; i <= bars.length; i++) {
        final x = end / bars.length * i;
        _dashes(canvas, Offset(x, _top), Offset(x, bottom), grid, on: 1.5, off: 3);
      }
    }

    // Linia punctată a pragului. Numele ei stă sus, în dreapta: lângă linie, cifrele de pe bare l-ar acoperi.
    if (threshold case final threshold?) {
      final dash = Paint()
        ..color = AppColors.recording
        ..strokeWidth = 1.4
        ..strokeCap = StrokeCap.round;
      final at = _y(threshold.toDouble(), size);
      _dashes(canvas, Offset(0, at), Offset(end, at), dash);
      const name = 7.0;
      final width = _text(
        canvas,
        tr('prag {0}', [threshold]),
        Offset(size.width, name),
        color: AppColors.badFg,
        bold: true,
        align: TextAlign.right,
      );
      _dashes(canvas, Offset(size.width - width - 21, name), Offset(size.width - width - 6, name), dash);
    }

    if (bars.isEmpty) return;
    final barW = (end / bars.length * 0.52).clamp(6.0, 26.0);
    for (final (i, b) in bars.indexed) {
      final cx = top(i, size).dx;
      if (b.value case final value?) {
        // O valoare foarte mică rămâne totuși un punct, nu dispare.
        final rect = Rect.fromLTRB(cx - barW / 2, math.min(_y(value, size), bottom - 5), cx + barW / 2, bottom);
        final corner = Radius.circular(math.min(barW / 2, 6));
        final over = threshold != null && value > threshold!;
        canvas.drawRRect(
          RRect.fromRectAndCorners(rect, topLeft: corner, topRight: corner),
          Paint()..color = Severity.fromIndex(value.round()).dot,
        );
        if (bars.length <= 12) {
          final at = Offset(cx, rect.top - 11);
          // Fără fond, linia punctată a pragului ar trece prin cifre. Dacă abia o atinge, fondul o acoperă toată,
          // altfel ar rămâne pe jumătate tăiată.
          var back = Rect.fromCenter(center: at, width: 24, height: 16);
          if (threshold case final threshold?) {
            final line = _y(threshold.toDouble(), size);
            if ((line - back.top).abs() < 4) back = Rect.fromLTRB(back.left, line - 2, back.right, back.bottom);
          }
          canvas.drawRRect(RRect.fromRectAndRadius(back, const Radius.circular(4)), Paint()..color = ground);
          _text(canvas, '${value.round()}', at, size: 14, color: over ? AppColors.badFg : AppColors.text, bold: true);
        }
      }
      if (b.dose) {
        final pill = RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(cx, bottom + 5), width: 12, height: 6),
          const Radius.circular(3),
        );
        canvas.drawRRect(pill, Paint()..color = AppColors.healthCyan);
      }
      _text(
        canvas,
        b.label,
        Offset(cx, bottom + 18),
        size: 14,
        color: b.highlight ? AppColors.text : AppColors.textMuted,
        bold: b.highlight,
      );
    }
  }

  @override
  bool shouldRepaint(_BarPainter old) => old.bars != bars || old.threshold != threshold || old.ground != ground;
}

String alertCount(int alerts) => switch (alerts) {
  0 => tr('fără alerte'),
  1 => tr('1 alertă'),
  _ => tr('{0} alerte', [alerts]),
};

/// Graficul unei sesiuni: indicele în timp, pragul și punctele de alertă.
class SessionChart extends StatelessWidget {
  const SessionChart({super.key, required this.values, required this.times, required this.alertPositions, required this.threshold});

  final List<double> values;

  /// Cât a trecut de la început, la fiecare valoare: una pe secundă sau, la o sesiune de pe alt telefon, una pe minut.
  final List<Duration> times;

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
      semanticsLabel: '${tr(S.indexOverTime)}, ${alertCount(alertPositions.length)}',
      height: 130,
      color: AppColors.healthRed,
      painter: painter,
      points: (size) => [
        for (var i = 0; i < values.length; i += step)
          ChartPoint(
            painter.point(i, size),
            '${values[i].round()}',
            '${times[i].inMinutes}:${'${times[i].inSeconds % 60}'.padLeft(2, '0')}',
          ),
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
    if (values.isNotEmpty) {
      // Cel mult ~200 de puncte, ca graficul să rămână lizibil și pentru sesiuni lungi.
      final step = (values.length / 200).ceil();
      final pts = <Offset>[
        for (var i = 0; i < values.length; i += step) point(i, size),
        // O singură medie ține cât toată sesiunea.
        if (values.length == 1) Offset(size.width, _y(values.single, size)),
      ];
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
