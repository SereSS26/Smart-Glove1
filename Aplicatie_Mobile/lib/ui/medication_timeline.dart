import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../core/widgets.dart';
import '../data/db/models.dart';
import '../data/medications.dart';
import '../data/motor_state.dart';
import '../l10n/messages.dart';

/// Punct de stare motorie proiectat pe axa orelor zilei (06:00–22:00).
class TimelineStateMarker {
  const TimelineStateMarker({required this.hour, required this.kind});

  /// Ora în format zecimal (ex. 14.5 = 14:30).
  final double hour;
  final MotorStateKind kind;
}

/// Date agregate pe orele zilei (06:00–22:00) pentru corelația
/// Medicație ↔ Tremor ↔ Stare ON/OFF.
class DailyCorrelationData {
  const DailyCorrelationData({
    required this.hourlyTremor,
    required this.doseHours,
    required this.stateMarkers,
    required this.threshold,
    required this.insight,
  });

  static const int startHour = 6;
  static const int endHour = 22;

  /// Media indicelui de tremor (0..100) pe fiecare oră între [startHour] și [endHour].
  final Map<int, double> hourlyTremor;

  /// Orele aproximative (06.0..22.0) la care pacientul a luat medicația.
  final List<double> doseHours;

  /// Marcajele ON / OFF / Mișcări involuntare raportate pe parcursul zilei.
  final List<TimelineStateMarker> stateMarkers;

  final int threshold;
  final String? insight;

  bool get hasData => hourlyTremor.isNotEmpty || doseHours.isNotEmpty || stateMarkers.isNotEmpty;

  static DailyCorrelationData fromRecords({
    required List<SampleRecord> samples,
    required List<Intake> intakes,
    required List<MotorStateEntry> motorStates,
    required int threshold,
  }) {
    final sums = <int, double>{};
    final counts = <int, int>{};
    for (final s in samples) {
      final h = s.at.hour;
      if (h < startHour || h > endHour) continue;
      sums[h] = (sums[h] ?? 0) + s.index;
      counts[h] = (counts[h] ?? 0) + 1;
    }
    final hourly = <int, double>{
      for (final h in sums.keys) h: sums[h]! / counts[h]!,
    };

    // Deduplicăm orele dozelor luate în ferestre de 30 min pentru un grafic aerisit.
    final doseBuckets = <int, double>{};
    for (final i in intakes) {
      if (i.status != IntakeStatus.taken) continue;
      final t = i.at ?? i.scheduledAt;
      final h = t.hour + t.minute / 60.0;
      if (h < startHour || h > endHour) continue;
      final bucket = (h * 2).round();
      doseBuckets.putIfAbsent(bucket, () => h);
    }
    final doses = doseBuckets.values.toList()..sort();

    // Deduplicăm marcajele ON/OFF în ferestre de 30 min per tip.
    final markerBuckets = <(int, MotorStateKind), TimelineStateMarker>{};
    for (final m in motorStates) {
      final h = m.at.hour + m.at.minute / 60.0;
      if (h < startHour || h > endHour) continue;
      final bucket = (h * 2).round();
      markerBuckets.putIfAbsent((bucket, m.kind), () => TimelineStateMarker(hour: h, kind: m.kind));
    }
    final markers = markerBuckets.values.toList()..sort((a, b) => a.hour.compareTo(b.hour));

    // Comparație simplă înainte vs. 1–2 ore după doza luată.
    String? insight;
    if (doses.isNotEmpty && hourly.length >= 2) {
      final before = <double>[];
      final after = <double>[];
      for (final d in doses) {
        final hBefore = d.floor();
        if (hourly.containsKey(hBefore)) before.add(hourly[hBefore]!);
        if (hourly.containsKey(hBefore - 1)) before.add(hourly[hBefore - 1]!);
        for (final offset in [1, 2]) {
          final hAfter = d.floor() + offset;
          if (hourly.containsKey(hAfter)) after.add(hourly[hAfter]!);
        }
      }
      if (before.isNotEmpty && after.isNotEmpty) {
        final avgBefore = before.reduce((a, b) => a + b) / before.length;
        final avgAfter = after.reduce((a, b) => a + b) / after.length;
        final diff = (avgBefore - avgAfter).round();
        if (diff >= 5) {
          insight = tr('După medicație, tremorul scade în medie cu {0} puncte.', [diff]);
        } else if (diff <= -5) {
          insight = tr('După medicație, tremorul crește cu {0} puncte — util de discutat cu medicul.', [-diff]);
        } else {
          insight = tr('Tremorul rămâne relativ stabil înainte și după medicație.');
        }
      }
    }

    return DailyCorrelationData(
      hourlyTremor: hourly,
      doseHours: doses,
      stateMarkers: markers,
      threshold: threshold,
      insight: insight,
    );
  }
}

