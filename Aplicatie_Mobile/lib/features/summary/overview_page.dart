import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../core/format.dart';
import '../../core/glove_source.dart';
import '../../core/responsive.dart';
import '../../core/strings.dart';
import '../../core/theme.dart';
import '../../data/medications.dart';
import '../../l10n/messages.dart';
import '../../services/history_stats.dart';
import '../../services/voice/voice_measures.dart';
import '../../services/voice/voice_texts.dart';
import '../../state/providers.dart';
import '../../state/reminder_providers.dart';
import '../../ui/ui.dart';
import '../connect/connect_screen.dart';
import '../consultation/consultation_screen.dart';
import '../history/history_screen.dart';
import '../reminders/reminders_screen.dart';
import '../reminders/today_plan.dart';
import '../tests/test_picker_screen.dart';
import '../tests/voice_details.dart';
import 'summary_data.dart';
import 'tremor_page.dart' show lastSecondsRange;

/// Toate pe scurt: ce e important acum, câte un cartonaș pentru fiecare fel de măsurătoare și ce poți face mai departe.
class OverviewPage extends ConsumerWidget {
  const OverviewPage({super.key, this.active = true});

  final bool active;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tr = translationsOf(context);
    final history = ref.watch(historyDataProvider((Period.week, 0)));
    final plan = ref.watch(todayPlanProvider);
    final week = history.value;
    void open(Widget screen) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));
    final tests = ref.watch(recentTestsProvider);
    // Ce s-a înregistrat cu mănușa simulată într-un cont adevărat nu spune nimic despre om.
    final mean = ref.watch(gloveCountsProvider) ? week?.stats.mean?.round() : null;
    final loading = week == null && !history.hasError || !tests.hasValue && !tests.hasError || plan == null;
    final finding = loading
        ? null
        : dosesToDo(plan) ??
              (mean == null && tests.hasValue ? phoneTestFinding(tests.requireValue) : null) ??
              weekFinding(week: mean, delta: week?.stats.deltaPercent);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 12, 8, 24),
          // Cât se citesc datele, rămâne locul textului: cartonașele nu sar în jos când apare.
          child: finding == null ? const SizedBox(height: 112) : Headline(finding.title, detail: finding.text),
        ),
        const _GloveNotice(),
        CardColumns(
          spacing: 12,
          children: [
            _TremorCard(active: active),
            const _DosesCard(),
            const _VoiceCard(),
            const _TappingCard(),
          ],
        ),
        const SizedBox(height: 34),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(header: true, child: Text(tr('Pentru tine'), style: AppText.display(28))),
              if (week?.insights case final insights? when insights.isNotEmpty)
                ForYouRow(
                  eyebrow: tr('Din datele tale'),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 18,
                    children: [for (final insight in insights.take(2)) InsightRow(insight)],
                  ),
                ),
              ForYouRow.link(
                eyebrow: tr('Evaluare'),
                title: tr('Cum e mâna ta azi?'),
                detail: tr('4 teste · 3 min'),
                icon: Symbols.ecg_heart_rounded,
                tint: Tint.tremor,
                onTap: () => open(const TestPickerScreen()),
              ),
              ForYouRow.link(
                eyebrow: tr('Consultația'),
                title: tr('Pregătește întâlnirea cu medicul'),
                detail: tr('întrebările tale și ce s-a schimbat'),
                icon: Symbols.stethoscope_rounded,
                tint: Tint.voice,
                onTap: () => open(const ConsultationScreen()),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Mănușa adevărată nu trimite date: se spune sus, cu drumul direct spre conectare.
class _GloveNotice extends ConsumerWidget {
  const _GloveNotice();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tr = translationsOf(context);
    final connected = ref.watch(connectionProvider) == GloveConnection.connected;
    if (connected || ref.watch(gloveSourceProvider).isSimulated) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: CapsuleRow(
        icon: Symbols.bluetooth_rounded,
        title: tr('Conectează mănușa'),
        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ConnectScreen())),
      ),
    );
  }
}

void _openTopic(WidgetRef ref, SummaryTopic topic) => ref.read(summaryTopicProvider.notifier).open(topic);

/// Mărimea desenului din dreapta unui cartonaș.
const _drawing = 96.0;

/// Tremorul: mâna mică, vie, indicele de acum și săptămâna.
class _TremorCard extends ConsumerWidget {
  const _TremorCard({required this.active});

  final bool active;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tr = translationsOf(context);
    final live = active ? ref.watch(liveProvider) : ref.read(liveProvider);
    final threshold = ref.watch(settingsProvider.select((s) => s.alertThreshold));
    final simulated = ref.watch(settingsProvider.select((s) => s.demoMode));
    final stats = ref.watch(historyDataProvider((Period.week, 0))).value?.stats;
    final now = live.stale ? null : live.packet;
    final mean = stats?.mean?.round();
    final index = now?.tremorIndex ?? mean;
    final over = stats?.overThreshold?.round();
    return SummaryCard(
      name: tr(S.tremor),
      tint: AppColors.healthRed,
      onTap: () => _openTopic(ref, SummaryTopic.tremor),
      value: index == null ? tr(S.noData) : '$index · ${Severity.fromIndex(index).label}',
      note: now == null
          ? (mean == null ? null : tr('media săptămânii'))
          : simulated
          ? tr('acum, simulat')
          : tr('acum'),
      second: now == null || live.history.isEmpty ? null : (tr(S.last30s), lastSecondsRange(live.history)),
      drawing: HeroHand(index: index, threshold: threshold, fingers: now?.fingers ?? const [null, null], height: _drawing, number: false),
      facts: [
        CardFact(
          tr('Săptămâna asta'),
          mean == null ? '—' : '$mean',
          detail: stats?.previousMean == null ? null : tr('săptămâna trecută: {0}', [stats!.previousMean!.round()]),
        ),
        CardFact(tr('Peste prag'), over == null ? '—' : '$over %', detail: tr('din timp · prag {0}', [threshold])),
      ],
      sentence: switch (tremorComparison(stats?.deltaPercent, tr('săptămâna trecută'))) {
        final text? => sentence(text),
        null => null,
      },
    );
  }
}

