import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../core/theme.dart';
import '../l10n/messages.dart';

/// O axă normalizată (0–100, unde mai mare = mai stabil / mai bine) din profilul multimodal.
class MultimodalAxis {
  const MultimodalAxis({required this.label, this.current, this.previous});

  final String label;

  /// Scor 0–100 în perioada curentă (null = nemăsurat încă).
  final double? current;

  /// Scor 0–100 în perioada anterioară, pentru suprapunere vizuală.
  final double? previous;
}

/// Profil motor multimodal pe 4 axe (mănușă + telefon + voce AI), cu scor global compozit.
class MultimodalProfile {
  const MultimodalProfile({required this.axes});

  final List<MultimodalAxis> axes;

  /// Construiește profilul pacientului din cele 4 modalități senzoriale:
  /// tremor (giroscop), dexteritate (tapping flex), control fin (spirală), voce (AI).
  factory MultimodalProfile.patient({
    double? tremorAvg,
    double? previousTremorAvg,
    double? tappingRate,
    double? previousTappingRate,
    double? spiralIndex,
    double? previousSpiralIndex,
    double? voiceIndex,
    double? previousVoiceIndex,
  }) {
    return MultimodalProfile(
      axes: [
        MultimodalAxis(
          label: tr('Tremor'),
          current: _invertIndex(tremorAvg),
          previous: _invertIndex(previousTremorAvg),
        ),
        MultimodalAxis(
          label: tr('Degete'),
          current: _tappingScore(tappingRate),
          previous: _tappingScore(previousTappingRate),
        ),
        MultimodalAxis(
          label: tr('Spirală'),
          current: _invertIndex(spiralIndex),
          previous: _invertIndex(previousSpiralIndex),
        ),
        MultimodalAxis(
          label: tr('Voce'),
          current: _invertIndex(voiceIndex),
          previous: _invertIndex(previousVoiceIndex),
        ),
      ],
    );
  }

  /// Construiește profilul clinic pe 4 axe pentru tabloul medicului.
  /// Când pacientul are teste de Spirală sau Voce AI, arată toate cele 4 modalități senzoriale;
  /// altfel combină tremorul, tapping-ul, aderența și timpul sub prag.
  factory MultimodalProfile.clinic({
    double? tremorAvg,
    double? previousTremorAvg,
    double? tappingRate,
    double? previousTappingRate,
    double? spiralIndex,
    double? previousSpiralIndex,
    double? voiceIndex,
    double? previousVoiceIndex,
    double? adherencePercent,
    double? overThresholdPercent,
  }) {
    final hasExtraModalities = spiralIndex != null || voiceIndex != null;
    if (hasExtraModalities) {
      return MultimodalProfile.patient(
        tremorAvg: tremorAvg,
        previousTremorAvg: previousTremorAvg,
        tappingRate: tappingRate,
        previousTappingRate: previousTappingRate,
        spiralIndex: spiralIndex,
        previousSpiralIndex: previousSpiralIndex,
        voiceIndex: voiceIndex,
        previousVoiceIndex: previousVoiceIndex,
      );
    }
    return MultimodalProfile(
      axes: [
        MultimodalAxis(
          label: tr('Tremor'),
          current: _invertIndex(tremorAvg),
          previous: _invertIndex(previousTremorAvg),
        ),
        MultimodalAxis(
          label: tr('Tapping'),
          current: _tappingScore(tappingRate),
          previous: _tappingScore(previousTappingRate),
        ),
        MultimodalAxis(
          label: tr('Medicație'),
          current: adherencePercent?.clamp(0.0, 100.0).toDouble(),
        ),
        MultimodalAxis(
          label: tr('Sub prag'),
          current: overThresholdPercent == null ? null : (100.0 - overThresholdPercent).clamp(0.0, 100.0).toDouble(),
        ),
      ],
    );
  }

  static double? _invertIndex(double? index) => index == null ? null : (100.0 - index).clamp(0.0, 100.0).toDouble();

  /// 5,0 atingeri/s = 100 puncte de dexteritate.
  static double? _tappingScore(double? rate) => rate == null ? null : (rate / 5.0 * 100.0).clamp(0.0, 100.0).toDouble();

