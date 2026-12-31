import 'package:flutter/material.dart';

import '../../core/fit_words.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../l10n/messages.dart';
import '../../services/dose_curve.dart';
import 'charts.dart';

/// „Efectul dozei”: tremorul în orele de după medicament și ce se vede din el, la fel pentru pacient și pentru medic.
class DoseCurveCard extends StatelessWidget {
  const DoseCurveCard({super.key, required this.curve, this.forDoctor = false, this.embedded = false});

  final DoseCurve curve;
  final bool forDoctor;

  /// Fără cartonaș propriu, într-o foaie de jos.
  final bool embedded;

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    final muted = TextStyle(fontSize: 15, height: 1.35, color: AppColors.textMuted);
    final rise = curve.rise;
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionLabel(tr('Efectul dozei, ultimele {0} zile', [DoseCurve.window])),
        const SizedBox(height: 6),
        FitWords.text(curve.finding, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, height: 1.35)),
        if (curve.hasChart) ...[
          const SizedBox(height: 10),
          IndexBarChart(
            height: 148,
            bars: [
              BarDatum('-1', curve.before?.mean, detail: '-1 h'),
              for (final (h, hour) in curve.hours.indexed)
                BarDatum('$h', hour?.mean, highlight: rise != null && h >= rise, dose: h == 0, detail: '+$h h'),
            ],
            semanticsLabel: [
              if (curve.before case final before?) tr('Înainte de doză: {0}', [before.mean.round()]),
              for (final (h, hour) in curve.hours.indexed)
                if (hour != null) tr('Ora {0} după doză: {1}', [h, hour.mean.round()]),
            ].join('. '),
          ),
          FitWords.text(tr('Media indicelui, după orele trecute de la doză (-1 = ora dinainte)'), style: muted),
        ],
        const SizedBox(height: 8),
        FitWords.text(
          forDoctor
              ? tr('Doze cu măsurători: {0}. Graficul nu separă efectul dozei de ora zilei.', [curve.doses])
              : curve.hasChart && !curve.gap
              ? tr('Arată-i graficul medicului. Nu schimba singur doza sau orele.')
              : tr('Poartă mănușa câteva minute, la o oră, la trei și la cinci ore după doză.'),
          style: muted,
        ),
      ],
    );
    return embedded ? content : AppCard(child: content);
  }
}
