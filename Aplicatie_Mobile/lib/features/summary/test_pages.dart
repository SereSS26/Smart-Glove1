import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../core/format.dart';
import '../../core/glove_source.dart';
import '../../core/tests.dart';
import '../../core/theme.dart';
import '../../data/db/models.dart';
import '../../l10n/messages.dart';
import '../../services/voice/voice_measures.dart';
import '../../services/voice/voice_texts.dart';
import '../../state/providers.dart';
import '../../ui/ui.dart';
import '../history/session_detail_screen.dart';
import '../tests/test_runner_screen.dart';
import '../tests/voice_details.dart';
import '../tests/voice_test_screen.dart';
import 'summary_data.dart';

/// Vocea: ultimul rezultat, cum s-a schimbat de la un test la altul și câteva măsuri.
class VoicePage extends ConsumerWidget {
  const VoicePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tr = translationsOf(context);
    final results = ref.watch(recentTestsProvider).value?.voice;
    if (results == null) return const SkeletonCard(lines: 5);
    final last = results.firstOrNull, index = last?.value.round(), usual = earlierAverage(results);
    final band = index == null ? null : VoiceBand.of(index);
    return _TestPage(
      hero: HeroRing(
        size: 236,
        fraction: (index ?? 0) / 100,
        value: index == null ? '–' : '$index',
        caption: index == null ? null : tr('din 100'),
        icon: Symbols.mic_rounded,
        color: band?.severity.dot ?? AppColors.healthIndigo,
      ),
      title: switch (band) {
        null => tr('Încă nu ai un test vocal'),
        VoiceBand.usual => tr('Voce obișnuită'),
        VoiceBand.raised => tr('Tremor vocal crescut'),
        VoiceBand.high => tr('Tremor vocal ridicat'),
      },
      detail: last == null ? tr('Spui „Aaaa” 6 secunde, iar telefonul măsoară cât oscilează vocea.') : voiceSummary(last.metrics),
      results: results,
      color: AppColors.healthIndigo,
      read: (v) => '${v.round()}',
      figures: [
        if (last != null) ...[
          Metric(
            title: tr('Ultimul test'),
            color: AppColors.healthIndigoFg,
            value: '$index',
            detail: Fmt.dayAndTime(last.startedAt),
            onTap: () => _openResult(context, last),
          ),
          Metric(title: tr('De obicei'), color: AppColors.healthIndigoFg, value: usual == null ? '—' : '${usual.round()}'),
          ...voiceMeasures(last.metrics, tr).take(4),
        ],
      ],
      action: tr('Fă testul vocal'),
      onAction: () => _open(context, const VoiceTestScreen()),
      aboutTitle: tr('Despre tremorul vocii'),
      about: tr(
        'Tremorul vocii are multe cauze, de la oboseală la medicamente. Indicele arată schimbarea în timp și nu pune un diagnostic.',
      ),
    );
  }
}