/// Grafic zilnic (06:00–22:00) ce corelează tremorul din mănușă, dozele luate și stările ON/OFF.
class MedicationTimelineCard extends StatelessWidget {
  const MedicationTimelineCard({
    super.key,
    required this.data,
    this.embedded = false,
  });

  final DailyCorrelationData data;

  /// Dacă este true, nu se învelește în `AppCard` (util în bottom sheet-uri).
  final bool embedded;

  @override
  Widget build(BuildContext context) {
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          tr('Corelație zilnică (06:00–22:00)'),
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 168,
          child: Semantics(
            label: tr('Grafic zilnic corelație medicație, tremor și stare ON/OFF'),
            child: CustomPaint(
              painter: _TimelinePainter(data: data),
              size: Size.infinite,
            ),
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 14,
          runSpacing: 6,
          children: [
            _LegendDot(color: AppColors.accent, label: tr('Tremor')),
            _LegendLine(color: AppColors.accentDark, label: tr('Doză luată')),
            if (data.stateMarkers.any((m) => m.kind == MotorStateKind.on))
              _LegendDot(color: AppColors.ok, label: tr('ON')),
            if (data.stateMarkers.any((m) => m.kind == MotorStateKind.off))
              _LegendDot(color: AppColors.bad, label: tr('OFF')),
            if (data.stateMarkers.any((m) => m.kind == MotorStateKind.dyskinesia))
              _LegendDot(color: AppColors.mod, label: tr('Mișcări')),
          ],
        ),
        if (data.insight != null) ...[
          const SizedBox(height: 8),
          Text(
            data.insight!,
            style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: AppColors.textMuted, height: 1.35),
          ),
        ],
      ],
    );

    if (embedded) return content;
    return AppCard(child: content);
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.label});
  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 9,
            height: 9,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 5),
          Text(label, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: AppColors.textMuted)),
        ],
      );
}

class _LegendLine extends StatelessWidget {
  const _LegendLine({required this.color, required this.label});
  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 3,
            height: 11,
            decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(2)),
          ),
          const SizedBox(width: 5),
          Text(label, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: AppColors.textMuted)),
        ],
      );
}

class _TimelinePainter extends CustomPainter {
  _TimelinePainter({required this.data});

  final DailyCorrelationData data;

