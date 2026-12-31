import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../core/adaptive_row.dart';
import '../core/fit_words.dart';
import '../core/theme.dart';
import '../services/insight.dart';

/// O observație, spusă întâi în cuvinte, apoi arătată ca două bare: gri ce era, colorat ce e acum.
/// Barele pornesc de la zero, deci diferența dintre ele e cea adevărată.
class InsightRow extends StatelessWidget {
  const InsightRow(this.insight, {super.key});

  final Insight insight;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Icon(Symbols.lightbulb_rounded, size: 24, fill: 1, color: AppColors.mod),
      const SizedBox(width: 10),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            FitWords.text(insight.text, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600, height: 1.35)),
            if ((insight.reference, insight.value) case ((String, double) reference, (String, double) value)) ...[
              const SizedBox(height: 10),
              _bar(reference, math.max(reference.$2, value.$2), AppColors.mutedDot.withValues(alpha: 0.55)),
              const SizedBox(height: 8),
              _bar(value, math.max(reference.$2, value.$2), Severity.fromIndex(value.$2.round()).dot),
            ],
          ],
        ),
      ),
    ],
  );

  static Widget _bar((String, double) item, double max, Color color) => MergeSemantics(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AdaptiveRow(
          side: Text(
            '${item.$2.round()}',
            style: const TextStyle(fontSize: 20, height: 1.15, fontWeight: FontWeight.w800, fontFeatures: tabular),
          ),
          child: FitWords.text(item.$1, style: TextStyle(fontSize: 15, color: AppColors.textMuted)),
        ),
        const SizedBox(height: 4),
        DecoratedBox(
          decoration: ShapeDecoration(color: AppColors.track, shape: const StadiumBorder()),
          child: SizedBox(
            height: 12,
            child: FractionallySizedBox(
              alignment: AlignmentDirectional.centerStart,
              widthFactor: max <= 0 ? 0 : (item.$2 / max).clamp(0, 1),
              child: DecoratedBox(
                decoration: ShapeDecoration(color: color, shape: const StadiumBorder()),
              ),
            ),
          ),
        ),
      ],
    ),
  );
}
