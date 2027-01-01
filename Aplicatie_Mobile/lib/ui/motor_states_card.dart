import 'package:flutter/material.dart';

import '../core/fit_words.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import '../data/motor_state.dart';
import '../l10n/messages.dart';

/// Culoarea unei stări, aceeași peste tot: verde, portocaliu, violet. Stă mereu lângă numele stării.
Color motorStateColor(MotorStateKind kind) => switch (kind) {
  MotorStateKind.on => AppColors.ok,
  MotorStateKind.off => AppColors.mod,
  MotorStateKind.dyskinesia => AppColors.healthPurple,
};

/// Stările ON / OFF notate de pacient: o bară împărțită după cât de des apare fiecare, cu numărul lor.
class MotorStatesCard extends StatelessWidget {
  const MotorStatesCard({super.key, required this.summary});

  final MotorStateSummary summary;

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    final parts = [
      for (final (kind, count) in [
        (MotorStateKind.on, summary.onCount),
        (MotorStateKind.off, summary.offCount),
        (MotorStateKind.dyskinesia, summary.dyskinesiaCount),
      ])
        (kind.label, count, motorStateColor(kind)),
    ];
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FitWords.text(tr('Stări ON / OFF notate de pacient'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
          const SizedBox(height: 12),
          ExcludeSemantics(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Row(
                children: [
                  for (final (_, count, color) in parts)
                    if (count > 0)
                      Expanded(
                        flex: count,
                        child: Container(height: 16, color: color),
                      ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 18,
            runSpacing: 6,
            children: [
              for (final (label, count, color) in parts)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 12,
                      height: 12,
                      decoration: ShapeDecoration(color: color, shape: smooth(3)),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: FitWords.text('$label: $count', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                    ),
                  ],
                ),
            ],
          ),
        ],
      ),
    );
  }
}