/// Dozele de azi: inelul zilei, câte s-au luat și ce urmează. Doza de acum se bifează de aici.
class _DosesCard extends ConsumerWidget {
  const _DosesCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tr = translationsOf(context);
    final plan = ref.watch(todayPlanProvider) ?? const <PlanEntry>[];
    final doses = plan.where((e) => e.isDose).toList();
    if (doses.isEmpty) {
      final none = ref.watch(remindersDataProvider).value?.meds.isEmpty ?? true;
      return SummaryCard(
        name: tr(S.medications),
        tint: AppColors.healthCyan,
        value: none ? tr('Niciun medicament încă.') : tr('Azi nu mai ai nicio doză de luat.'),
        drawing: Icon(Symbols.pill_rounded, size: 64, fill: 1, color: AppColors.healthCyan),
        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const RemindersScreen())),
      );
    }
    int count(Set<PlanStatus> statuses) => doses.where((e) => statuses.contains(e.status)).length;
    final missed = count({PlanStatus.missed}), left = count({PlanStatus.due, PlanStatus.snoozed, PlanStatus.upcoming});
    final due = doses.where((e) => e.status == PlanStatus.due || e.status == PlanStatus.snoozed).firstOrNull;
    final next = doses.where((e) => e.status == PlanStatus.upcoming).firstOrNull;
    return SummaryCard(
      name: tr('Doze azi'),
      tint: AppColors.healthCyan,
      onTap: () => _openTopic(ref, SummaryTopic.doses),
      lines: [
        (
          AppColors.ok,
          tr('Luate: {0} din {1}', [
            count({PlanStatus.done}),
            doses.length,
          ]),
        ),
        if (missed > 0) (AppColors.bad, tr('Nebifate: {0}', [missed])),
        if (left > 0) (due == null ? AppColors.mutedDot : AppColors.accentIcon, tr('De luat: {0}', [left])),
      ],
      drawing: DayRing(size: _drawing, parts: planColors(doses)),
      sentence: due != null
          ? sentence('${latin(due.med!.title)}: ${tr('e ora acum')}')
          : next != null
          ? sentence(tr('Urmează la {0}: {1}', [next.time, latin(next.med!.title)]))
          : null,
      action: due == null ? null : GradientButton(label: tr('Am luat'), icon: Symbols.check_rounded, onPressed: () => takeDose(ref, due)),
    );
  }
}

/// Vocea: indicele ultimului test și media celor dinainte.
class _VoiceCard extends ConsumerWidget {
  const _VoiceCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tr = translationsOf(context);
    final results = ref.watch(recentTestsProvider).value?.voice ?? const [];
    final last = results.firstOrNull, usual = earlierAverage(results)?.round();
    final index = last?.value.round();
    return SummaryCard(
      name: tr('Voce'),
      tint: AppColors.healthIndigo,
      onTap: () => _openTopic(ref, SummaryTopic.voice),
      value: index == null ? tr('Încă nu ai un test vocal') : '$index · ${VoiceBand.of(index).label}',
      note: last == null ? null : Fmt.dayAndTime(last.startedAt),
      second: usual == null ? null : (tr('De obicei'), '$usual'),
      drawing: HeroRing(
        size: _drawing,
        fraction: (index ?? 0) / 100,
        value: index == null ? '–' : '$index',
        color: index == null ? AppColors.healthIndigo : VoiceBand.of(index).severity.dot,
      ),
    );
  }
}

/// Tapping-ul: viteza ultimului test, lângă cele dinainte.
class _TappingCard extends ConsumerWidget {
  const _TappingCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tr = translationsOf(context);
    final results = ref.watch(recentTestsProvider).value?.tapping ?? const [];
    final last = results.firstOrNull, usual = earlierAverage(results);
    return SummaryCard(
      name: tr('Tapping'),
      tint: AppColors.healthTeal,
      onTap: () => _openTopic(ref, SummaryTopic.tapping),
      value: last == null ? tr('Încă nu ai un test de tapping') : tr('{0} atingeri/s', [Fmt.decimal(last.value)]),
      note: last == null ? null : Fmt.dayAndTime(last.startedAt),
      second: usual == null ? null : (tr('De obicei'), tr('{0} atingeri/s', [Fmt.decimal(usual)])),
      drawing: last == null
          ? Icon(Symbols.touch_app_rounded, size: 64, fill: 1, color: AppColors.healthTeal)
          : MiniBars(values: [for (final r in results.take(7).toList().reversed) r.value], color: AppColors.healthTeal, height: 62),
    );
  }
}