  int get measuredCount => axes.where((a) => a.current != null).length;

  bool get hasAny => measuredCount > 0;

  bool get hasPrevious => axes.where((a) => a.previous != null).length >= 3;

  /// Media scorurilor măsurate (0–100).
  int? get overallScore {
    final vals = [for (final a in axes) ?a.current];
    if (vals.isEmpty) return null;
    return (vals.reduce((a, b) => a + b) / vals.length).round();
  }

  /// Diferența (în puncte 0–100) față de perioada anterioară, pe axele comune.
  int? get deltaVsPrevious {
    var sumDiff = 0.0;
    var n = 0;
    for (final a in axes) {
      if (a.current != null && a.previous != null) {
        sumDiff += a.current! - a.previous!;
        n++;
      }
    }
    if (n == 0) return null;
    return (sumDiff / n).round();
  }
}

/// Grafic radar cu 4 axe (0–100) ce compară starea motorie curentă cu perioada anterioară.
class MultimodalRadarChart extends StatelessWidget {
  const MultimodalRadarChart({super.key, required this.profile, this.size = 244});

  final MultimodalProfile profile;
  final double size;

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    final score = profile.overallScore;
    final delta = profile.deltaVsPrevious;
    final dir = Directionality.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (score != null)
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(color: AppColors.accentSoft, borderRadius: BorderRadius.circular(999)),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Symbols.radar_rounded, size: 18, color: AppColors.accentDark),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        tr('Scor global: {0} / 100', [score]),
                        style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.accentDark, fontFeatures: tabular),
                      ),
                    ),
                  ],
                ),
              ),
              if (delta != null && delta != 0)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                  decoration: BoxDecoration(
                    color: delta > 0 ? AppColors.okBg : AppColors.badBg,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    delta > 0 ? '+$delta' : '$delta',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: delta > 0 ? AppColors.okFg : AppColors.badFg,
                      fontFeatures: tabular,
                    ),
                  ),
                ),
            ],
          ),
        const SizedBox(height: 10),
        Center(
          child: Semantics(
            label: tr('Profil multimodal pe {0} axe', [profile.axes.length]),
            child: LayoutBuilder(
              builder: (context, c) {
                final w = math.min(size + 36, c.maxWidth);
                return SizedBox(
                  width: w,
                  height: size,
                  child: CustomPaint(
                    painter: _RadarPainter(
                      axes: profile.axes,
                      drawPrevious: profile.hasPrevious,
                      textDirection: dir,
                    ),
                  ),
                );
              },
            ),
          ),
        ),
        const SizedBox(height: 6),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 16,
          runSpacing: 6,
          children: [
            _LegendDot(color: AppColors.accent, label: tr('Curent')),
            if (profile.hasPrevious) _LegendDot(color: AppColors.textMuted, label: tr('Anterior'), dashed: true),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          tr('Scor 0–100 (mai mare = mai stabil). Indicator orientativ.'),
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12, color: AppColors.textMuted, height: 1.3),
        ),
      ],
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.label, this.dashed = false});
  final Color color;
  final String label;
  final bool dashed;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 12,
          height: dashed ? 3 : 12,
          decoration: BoxDecoration(
            color: color,
            shape: dashed ? BoxShape.rectangle : BoxShape.circle,
            borderRadius: dashed ? BorderRadius.circular(2) : null,
          ),
        ),
        const SizedBox(width: 6),
        Text(label, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.textMuted)),
      ],
    );
  }
}

class _RadarPainter extends CustomPainter {
  _RadarPainter({required this.axes, required this.drawPrevious, required this.textDirection});
  final List<MultimodalAxis> axes;
  final bool drawPrevious;
  final TextDirection textDirection;

  @override
  void paint(Canvas canvas, Size size) {
    final n = axes.length;
    if (n < 3) return;
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) * 0.27;

    Offset pointAt(int i, double fraction) {
      final angle = -math.pi / 2 + (2 * math.pi * i / n);
      return Offset(
        center.dx + math.cos(angle) * radius * fraction,
        center.dy + math.sin(angle) * radius * fraction,
      );
    }

