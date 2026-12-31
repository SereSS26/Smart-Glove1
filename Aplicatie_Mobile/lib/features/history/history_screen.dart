import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../l10n/messages.dart';
import '../../app.dart';
import '../../core/adaptive_row.dart';
import '../../core/fit_words.dart';
import '../../core/format.dart';
import '../../core/responsive.dart';
import '../../core/strings.dart';
import '../../core/tests.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/db/models.dart';
import '../../data/motor_state.dart';
import '../../services/ai_progress_report.dart';
import '../../services/dose_curve.dart';
import '../../services/history_stats.dart';
import '../../services/insight.dart';
import '../../services/report_service.dart';
import '../../state/motor_state_provider.dart';
import '../../state/providers.dart';
import '../../state/reminder_providers.dart';
import '../../data/clinic_repository.dart';
import '../../data/medications.dart';
import '../../services/voice/voice_analysis.dart';
import '../../services/voice/voice_measures.dart';
import '../../services/voice/voice_texts.dart';
import '../../ui/ui.dart';
import '../consultation/consultation_screen.dart';
import '../report_preview_screen.dart';
import '../tests/test_picker_screen.dart';
import '../tests/voice_details.dart';
import 'charts.dart';
import 'dose_curve_card.dart';
import 'session_detail_screen.dart';

/// Tot ce arată Istoricul pentru o perioadă.
class HistoryData {
  const HistoryData({
    required this.stats,
    required this.sessions,
    required this.tapping,
    required this.insights,
    required this.simulated,
    this.adherence,
    this.curve,
  });
  final PeriodStats stats;
  final List<SessionRecord> sessions;

  /// Rezultatele tapping-ului cu mănușa, cele mai vechi primele (ultimele 8).
  final List<double> tapping;
  final List<Insight> insights;
  final int? adherence;

  /// Efectul dozei; null = niciun medicament în listă.
  final DoseCurve? curve;

  /// Mănușa e în modul demonstrativ. Testele făcute cu telefonul sunt adevărate, deci singure nu cer eticheta.
  final bool simulated;
}

/// Dozele unei perioade: orele cu doze luate (semne pe grafic), aderența și efectul după doză.
typedef DoseInfo = ({Set<int> doseHours, int? adherence, Insight? insight, DoseCurve? curve});
final doseInfoProvider = FutureProvider.autoDispose.family<DoseInfo, (DateTime, DateTime)>((ref, range) async {
  ref.watch(medsVersionProvider);
  final repo = ref.watch(medicationRepositoryProvider);
  final db = ref.watch(databaseProvider);
  final demo = ref.watch(settingsProvider.select((s) => s.demoMode));
  final (from, to) = range;
  final now = DateTime.now();
  final meds = await repo.medications();
  if (meds.isEmpty) return (doseHours: <int>{}, adherence: null, insight: null, curve: null);
  final intakes = await repo.intakesBetween(from, to);
  final monthAgo = now.subtract(const Duration(days: 30));
  final recent = await repo.intakesBetween(monthAgo, now);
  final samples = await db.samplesBetween(monthAgo, now, simulated: demo);
  return (
    doseHours: {
      for (final i in intakes)
        if (i.status == IntakeStatus.taken) (i.at ?? i.scheduledAt).hour,
    },
    adherence: adherence(meds: meds, intakes: intakes, from: from, to: to, now: now),
    insight: afterDoseInsight(samples, recent),
    curve: DoseCurve.of(samples: samples, intakes: recent, now: now),
  );
});

