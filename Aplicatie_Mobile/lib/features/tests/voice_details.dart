import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../l10n/messages.dart';
import '../../services/voice/voice_measures.dart';
import '../../ui/ui.dart';

/// Cum arată fiecare treaptă a indicelui vocal: mereu culoare și iconiță, lângă cuvânt.
extension VoiceBandLook on VoiceBand {
  /// Aceleași culori ca la tremorul mâinii: verde, portocaliu, roșu.
  Severity get severity => switch (this) {
    VoiceBand.usual => Severity.mild,
    VoiceBand.raised => Severity.moderate,
    VoiceBand.high => Severity.strong,
  };

  IconData get icon => switch (this) {
    VoiceBand.usual => Symbols.check_circle_rounded,
    VoiceBand.raised => Symbols.trending_up_rounded,
    VoiceBand.high => Symbols.error_rounded,
  };
}

/// Măsurile din spatele indicelui, cele mai importante întâi. [metrics] vine din rezultatul salvat.
List<Widget> voiceMeasures(Map<String, num> metrics, MessageLookup tr) {
  String? value(String key, int decimals, String unit) => switch (metrics[key]) {
    null => null,
    final v => '${Fmt.fixed(v, decimals)}${unit.isEmpty ? '' : ' $unit'}',
  };
  String rate(String key) => switch (metrics[key]) {
    null || 0 => tr('oscilație 3–8 Hz'),
    final hz => tr('la {0} Hz', [Fmt.hz(hz.toDouble())]),
  };
  final tiles = [
    (tr('Tremorul tonului'), value('f0_tremor_pct', 1, '%'), rate('f0_tremor_hz')),
    (tr('Tremorul intensității'), value('amp_tremor_pct', 1, '%'), rate('amp_tremor_hz')),
    (tr('Instabilitate (PPE)'), value('ppe', 2, ''), tr('0 = perfect regulat')),
    (tr('Tonul vocii (F0)'), value('f0_hz', 0, 'Hz'), tr('mediana')),
    (tr('Jitter'), value('jitter_pct', 2, '%'), tr('variația perioadei')),
    (tr('Shimmer'), value('shimmer_pct', 2, '%'), tr('variația amplitudinii')),
    (tr('HNR'), value('hnr_db', 1, 'dB'), tr('voce față de zgomot')),
    (tr('CPPS'), value('cpps_db', 1, 'dB'), tr('claritatea vocii')),
    (tr('Semnal / zgomot'), value('snr_db', 0, 'dB'), tr('camera')),
    (tr('Voce analizată'), value('core_seconds', 1, 's'), tr('partea stabilă')),
  ];
  return [
    for (final (label, text, sub) in tiles)
      if (text != null) Metric(title: label, color: AppColors.healthIndigoFg, value: text, detail: sub),
  ];
}

/// Toate măsurile, pentru medic, cu nota despre cele care nu intră în indice.
class VoiceMeasuresGrid extends StatelessWidget {
  const VoiceMeasuresGrid({super.key, required this.metrics});

  final Map<String, num> metrics;

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MetricGrid(spacing: 16, children: voiceMeasures(metrics, tr)),
        const SizedBox(height: 10),
        Text(
          metrics['on_phone'] == 1
              ? tr('Calculat pe telefon: jitter, shimmer și CPPS apar doar la analiza de pe server.')
              : tr('Jitter, shimmer, HNR și CPPS depind mult de telefon și de cameră, deci nu intră în indice.'),
          style: TextStyle(fontSize: 15, height: 1.35, color: AppColors.textMuted),
        ),
      ],
    );
  }
}
