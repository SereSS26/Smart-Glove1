import 'dart:math';

import 'package:flutter/material.dart';

import '../core/fit_words.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../l10n/messages.dart';
import '../services/feedback.dart';

/// O serie de pe grafic: o valoare pe zi, null = nemăsurat.
class ChartSeries {
  const ChartSeries({required this.label, required this.values, required this.color, this.unit = '', this.decimals = 0, this.bars = false});

  final String label;
  final List<double?> values;
  final Color color;
  final String unit;
  final int decimals;

  /// Coloane în loc de linie (de exemplu aderența, sub linia tremorului).
  final bool bars;

  String format(double? v) => v == null ? '—' : '${Fmt.fixed(v, decimals)}${unit.isEmpty ? '' : ' $unit'}';
}

/// Evoluția pe zile. Apăsarea sau glisarea pe grafic arată valorile zilei; altfel se văd ultimele.
class EvolutionChart extends StatefulWidget {
  const EvolutionChart({
    super.key,
    required this.title,
    required this.days,
    required this.series,
    this.max = 100,
    this.threshold,
    this.bands = false,
    this.height = 170,
  });

  final String title;
  final List<DateTime> days;
  final List<ChartSeries> series;
  final double max;
  final int? threshold;

  /// Fundalul arată treptele tremorului: ușor, moderat, puternic.
  final bool bands;
  final double height;

  @override
  State<EvolutionChart> createState() => _EvolutionChartState();
}

class _EvolutionChartState extends State<EvolutionChart> {
  int? _selected;

  int get _last {
    for (var i = widget.days.length - 1; i >= 0; i--) {
      if (widget.series.any((s) => s.values[i] != null)) return i;
    }
    return widget.days.length - 1;
  }

  void _select(double x, double width) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final at = ((rtl ? width - x : x) / width * widget.days.length).floor().clamp(0, widget.days.length - 1);
    if (at == _selected) return;
    Haptics.selection();
    setState(() => _selected = at);
  }

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    final shown = min(_selected ?? _last, widget.days.length - 1);
    final muted = TextStyle(fontSize: 14, color: AppColors.textMuted);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FitWords.text(widget.title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
        const SizedBox(height: 6),
        Semantics(
          liveRegion: _selected != null,
          child: Wrap(
            spacing: 16,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(Fmt.shortDate(widget.days[shown]), style: muted.copyWith(fontWeight: FontWeight.w600)),
              for (final s in widget.series)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 12,
                      height: s.bars ? 12 : 4,
                      decoration: ShapeDecoration(color: s.color, shape: smooth(2)),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: FitWords.text(
                        '${s.label}: ${s.format(s.values[shown])}',
                        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, fontFeatures: tabular),
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (context, c) => GestureDetector(
            // Se citește cu degetul; cititorul de ecran spune valorile de deasupra, graficul nu e un buton.
            excludeFromSemantics: true,
            behavior: HitTestBehavior.opaque,
            onTapDown: (d) => _select(d.localPosition.dx, c.maxWidth),
            onHorizontalDragUpdate: (d) => _select(d.localPosition.dx, c.maxWidth),
            child: Semantics(
              label: tr('{0}, {1} zile', [widget.title, widget.days.length]),
              child: CustomPaint(
                size: Size(c.maxWidth, widget.height),
                painter: _EvolutionPainter(
                  series: widget.series,
                  count: widget.days.length,
                  max: widget.max,
                  threshold: widget.threshold,
                  bands: widget.bands,
                  selected: _selected,
                  rtl: Directionality.of(context) == TextDirection.rtl,
                  dark: AppColors.isDark,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 4),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            for (final day in [
              widget.days.first,
              // Cu text mare încap doar capetele.
              if (widget.days.length > 13 && MediaQuery.textScalerOf(context).scale(10) <= 14) widget.days[widget.days.length ~/ 2],
              widget.days.last,
            ])
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(Fmt.shortDate(day), style: muted),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _EvolutionPainter extends CustomPainter {
  _EvolutionPainter({
    required this.series,
    required this.count,
    required this.max,
    required this.threshold,
    required this.bands,
    required this.selected,
    required this.rtl,
    required this.dark,
  });

  final List<ChartSeries> series;
  final int count;
  final double max;
  final int? threshold;
  final bool bands;
  final int? selected;
  final bool rtl, dark;

  @override
  void paint(Canvas canvas, Size size) {
    double x(int i) {
      final at = (i + 0.5) / count * size.width;
      return rtl ? size.width - at : at;
    }

    double y(double v) => size.height * (1 - (v / max).clamp(0, 1));
    canvas.clipRRect(RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(12)));
    if (bands) {
      for (final (from, to, severity) in [
        (0.0, Severity.moderateFrom.toDouble(), Severity.mild),
        (Severity.moderateFrom.toDouble(), Severity.strongFrom.toDouble(), Severity.moderate),
        (Severity.strongFrom.toDouble(), max, Severity.strong),
      ]) {
        canvas.drawRect(
          Rect.fromLTRB(0, y(to), size.width, y(from)),
          Paint()..color = severity.background.withValues(alpha: dark ? 0.5 : 0.75),
        );
      }
    }
    final grid = Paint()
      ..color = AppColors.borderStrong.withValues(alpha: 0.7)
      ..strokeWidth = 0.7;
    for (var i = 1; i < 4; i++) {
      canvas.drawLine(Offset(0, size.height * i / 4), Offset(size.width, size.height * i / 4), grid);
    }

    for (final s in series.where((s) => s.bars)) {
      final width = (size.width / count * 0.56).clamp(1.5, 20.0);
      for (var i = 0; i < count; i++) {
        final v = s.values[i];
        if (v == null) continue;
        canvas.drawRRect(
          RRect.fromRectAndCorners(
            Rect.fromLTRB(x(i) - width / 2, y(v), x(i) + width / 2, size.height),
            topLeft: Radius.circular(width / 2),
            topRight: Radius.circular(width / 2),
          ),
          Paint()..color = s.color,
        );
      }
    }
    for (final s in series.where((s) => !s.bars)) {
      final line = Paint()
        ..color = s.color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round;
      final path = Path();
      int? last;
      for (var i = 0; i < count; i++) {
        final v = s.values[i];
        if (v == null) continue;
        // Peste o săptămână fără date nu se trage linie: ar părea că a fost măsurat.
        last == null || i - last > 7 ? path.moveTo(x(i), y(v)) : path.lineTo(x(i), y(v));
        last = i;
      }
      canvas.drawPath(path, line);
      if (count <= 31) {
        for (var i = 0; i < count; i++) {
          if (s.values[i] case final v?) canvas.drawCircle(Offset(x(i), y(v)), 3.4, Paint()..color = s.color);
        }
      }
    }
    if (threshold case final t?) {
      final dash = Paint()
        ..color = AppColors.recording
        ..strokeWidth = 1.5
        ..strokeCap = StrokeCap.round;
      for (var at = 0.0; at < size.width; at += 9) {
        canvas.drawLine(Offset(at, y(t.toDouble())), Offset(at + 4, y(t.toDouble())), dash);
      }
    }
    if (selected case final i? when i < count) {
      canvas.drawLine(
        Offset(x(i), 0),
        Offset(x(i), size.height),
        Paint()
          ..color = AppColors.text.withValues(alpha: 0.55)
          ..strokeWidth = 1.5,
      );
    }
  }

  @override
  bool shouldRepaint(_EvolutionPainter old) =>
      old.series != series || old.selected != selected || old.threshold != threshold || old.dark != dark || old.rtl != rtl;
}