final historyDataProvider = FutureProvider.autoDispose.family<HistoryData, (Period, int)>((ref, key) async {
  final (period, offset) = key;
  final db = ref.watch(databaseProvider);
  final demo = ref.watch(settingsProvider.select((s) => s.demoMode));
  final threshold = ref.watch(settingsProvider.select((s) => s.alertThreshold));
  final sessions = await ref.watch(historyProvider.future);
  final now = DateTime.now();
  final range = rangeFor(period, offset, now);
  final prev = rangeFor(period, offset + 1, now);
  final samples = await db.samplesBetween(range.start, range.end, simulated: demo);
  final previous = await db.samplesBetween(prev.start, prev.end, simulated: demo);
  final dose = await ref.watch(doseInfoProvider((range.start, range.end)).future);
  final stats = computeStats(
    period: period,
    range: range,
    samples: samples,
    previous: previous,
    sessions: sessions,
    threshold: threshold,
    now: now,
    doseHours: dose.doseHours,
  );
  final taps = (await db.resultsOf(TestKind.tappingGlove.id, simulated: demo, limit: 8)).map((r) => r.value).toList().reversed.toList();
  final month = await db.samplesBetween(now.subtract(const Duration(days: 30)), now, simulated: demo);
  return HistoryData(
    stats: stats,
    sessions: sessions.where((s) => range.contains(s.startedAt)).toList(),
    tapping: taps,
    insights: [
      if (dose.curve case final curve? when curve.rise != null) Insight(curve.finding),
      ?morningEveningInsight(month),
      ?dose.insight,
    ],
    adherence: dose.adherence,
    curve: dose.curve,
    simulated: demo && (sessions.isEmpty || sessions.any((s) => s.simulated)),
  );
});

/// Perioada deschisă în Istoric și cu câte perioade în urmă; asistentul o poate deschide pe ziua de azi.
class HistoryView extends Notifier<(Period, int)> {
  @override
  (Period, int) build() {
    ref.watch(authProvider.select((user) => user?.id));
    return (Period.week, 0);
  }

  void show(Period period, [int offset = 0]) => state = (period, offset);
}

final historyViewProvider = NotifierProvider<HistoryView, (Period, int)>(HistoryView.new);

class HistoryScreen extends ConsumerStatefulWidget {
  const HistoryScreen({super.key});

  @override
  ConsumerState<HistoryScreen> createState() => _HistoryScreenState();
}