    // 1. Inele concentrice (25%, 50%, 75%, 100%)
    final gridPaint = Paint()
      ..color = AppColors.border
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;

    for (final level in const [0.25, 0.5, 0.75, 1.0]) {
      final path = Path();
      for (var i = 0; i < n; i++) {
        final p = pointAt(i, level);
        if (i == 0) {
          path.moveTo(p.dx, p.dy);
        } else {
          path.lineTo(p.dx, p.dy);
        }
      }
      path.close();
      canvas.drawPath(path, gridPaint);
    }

    // 2. Axe radiale + etichete încadrate strict în limitele canvas-ului (fără tăiere pe ecrane înguste).
    for (var i = 0; i < n; i++) {
      final outer = pointAt(i, 1.0);
      canvas.drawLine(center, outer, gridPaint);

      final labelPos = pointAt(i, 1.42);
      final val = axes[i].current;
      final scoreText = val == null ? '—' : '${val.round()}';
      final tp = TextPainter(
        text: TextSpan(
          children: [
            TextSpan(
              text: '${axes[i].label}\n',
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: AppColors.text, height: 1.2),
            ),
            TextSpan(
              text: scoreText,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: val == null ? AppColors.textMuted : AppColors.accentDark,
                height: 1.2,
              ),
            ),
          ],
        ),
        textAlign: TextAlign.center,
        textDirection: textDirection,
      )..layout(maxWidth: size.width * 0.36);
      final dx = (labelPos.dx - tp.width / 2).clamp(2.0, math.max(2.0, size.width - tp.width - 2.0)).toDouble();
      final dy = (labelPos.dy - tp.height / 2).clamp(2.0, math.max(2.0, size.height - tp.height - 2.0)).toDouble();
      tp.paint(canvas, Offset(dx, dy));
    }

    // 3. Poligonul anterior (doar când cel puțin 3 axe au date anterioare, ca să nu deseneze axe nemăsurate la 0 %).
    if (drawPrevious) {
      final prevPath = Path();
      for (var i = 0; i < n; i++) {
        final f = ((axes[i].previous ?? 0) / 100.0).clamp(0.05, 1.0);
        final p = pointAt(i, f);
        if (i == 0) {
          prevPath.moveTo(p.dx, p.dy);
        } else {
          prevPath.lineTo(p.dx, p.dy);
        }
      }
      prevPath.close();
      canvas.drawPath(
        prevPath,
        Paint()
          ..color = AppColors.textMuted.withValues(alpha: 0.10)
          ..style = PaintingStyle.fill,
      );
      canvas.drawPath(
        prevPath,
        Paint()
          ..color = AppColors.textMuted.withValues(alpha: 0.65)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6,
      );
    }

    // 4. Poligonul curent
    if (axes.any((a) => a.current != null)) {
      final curPath = Path();
      final dots = <Offset>[];
      for (var i = 0; i < n; i++) {
        final v = axes[i].current;
        final f = v == null ? 0.06 : (v / 100.0).clamp(0.06, 1.0);
        final p = pointAt(i, f);
        if (v != null) dots.add(p);
        if (i == 0) {
          curPath.moveTo(p.dx, p.dy);
        } else {
          curPath.lineTo(p.dx, p.dy);
        }
      }
      curPath.close();
      canvas.drawPath(
        curPath,
        Paint()
          ..color = AppColors.accent.withValues(alpha: 0.22)
          ..style = PaintingStyle.fill,
      );
      canvas.drawPath(
        curPath,
        Paint()
          ..color = AppColors.accent
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4
          ..strokeJoin = StrokeJoin.round,
      );

      // Puncte evidențiate pentru axele măsurate
      final halo = Paint()..color = AppColors.surface;
      final dot = Paint()..color = AppColors.accentDark;
      for (final p in dots) {
        canvas.drawCircle(p, 5.2, halo);
        canvas.drawCircle(p, 3.6, dot);
      }
    }
  }

  @override
  bool shouldRepaint(_RadarPainter old) =>
      old.axes != axes || old.drawPrevious != drawPrevious || old.textDirection != textDirection;
}