  @override
  void paint(Canvas canvas, Size size) {
    const leftPad = 28.0;
    const rightPad = 10.0;
    const topPad = 12.0;
    const bottomPad = 32.0;

    final chartW = math.max(10.0, size.width - leftPad - rightPad);
    final chartH = math.max(10.0, size.height - topPad - bottomPad);
    final chartRight = leftPad + chartW;
    final chartBottom = topPad + chartH;

    double xForHour(double hour) {
      final frac = ((hour - DailyCorrelationData.startHour) /
              (DailyCorrelationData.endHour - DailyCorrelationData.startHour))
          .clamp(0.0, 1.0);
      return leftPad + frac * chartW;
    }

    double yForVal(double v) => topPad + chartH * (1 - (v.clamp(0.0, 100.0) / 100.0));

    // Linii de ghidaj orizontale (0, 50, 100)
    final gridPaint = Paint()
      ..color = AppColors.divider
      ..strokeWidth = 1;
    for (final v in [0.0, 50.0, 100.0]) {
      final y = yForVal(v);
      canvas.drawLine(Offset(leftPad, y), Offset(chartRight, y), gridPaint);
      final tp = TextPainter(
        text: TextSpan(
          text: '${v.round()}',
          style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: AppColors.textMuted),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(leftPad - tp.width - 5, y - tp.height / 2));
    }

    // Linia pragului de alertă (punctată)
    final yThresh = yForVal(data.threshold.toDouble());
    final threshPaint = Paint()
      ..color = AppColors.bad.withValues(alpha: 0.55)
      ..strokeWidth = 1.2;
    for (double x = leftPad; x < chartRight; x += 8) {
      canvas.drawLine(Offset(x, yThresh), Offset(math.min(x + 4, chartRight), yThresh), threshPaint);
    }

    // Linii verticale pentru dozele de medicație luate
    final dosePaint = Paint()
      ..color = AppColors.accentDark.withValues(alpha: 0.75)
      ..strokeWidth = 1.8;
    final doseDotPaint = Paint()..color = AppColors.accentDark;
    for (final h in data.doseHours) {
      final x = xForHour(h);
      for (double y = topPad + 4; y < chartBottom; y += 7) {
        canvas.drawLine(Offset(x, y), Offset(x, math.min(y + 4, chartBottom)), dosePaint);
      }
      canvas.drawCircle(Offset(x, topPad + 3), 3.5, doseDotPaint);
    }

    // Curba tremorului pe ore
    final sortedHours = data.hourlyTremor.keys.toList()..sort();
    if (sortedHours.isNotEmpty) {
      final pts = [for (final h in sortedHours) Offset(xForHour(h.toDouble()), yForVal(data.hourlyTremor[h]!))];
      if (pts.length >= 2) {
        final fillPath = Path()..moveTo(pts.first.dx, chartBottom);
        final linePath = Path()..moveTo(pts.first.dx, pts.first.dy);
        for (final p in pts) {
          fillPath.lineTo(p.dx, p.dy);
        }
        for (var i = 1; i < pts.length; i++) {
          linePath.lineTo(pts[i].dx, pts[i].dy);
        }
        fillPath.lineTo(pts.last.dx, chartBottom);
        fillPath.close();

        canvas.drawPath(
          fillPath,
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                AppColors.accent.withValues(alpha: 0.26),
                AppColors.accent.withValues(alpha: 0.02),
              ],
            ).createShader(Rect.fromLTRB(leftPad, topPad, chartRight, chartBottom)),
        );
        canvas.drawPath(
          linePath,
          Paint()
            ..color = AppColors.accent
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.6
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round,
        );
      }
      final dotFill = Paint()..color = AppColors.accent;
      final dotStroke = Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6;
      for (final p in pts) {
        canvas.drawCircle(p, 3.6, dotFill);
        canvas.drawCircle(p, 3.6, dotStroke);
      }
    }

    // Marcajele ON / OFF / Mișcări de-a lungul bazei graficului
    final markerY = chartBottom + 8;
    for (final m in data.stateMarkers) {
      final x = xForHour(m.hour);
      final color = switch (m.kind) {
        MotorStateKind.on => AppColors.ok,
        MotorStateKind.off => AppColors.bad,
        MotorStateKind.dyskinesia => AppColors.mod,
      };
      canvas.drawCircle(Offset(x, markerY), 4.2, Paint()..color = color);
    }

    // Etichete orare (06, 10, 14, 18, 22)
    for (final h in [6, 10, 14, 18, 22]) {
      final x = xForHour(h.toDouble());
      final tp = TextPainter(
        text: TextSpan(
          text: '${h.toString().padLeft(2, '0')}:00',
          style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: AppColors.textMuted),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final dx = (x - tp.width / 2).clamp(leftPad - 4, size.width - tp.width);
      tp.paint(canvas, Offset(dx, chartBottom + 16));
    }
  }

  @override
  bool shouldRepaint(covariant _TimelinePainter old) => old.data != data;
}