/// Istoricul încape pe un singur ecran: perioada, cardul cu media și graficul, o observație,
/// apoi atâtea sesiuni recente câte mai încap; toate sesiunile perioadei se deschid separat.
class _HistoryScreenState extends ConsumerState<HistoryScreen> {
  Future<void> _openRadar(HistoryData d) async {
    final db = ref.read(databaseProvider);
    final demo = ref.read(settingsProvider).demoMode;
    final taps = await db.resultsOf(TestKind.tappingGlove.id, simulated: demo, limit: 2);
    final spirals = await db.resultsOf(TestKind.spiral.id, simulated: demo, limit: 2);
    // Testele vocale vechi foloseau altă scară.
    final voices = (await db.resultsOf(
      TestKind.voice.id,
      simulated: demo,
      limit: 8,
    )).where((r) => VoiceAnalysis.isComparable(r.metrics)).toList();
    final samples = await db.samplesBetween(d.stats.range.start, d.stats.range.end, simulated: demo);
    final intakes = await ref.read(medicationRepositoryProvider).intakesBetween(d.stats.range.start, d.stats.range.end);
    final states = ref
        .read(motorStateProvider)
        .where((e) => !e.at.isBefore(d.stats.range.start) && e.at.isBefore(d.stats.range.end))
        .toList();
    final timeline = DailyCorrelationData.fromRecords(
      samples: samples,
      intakes: intakes,
      motorStates: states,
      threshold: ref.read(settingsProvider).alertThreshold,
    );

    final profile = MultimodalProfile.patient(
      tremorAvg: d.stats.mean,
      previousTremorAvg: d.stats.previousMean,
      tappingRate: taps.isEmpty ? null : taps.first.value,
      previousTappingRate: taps.length > 1 ? taps[1].value : null,
      spiralIndex: spirals.isEmpty ? null : spirals.first.value,
      previousSpiralIndex: spirals.length > 1 ? spirals[1].value : null,
      voiceIndex: voices.isEmpty ? null : voices.first.value,
      previousVoiceIndex: voices.length > 1 ? voices[1].value : null,
    );

    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(AppSizes.pagePadding, 0, AppSizes.pagePadding, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FitWords.text(tr('Profil motor multimodal'), style: Theme.of(c).textTheme.titleLarge),
              const SizedBox(height: 4),
              Text(
                tr('Combină tremorul din mănușă, dexteritatea degetelor, spirala și vocea.'),
                style: TextStyle(fontSize: 14, color: AppColors.textMuted),
              ),
              const SizedBox(height: 14),
              if (profile.hasAny)
                MultimodalRadarChart(profile: profile)
              else
                EmptyState(
                  icon: Symbols.radar_rounded,
                  text: tr('Fă câteva teste (tremor, tapping, spirală sau voce) ca să îți vezi profilul multimodal.'),
                ),
              if (timeline.hasData) ...[
                const SizedBox(height: 18),
                Divider(color: AppColors.divider),
                const SizedBox(height: 14),
                MedicationTimelineCard(data: timeline, embedded: true),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _share(HistoryData d) async {
    final user = ref.read(authProvider);
    final threshold = ref.read(settingsProvider).alertThreshold;
    final motorSummary = MotorStateSummary.of(ref.read(motorStateProvider), from: d.stats.range.start, to: d.stats.range.end);
    try {
      final last = d.sessions.firstOrNull;
      final background = last == null ? null : await sessionBackground(ref.read(databaseProvider), last);
      final aiReport = last == null
          ? null
          : AiProgressReportGenerator.generate(
              AiSessionContext(
                threshold: threshold,
                session: last,
                results: background!.results,
                previousSessions: background.previous,
                previousTestAverages: background.averages,
                simulated: last.simulated,
                adherencePercent: d.adherence,
                motorSummary: motorSummary,
              ),
            );
      final record = await localRecord(
        ref.read(databaseProvider),
        patient: ClinicPatient(id: user?.id ?? '', name: user?.name ?? tr('Pacient'), age: 0, diagnosis: user?.details ?? ''),
        from: d.stats.range.start,
        to: d.stats.range.end,
        threshold: threshold,
        simulated: ref.read(settingsProvider).demoMode,
      );
      final report = PeriodReport(record: record, stats: d.stats, now: DateTime.now(), adherence: d.adherence, aiReport: aiReport);
      if (mounted) await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ReportPreviewScreen(report: report)));
    } catch (_) {
      showMessage(tr('Nu am putut face raportul. Încearcă din nou.'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    final (period, offset) = ref.watch(historyViewProvider);
    final show = ref.read(historyViewProvider.notifier).show;
    final data = ref.watch(historyDataProvider((period, offset)));
    final threshold = ref.watch(settingsProvider.select((s) => s.alertThreshold));
    final range = rangeFor(period, offset, DateTime.now());
    final d = data.value;

    return SafeArea(
      bottom: false,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final side = AppBreakpoints.page(constraints.maxWidth, maxWidth: 680).left;
          return RefreshIndicator(
            onRefresh: () => ref.refresh(historyProvider.future),
            child: CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(side, 8, side, 0),
                  sliver: SliverList.list(
                    children: [
                      AppSegmented<Period>(
                        height: 56,
                        minSegmentHeight: 48,
                        options: [Choice(Period.day, tr(S.day)), Choice(Period.week, tr(S.week)), Choice(Period.month, tr('Lună'))],
                        selected: period,
                        onChanged: show,
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          _NavButton(
                            icon: Symbols.chevron_left_rounded,
                            label: tr('Perioada anterioară'),
                            onTap: () => show(period, offset + 1),
                          ),
                          Expanded(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  range.label,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                                ),
                                if (offset > 0)
                                  TextButton(
                                    style: TextButton.styleFrom(
                                      minimumSize: const Size(48, 24),
                                      padding: const EdgeInsets.symmetric(horizontal: 8),
                                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                      visualDensity: VisualDensity.compact,
                                    ),
                                    onPressed: () => show(period),
                                    child: Text(tr('Înapoi la azi'), style: const TextStyle(fontSize: 15)),
                                  ),
                              ],
                            ),
                          ),
                          _NavButton(
                            icon: Symbols.chevron_right_rounded,
                            label: tr('Perioada următoare'),
                            onTap: offset == 0 ? null : () => show(period, offset - 1),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      if (d?.simulated ?? false) ...[SimulatedBanner(tr('Sesiuni simulate · mod demonstrativ')), const SizedBox(height: 8)],
                      data.when(
                        loading: () => const SkeletonCard(lines: 6),
                        error: (e, _) => EmptyState(
                          icon: Symbols.cloud_off_rounded,
                          text: tr('Istoricul nu s-a putut încărca. Încearcă din nou.'),
                          actionLabel: tr('Reîncarcă istoricul'),
                          onAction: () => ref.invalidate(historyDataProvider((period, offset))),
                        ),
                        data: (d) => Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _SummaryCard(
                              period: period,
                              offset: offset,
                              stats: d.stats,
                              threshold: threshold,
                              adherence: d.adherence,
                              tapping: d.tapping.isEmpty ? null : d.tapping.last,
                              onRadar: () => _openRadar(d),
                              onShare: () => _share(d),
                            ),
                            // Pe Lună, calendarul are nevoie de loc; observația (din ultimele 30 de zile) rămâne la Zi și Săptămână.
                            if (d.insights.isNotEmpty && period != Period.month) ...[
                              const SizedBox(height: 8),
                              _InsightStrip(insights: d.insights, curve: d.curve, trend: _trend(period, offset, d.stats)),
                            ],
                            const SizedBox(height: 14),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                if (d != null)
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(side, 0, side, _bottomPad(context)),
                    sliver: _RecentSessions(sessions: d.sessions, period: period, offset: offset),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  /// Sub ultimul rând rămâne loc pentru bara de file, care plutește.
  static double _bottomPad(BuildContext context) => MediaQuery.paddingOf(context).bottom + 12;
}

class _NavButton extends StatelessWidget {
  const _NavButton({required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: label,
      constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
      style: IconButton.styleFrom(side: hairline(), backgroundColor: AppColors.surface, foregroundColor: AppColors.text),
      onPressed: onTap,
      icon: Icon(icon, size: 26),
    );
  }
}

String _periodTitle(Period period) => switch (period) {
  Period.day => tr('Media zilei'),
  Period.week => tr('Media săptămânii'),
  Period.month => tr('Media lunii'),
};

/// Perioada dinainte, așa cum intră în propoziția „mai bine decât …”.
String _periodBefore(Period period, int offset) => switch (period) {
  Period.day => offset == 0 ? tr('ieri') : tr('ziua dinainte'),
  Period.week => offset == 0 ? tr('săptămâna trecută') : tr('săptămâna dinainte'),
  Period.month => offset == 0 ? tr('luna trecută') : tr('luna dinainte'),
};

/// Cardul principal: media, treapta și comparația spusă în cuvinte, graficul, iar dedesubt câteva cifre scurte
/// (peste prag, doze, zile cu teste, tapping).
class _SummaryCard extends StatelessWidget {
  const _SummaryCard({
    required this.period,
    required this.offset,
    required this.stats,
    required this.threshold,
    required this.adherence,
    required this.tapping,
    required this.onRadar,
    required this.onShare,
  });

  final Period period;
  final int offset;
  final PeriodStats stats;
  final int threshold;
  final int? adherence;
  final double? tapping;
  final VoidCallback onRadar;
  final VoidCallback onShare;

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    final s = stats;
    final mean = s.mean?.round();
    final severity = mean == null ? null : Severity.fromIndex(mean);
    final title = _periodTitle(period);
    final before = _periodBefore(period, offset);
    final delta = s.deltaPercent;
    final better = delta == null || delta == 0 ? null : delta < 0;
    final compareColor = better == null ? AppColors.textMuted : (better ? AppColors.okFg : AppColors.badFg);
    final compare = mean == null ? null : tremorComparison(delta, before) ?? tr('fără comparație');
    return AppCard(
      padding: const EdgeInsets.fromLTRB(16, 12, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AdaptiveRow(
            minChildWidth: 180,
            spacing: 4,
            side: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _CardButton(icon: Symbols.radar_rounded, label: tr('Profil multimodal'), onPressed: onRadar),
                const SizedBox(width: 6),
                _CardButton(icon: Symbols.ios_share_rounded, label: tr('Trimite raportul perioadei'), onPressed: onShare),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Symbols.ecg_heart_rounded, size: 20, fill: 1, color: AppColors.healthRedFg),
                    const SizedBox(width: 6),
                    Flexible(
                      child: FitWords.text(
                        title,
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.healthRedFg),
                      ),
                    ),
                  ],
                ),
                Semantics(
                  label: mean == null
                      ? tr('Indice de tremor: fără date')
                      : tr('Indice de tremor {0} din 100; pragul tău este {1}', [mean, threshold]),
                  excludeSemantics: true,
                  child: Wrap(
                    spacing: 10,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        mean == null ? '—' : '$mean',
                        style: const TextStyle(
                          fontSize: 36,
                          height: 1.15,
                          letterSpacing: -1,
                          fontWeight: FontWeight.w800,
                          fontFeatures: tabular,
                        ),
                      ),
                      FitWords.text(
                        severity?.headline ?? tr('Fără date'),
                        style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: severity?.foreground ?? AppColors.textMuted),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (compare != null)
            Row(
              children: [
                if (better != null) ...[
                  Icon(better ? Icons.arrow_downward_rounded : Icons.arrow_upward_rounded, size: 18, color: compareColor),
                  const SizedBox(width: 4),
                ],
                Expanded(
                  child: FitWords.text(
                    compare,
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: compareColor),
                  ),
                ),
              ],
            ),
          SizedBox(height: period == Period.month ? 8 : 4),
          if (period == Period.month)
            MonthHeatmap(cells: s.cells, leadingBlanks: s.leadingBlanks, cellAspectRatio: 1.25)
          else
            IndexBarChart(
              height: 144,
              bars: [for (final b in s.bars) BarDatum(b.label, b.value, highlight: b.highlight, dose: b.dose, detail: b.detail)],
              threshold: threshold,
              semanticsLabel: [
                for (final b in s.bars)
                  if (b.value != null) '${b.detail ?? b.label}: ${b.value!.round()}',
              ].join(', '),
            ),
          if (period == Period.day && s.bars.any((b) => b.dose))
            Text(tr('pastilele de sub bare = doze luate'), style: TextStyle(fontSize: 14, color: AppColors.textMuted)),
          const Divider(height: 17),
          _MiniStats([
            (value: s.overThreshold == null ? '—' : '${s.overThreshold!.round()} %', label: tr('Peste prag'), color: AppColors.healthRedFg),
            if (adherence != null) (value: '$adherence %', label: tr('Doze luate'), color: AppColors.accentDark),
            if (period == Period.day)
              (value: '${s.sessions}', label: tr('Evaluări'), color: AppColors.healthPurpleFg)
            else
              (value: tr('{0} din {1}', [s.testDays, s.range.days]), label: tr('Zile cu teste'), color: AppColors.healthPurpleFg),
            if (tapping != null) (value: ltr('${Fmt.decimal(tapping!)}/s'), label: tr('Tapping'), color: AppColors.healthTealFg),
          ]),
        ],
      ),
    );
  }
}

/// Buton rotund din antetul cardului principal.
class _CardButton extends StatelessWidget {
  const _CardButton({required this.icon, required this.label, required this.onPressed});

  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: label,
    constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
    style: IconButton.styleFrom(backgroundColor: AppColors.accentSoft, foregroundColor: AppColors.accentDark, padding: EdgeInsets.zero),
    onPressed: onPressed,
    icon: Icon(icon, size: 23),
  );
}

/// Cifrele din josul cardului: pe un rând; cu text mare, câte două pe rând.
class _MiniStats extends StatelessWidget {
  const _MiniStats(this.stats);
  final List<({String value, String label, Color color})> stats;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final perRow = AdaptiveRow.columns(context, constraints.maxWidth, 74) >= stats.length ? stats.length : 2;
        return Column(
          children: [
            for (var start = 0; start < stats.length; start += perRow) ...[
              if (start > 0) const SizedBox(height: 10),
              Row(
                // Cifrele stau la aceeași linie și când un nume trece pe două rânduri.
                crossAxisAlignment: CrossAxisAlignment.end,
                spacing: 10,
                children: [
                  for (final stat in stats.skip(start).take(perRow))
                    Expanded(
                      child: MergeSemantics(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            FitWords.text(
                              stat.label,
                              style: TextStyle(fontSize: 14, height: 1.2, fontWeight: FontWeight.w700, color: stat.color),
                            ),
                            const SizedBox(height: 1),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                stat.value,
                                style: const TextStyle(fontSize: 19, height: 1.2, fontWeight: FontWeight.w800, fontFeatures: tabular),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ],
        );
      },
    );
  }
}

/// „Cu 7 % mai bine decât săptămâna trecută”, cu cele două medii.
Insight? _trend(Period period, int offset, PeriodStats stats) {
  final before = _periodBefore(period, offset), previous = stats.previousMean, mean = stats.mean;
  final text = tremorComparison(stats.deltaPercent, before);
  if (text == null || previous == null || mean == null) return null;
  return Insight(
    text,
    reference: ('${before.characters.first.toUpperCase()}${before.characters.skip(1)}', previous),
    value: (_periodTitle(period), mean),
  );
}

/// Prima observație; o atingere le deschide pe toate, cu nota că nu sunt sfaturi medicale.
class _InsightStrip extends StatelessWidget {
  const _InsightStrip({required this.insights, required this.curve, required this.trend});
  final List<Insight> insights;
  final DoseCurve? curve;

  /// Perioada aceasta față de cea dinainte; propoziția e deja pe cardul principal, deci apare doar în listă.
  final Insight? trend;

  void _open(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(AppSizes.pagePadding, 0, AppSizes.pagePadding, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FitWords.text(tr('Observații'), style: Theme.of(c).textTheme.titleLarge),
              const SizedBox(height: 12),
              for (final i in [?trend, ...insights]) Padding(padding: const EdgeInsets.only(bottom: 18), child: InsightRow(i)),
              if (curve case final curve? when curve.hasChart) ...[
                Divider(color: AppColors.divider),
                const SizedBox(height: 10),
                DoseCurveCard(curve: curve, embedded: true),
                const SizedBox(height: 12),
              ],
              Text(tr('Observații din datele tale, nu sfaturi medicale.'), style: TextStyle(fontSize: 15, color: AppColors.textMuted)),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surface,
      shape: smooth(AppSizes.radius, side: hairline()),
      clipBehavior: Clip.antiAlias,
      // Pentru cititorul de ecran e un buton, nu o continuare a graficului de deasupra.
      child: Semantics(
        container: true,
        button: true,
        child: InkWell(
          onTap: () => _open(context),
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(12, 9, 6, 9),
            child: Row(
              children: [
                Icon(Symbols.lightbulb_rounded, size: 24, fill: 1, color: AppColors.mod),
                const SizedBox(width: 10),
                Expanded(child: FitWords.text(insights.first.text, style: const TextStyle(fontSize: 15, height: 1.3))),
                if (insights.length > 1)
                  Container(
                    margin: const EdgeInsetsDirectional.only(start: 6),
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: ShapeDecoration(color: AppColors.accentSoft, shape: const StadiumBorder()),
                    child: Text(
                      '+${insights.length - 1}',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AppColors.accentDark),
                    ),
                  ),
                Icon(Icons.chevron_right_rounded, size: 26, color: AppColors.mutedDot),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Ultimele sesiuni ale perioadei: câte încap în spațiul rămas pe ecran. Sub ele, lista completă, grupată pe zile,
/// și pagina pentru consultație.
class _RecentSessions extends StatelessWidget {
  const _RecentSessions({required this.sessions, required this.period, required this.offset});

  final List<SessionRecord> sessions;
  final Period period;
  final int offset;

  static const _rowHeight = 60.0;
  static const _headerHeight = 34.0;
  static const _footerHeight = AppSizes.touchTarget;

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    final largeText = MediaQuery.textScalerOf(context).scale(16) > 20;
    return SliverLayoutBuilder(
      builder: (context, constraints) {
        // Spațiul de sub card, calculat din înălțimea ecranului (nu din derulare), ca numărul să nu sară la tragere.
        final left = constraints.viewportMainAxisExtent - constraints.precedingScrollExtent - _HistoryScreenState._bottomPad(context);
        final fit = ((left - _headerHeight - 10 - _footerHeight) / (_rowHeight + 1)).floor().clamp(0, 8);
        final shown = sessions.take(largeText ? 3 : fit).toList();
        void open(Widget screen) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));
        return SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (sessions.isEmpty || shown.isNotEmpty)
                SizedBox(
                  height: _headerHeight,
                  child: Row(
                    children: [Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: SectionLabel(tr(S.sessions)))],
                  ),
                ),
              if (sessions.isEmpty)
                AppCard(
                  padding: const EdgeInsets.all(14),
                  child: FitWords.text(
                    tr('Nicio sesiune în această perioadă.'),
                    style: TextStyle(fontSize: 17, color: AppColors.textMuted),
                  ),
                )
              else if (shown.isNotEmpty)
                _SessionCard(
                  child: Column(
                    children: [
                      for (var i = 0; i < shown.length; i++) ...[
                        if (i > 0) const Divider(indent: 68),
                        _SessionRow(session: shown[i], showDay: period != Period.day, height: largeText ? null : _rowHeight),
                      ],
                    ],
                  ),
                ),
              if (sessions.isEmpty || shown.isNotEmpty) const SizedBox(height: 8),
              Flex(
                direction: _cramped(context) ? Axis.vertical : Axis.horizontal,
                crossAxisAlignment: _cramped(context) ? CrossAxisAlignment.stretch : CrossAxisAlignment.center,
                spacing: 8,
                children: [
                  for (final button in [
                    _FooterButton(
                      icon: Symbols.stethoscope_rounded,
                      label: tr('Consultația'),
                      onPressed: () => open(const ConsultationScreen()),
                    ),
                    if (sessions.isEmpty && offset == 0)
                      _FooterButton(
                        icon: Symbols.play_arrow_rounded,
                        label: tr('Fă un test'),
                        onPressed: () => open(const TestPickerScreen()),
                      ),
                    if (sessions.length > shown.length)
                      _FooterButton(
                        icon: Symbols.list_rounded,
                        label: tr('Sesiuni ({0})', [sessions.length]),
                        onPressed: () => open(SessionsScreen(period: period, offset: offset)),
                      ),
                  ])
                    _cramped(context) ? button : Expanded(child: button),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Text mare sau ecran foarte îngust: butoanele se așază unul sub altul, iar textele nu se taie.
bool _cramped(BuildContext context) => MediaQuery.textScalerOf(context).scale(16) > 20 || MediaQuery.sizeOf(context).width < 350;

/// Butoanele din josul Istoricului.
class _FooterButton extends StatelessWidget {
  const _FooterButton({required this.icon, required this.label, required this.onPressed});

  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => FilledButton.tonalIcon(
    style: FilledButton.styleFrom(
      minimumSize: const Size.fromHeight(_RecentSessions._footerHeight),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      backgroundColor: AppColors.accentSoft,
      foregroundColor: AppColors.accentDark,
    ),
    onPressed: onPressed,
    icon: Icon(icon, size: 24),
    label: FitWords.text(
      label,
      textAlign: TextAlign.center,
      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
    ),
  );
}

/// Toate sesiunile perioadei, grupate pe zile (din „Toate” în Istoric).
class SessionsScreen extends ConsumerWidget {
  const SessionsScreen({super.key, required this.period, required this.offset});

  final Period period;
  final int offset;

  static String _dayLabel(DateTime day) {
    final today = DateUtils.dateOnly(DateTime.now());
    if (day == today) return tr('Azi · {0}', [Fmt.dayMonth(day)]);
    if (day == today.subtract(const Duration(days: 1))) return tr('Ieri · {0}', [Fmt.dayMonth(day)]);
    final s = Fmt.weekdayDate(day);
    return s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tr = translationsOf(context);
    final sessions = ref.watch(historyDataProvider((period, offset))).value?.sessions ?? const <SessionRecord>[];
    // Cele mai noi primele; le grupăm pe zile, păstrând ordinea.
    final days = <DateTime, List<SessionRecord>>{};
    for (final x in sessions) {
      days.putIfAbsent(DateUtils.dateOnly(x.startedAt), () => []).add(x);
    }
    return Scaffold(
      body: AppPage(
        title: tr(S.sessions),
        subtitle: rangeFor(period, offset, DateTime.now()).label,
        children: [
          if (days.isEmpty)
            EmptyState(icon: Symbols.insights_rounded, text: tr('Nicio sesiune în această perioadă.'))
          else
            for (final MapEntry(key: day, value: list) in days.entries) ...[
              if (period != Period.day)
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 4, 4, 6),
                  child: Text(
                    _dayLabel(day),
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.textMuted),
                  ),
                ),
              _SessionCard(
                child: Column(
                  children: [
                    for (var i = 0; i < list.length; i++) ...[
                      if (i > 0) const Divider(indent: 68),
                      _SessionRow(session: list[i], showDay: false),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 10),
            ],
        ],
      ),
    );
  }
}

class _SessionCard extends StatelessWidget {
  const _SessionCard({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: ShapeDecoration(shape: smooth(AppSizes.radius), shadows: AppShadows.card),
      child: Material(
        color: AppColors.surface,
        shape: smooth(AppSizes.radius, side: hairline()),
        clipBehavior: Clip.antiAlias,
        child: child,
      ),
    );
  }
}

/// O sesiune pe un rând: indicele într-un pătrat colorat după severitate, tipul și „ora · durata · severitatea”.
/// Cu [height], rândul are înălțime fixă (textul pe câte un singur rând), ca Istoricul să știe câte încap.
class _SessionRow extends StatelessWidget {
  const _SessionRow({required this.session, required this.showDay, this.readOnly = false, this.height, this.onTap});

  final SessionRecord session;
  final bool showDay;
  final bool readOnly;
  final double? height;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    translationsOf(context); // Se redesenează la schimbarea limbii.
    final s = session;
    final voice = s.test == TestKind.voice ? VoiceBand.of(s.avgIndex) : null;
    final severity = voice?.severity ?? Severity.fromIndex(s.avgIndex);
    final single = height != null;
    final row = Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(12, 8, 8, 8),
      child: Row(
        children: [
          SizedBox.square(
            dimension: 44,
            child: DecoratedBox(
              decoration: ShapeDecoration(color: s.hasIndex ? severity.background : AppColors.healthTealSoft, shape: smooth(14)),
              child: Center(
                child: s.hasIndex
                    ? MediaQuery.withNoTextScaling(
                        child: Text(
                          '${s.avgIndex}',
                          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: severity.foreground, fontFeatures: tabular),
                        ),
                      )
                    : Icon(Symbols.touch_app_rounded, size: 24, fill: 1, color: AppColors.healthTealFg),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FitWords(
                  child: Text(
                    s.title,
                    maxLines: single ? 1 : null,
                    overflow: single ? TextOverflow.ellipsis : null,
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, height: 1.2),
                  ),
                ),
                Text(
                  [
                    showDay ? Fmt.dayAndTime(s.startedAt) : Fmt.time(s.startedAt),
                    Fmt.duration(s.duration),
                    if (s.hasIndex) voice?.label ?? severity.label,
                  ].join(' · '),
                  maxLines: single ? 1 : null,
                  overflow: single ? TextOverflow.ellipsis : null,
                  style: TextStyle(fontSize: 15, color: AppColors.textMuted, height: 1.25),
                ),
              ],
            ),
          ),
          if (!readOnly || onTap != null) Icon(Icons.chevron_right_rounded, color: AppColors.mutedDot, size: 26),
        ],
      ),
    );
    return InkWell(
      onTap:
          onTap ??
          (readOnly
              ? null
              : () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => SessionDetailScreen(sessionId: s.id)))),
      child: single ? SizedBox(height: height, child: row) : ConstrainedBox(constraints: const BoxConstraints(minHeight: 60), child: row),
    );
  }
}

/// O sesiune ca un card separat, cu ziua inclusă (lista medicului); [readOnly] = fără detaliu local.
class SessionTile extends StatelessWidget {
  const SessionTile({super.key, required this.session, this.readOnly = false, this.onTap});

  final SessionRecord session;
  final bool readOnly;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return _SessionCard(
      child: _SessionRow(session: session, showDay: true, readOnly: readOnly, onTap: onTap),
    );
  }
}