/// Tapping-ul: câte atingeri pe secundă, față de testele dinainte.
class TappingPage extends ConsumerWidget {
  const TappingPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tr = translationsOf(context);
    final results = ref.watch(recentTestsProvider).value?.tapping;
    if (results == null) return const SkeletonCard(lines: 5);
    final last = results.firstOrNull, usual = earlierAverage(results);
    final connected = ref.watch(connectionProvider) == GloveConnection.connected;
    final change = last == null || usual == null || usual == 0 ? null : ((last.value - usual) / usual * 100).round();
    final best = results.isEmpty ? null : results.map((r) => r.value).reduce(math.max);
    return _TestPage(
      hero: HeroRing(
        size: 236,
        fraction: (last?.value ?? 0) / 6,
        value: last == null ? '–' : Fmt.decimal(last.value),
        caption: last == null ? null : tr('atingeri/s'),
        icon: Symbols.touch_app_rounded,
        color: AppColors.healthTeal,
      ),
      title: switch (change) {
        null when last == null => tr('Încă nu ai un test de tapping'),
        null => tr('Primul tău test'),
        final c when c >= 5 => tr('Mai rapid ca de obicei'),
        final c when c <= -5 => tr('Mai lent ca de obicei'),
        _ => tr('Ca de obicei'),
      },
      detail: switch (change) {
        null when last == null => tr('Atingi cât de repede poți, iar telefonul numără atingerile.'),
        null => tr('Testele următoare arată dacă viteza se schimbă.'),
        final c when c >= 5 => tr('Cu {0} % peste media testelor dinainte.', [c]),
        final c when c <= -5 => tr('Cu {0} % sub media testelor dinainte.', [-c]),
        _ => tr('Viteza e apropiată de media testelor dinainte.'),
      },
      results: results,
      color: AppColors.healthTeal,
      read: (v) => ltr('${Fmt.decimal(v)}/s'),
      figures: [
        if (last != null) ...[
          Metric(
            title: tr('Ultimul test'),
            color: AppColors.healthTealFg,
            value: ltr('${Fmt.decimal(last.value)}/s'),
            detail: Fmt.dayAndTime(last.startedAt),
            onTap: () => _openResult(context, last),
          ),
          Metric(title: tr('De obicei'), color: AppColors.healthTealFg, value: usual == null ? '—' : ltr('${Fmt.decimal(usual)}/s')),
          Metric(title: tr('Cel mai rapid'), color: AppColors.healthTealFg, value: ltr('${Fmt.decimal(best!)}/s')),
          if (last.metrics['taps'] case final taps?) Metric(title: tr('Atingeri'), color: AppColors.healthTealFg, value: '$taps'),
        ],
      ],
      action: connected ? tr('Fă testul cu mănușa') : tr('Fă testul pe ecran'),
      onAction: () => _open(context, TestRunnerScreen(tests: [connected ? TestKind.tappingGlove : TestKind.tappingScreen])),
      aboutTitle: tr('Despre tapping'),
      about: tr(
        'Cât de repede se ating degetele arată cât de ușor se mișcă mâna. Mai multe atingeri pe secundă înseamnă, de obicei, o mișcare mai ușoară.',
      ),
    );
  }
}

void _open(BuildContext context, Widget screen) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));

void _openResult(BuildContext context, TestResultRecord result) => _open(context, SessionDetailScreen(sessionId: result.sessionId!));

/// Cadrul comun: inelul, concluzia, testele dinainte, butonul, cifrele și explicația.
class _TestPage extends StatelessWidget {
  const _TestPage({
    required this.hero,
    required this.title,
    required this.detail,
    required this.results,
    required this.color,
    required this.read,
    required this.figures,
    required this.action,
    required this.onAction,
    required this.aboutTitle,
    required this.about,
  });

  final Widget hero;
  final String title, detail;

  /// Cele mai noi primele.
  final List<TestResultRecord> results;
  final Color color;
  final String Function(double value) read;
  final List<Widget> figures;
  final String action;
  final VoidCallback onAction;
  final String aboutTitle, about;

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    final oldest = results.reversed.toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 10),
        Center(child: hero),
        const SizedBox(height: 24),
        Headline(title, detail: detail),
        if (oldest.length > 1) ...[
          const SizedBox(height: 18),
          Text(tr('ultimele {0} teste', [oldest.length]), style: TextStyle(fontSize: 15, color: AppColors.textMuted)),
          const SizedBox(height: 2),
          CapsuleChart(
            bars: [for (final r in oldest) (0, r.value)],
            slots: oldest.length,
            fromZero: true,
            color: color,
            semanticsLabel: tr('ultimele {0} teste', [oldest.length]),
            read: (i) => (read(oldest[i].value), Fmt.shortDate(oldest[i].startedAt)),
            from: Fmt.shortDate(oldest.first.startedAt),
            to: Fmt.shortDate(oldest.last.startedAt),
          ),
        ],
        const SizedBox(height: 18),
        GradientButton(label: action, icon: Symbols.play_arrow_rounded, onPressed: onAction),
        if (figures.isNotEmpty) ...[const SizedBox(height: 26), MetricGrid(spacing: 20, children: figures)],
        const SizedBox(height: 30),
        AboutText(title: aboutTitle, text: about),
      ],
    );
  }
}
