import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../l10n/messages.dart';
import '../../app.dart';
import '../../core/format.dart';
import '../../core/strings.dart';
import '../../core/tests.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/db/models.dart';
import '../../data/motor_state.dart';
import '../../services/ai_progress_report.dart';
import '../../services/history_stats.dart';
import '../../services/report_service.dart';
import '../../state/providers.dart';
import '../../state/reminder_providers.dart';
import '../../data/medications.dart';
import '../../ui/ui.dart';
import 'charts.dart';
import 'session_detail_screen.dart';

/// Tot ce arată Istoricul pentru o perioadă.
class HistoryData {
  const HistoryData({required this.stats, required this.sessions, required this.tapping, required this.insights, this.adherence});
  final PeriodStats stats;
  final List<SessionRecord> sessions;

  /// Rezultatele tapping-ului cu mănușa, cele mai vechi primele (ultimele 8).
  final List<double> tapping;
  final List<String> insights;
  final int? adherence;
}

/// Dozele unei perioade: orele cu doze luate (semne pe grafic), aderența și efectul după doză.
typedef DoseInfo = ({Set<int> doseHours, int? adherence, String? insight});
final doseInfoProvider = FutureProvider.autoDispose.family<DoseInfo, (DateTime, DateTime)>((ref, range) async {
  ref.watch(medsVersionProvider);
  final repo = ref.watch(medicationRepositoryProvider);
  final db = ref.watch(databaseProvider);
  final demo = ref.watch(settingsProvider.select((s) => s.demoMode));
  final (from, to) = range;
  final now = DateTime.now();
  final meds = await repo.medications();
  if (meds.isEmpty) return (doseHours: <int>{}, adherence: null, insight: null);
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
    insights: [?morningEveningInsight(month), ?dose.insight],
    adherence: dose.adherence,
  );
});

class HistoryScreen extends ConsumerStatefulWidget {
  const HistoryScreen({super.key});

  @override
  ConsumerState<HistoryScreen> createState() => _HistoryScreenState();
}

/// Istoricul încape pe un singur ecran: perioada, cardul cu media și graficul, o observație,
/// apoi atâtea sesiuni recente câte mai încap; toate sesiunile perioadei se deschid separat.
class _HistoryScreenState extends ConsumerState<HistoryScreen> {
  Period _period = Period.week;
  int _offset = 0;

  Future<void> _openRadar(HistoryData d) async {
    final db = ref.read(databaseProvider);
    final demo = ref.read(settingsProvider).demoMode;
    final taps = await db.resultsOf(TestKind.tappingGlove.id, simulated: demo, limit: 2);
    final spirals = await db.resultsOf(TestKind.spiral.id, simulated: demo, limit: 2);
    final voices = await db.resultsOf(TestKind.voice.id, simulated: demo, limit: 2);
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

    final mean = d.stats.mean;
    final delta = d.stats.deltaPercent;
    double? prevMean;
    if (mean != null && delta != null && delta > -100) {
      prevMean = (mean / (1 + delta / 100.0)).clamp(0.0, 100.0);
    }

    final profile = MultimodalProfile.patient(
      tremorAvg: mean,
      previousTremorAvg: prevMean,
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
              Text(tr('Profil motor multimodal'), style: Theme.of(c).textTheme.titleLarge),
              const SizedBox(height: 4),
              Text(
                tr('Combină tremorul din mănușă, dexteritatea degetelor, spirala și vocea AI.'),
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
    final meds = await ref.read(medicationRepositoryProvider).medications();
    final threshold = ref.read(settingsProvider).alertThreshold;
    final motorSummary = MotorStateStore.summarize(
      ref.read(motorStateProvider),
      from: d.stats.range.start,
      to: d.stats.range.end,
    );
    final aiReport = d.sessions.isEmpty
        ? null
        : AiProgressReportGenerator.generate(
            AiSessionContext(
              threshold: threshold,
              session: d.sessions.first,
              previousSessions: d.sessions.skip(1).take(7).toList(),
              simulated: ref.read(settingsProvider).demoMode,
              adherencePercent: d.adherence,
              motorSummary: motorSummary,
            ),
          );
    try {
      await ReportService.share([
        PeriodReport(
          patient: user?.name ?? tr('Pacient'),
          details: user?.details ?? '',
          stats: d.stats,
          sessions: d.sessions,
          tappingRate: d.tapping.isEmpty ? null : d.tapping.last,
          adherence: d.adherence,
          medications: [for (final m in meds) '${m.title} · ${m.doseShort} · ${m.times.join(', ')}'],
          motorSummary: motorSummary,
          aiReport: aiReport,
        ),
      ], threshold: threshold);
    } catch (e) {
      showMessage(tr('Nu am putut face raportul: {0}', [e]));
    }
  }

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    final data = ref.watch(historyDataProvider((_period, _offset)));
    final threshold = ref.watch(settingsProvider.select((s) => s.alertThreshold));
    final demo = ref.watch(settingsProvider.select((s) => s.demoMode));
    final range = rangeFor(_period, _offset, DateTime.now());
    final d = data.value;

    return RefreshIndicator(
      onRefresh: () => ref.refresh(historyProvider.future),
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(AppSizes.pagePadding, 10, AppSizes.pagePadding, 0),
            sliver: SliverList.list(
              children: [
                AppSegmented<Period>(
                  height: 52,
                  minSegmentHeight: 44,
                  options: [Choice(Period.day, tr(S.day)), Choice(Period.week, tr(S.week)), Choice(Period.month, tr('Lună'))],
                  selected: _period,
                  onChanged: (v) => setState(() {
                    _period = v;
                    _offset = 0;
                  }),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    _NavButton(
                      icon: Symbols.chevron_left_rounded,
                      label: tr('Perioada anterioară'),
                      onTap: () => setState(() => _offset++),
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
                          if (_offset > 0)
                            TextButton(
                              style: TextButton.styleFrom(
                                minimumSize: const Size(48, 24),
                                padding: const EdgeInsets.symmetric(horizontal: 8),
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                visualDensity: VisualDensity.compact,
                              ),
                              onPressed: () => setState(() => _offset = 0),
                              child: Text(tr('Înapoi la azi'), style: const TextStyle(fontSize: 14)),
                            ),
                        ],
                      ),
                    ),
                    _NavButton(
                      icon: Symbols.chevron_right_rounded,
                      label: tr('Perioada următoare'),
                      onTap: _offset == 0 ? null : () => setState(() => _offset--),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (demo) ...[SimulatedBanner(tr('Sesiuni simulate · mod demonstrativ')), const SizedBox(height: 8)],
                data.when(
                  loading: () => const Padding(
                    padding: EdgeInsets.all(40),
                    child: Center(child: CircularProgressIndicator()),
                  ),
                  error: (e, _) => EmptyState(
                    icon: Symbols.cloud_off_rounded,
                    text: tr('Istoricul nu s-a putut încărca. Încearcă din nou.'),
                    actionLabel: tr('Reîncarcă istoricul'),
                    onAction: () => ref.invalidate(historyDataProvider((_period, _offset))),
                  ),
                  data: (d) => Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _SummaryCard(
                        period: _period,
                        offset: _offset,
                        stats: d.stats,
                        threshold: threshold,
                        adherence: d.adherence,
                        tapping: d.tapping.isEmpty ? null : d.tapping.last,
                        onRadar: () => _openRadar(d),
                        onShare: () => _share(d),
                      ),
                      // Pe Lună, calendarul are nevoie de loc; observația (din ultimele 30 de zile) rămâne la Zi și Săptămână.
                      if (d.insights.isNotEmpty && _period != Period.month) ...[
                        const SizedBox(height: 8),
                        _InsightStrip(insights: d.insights),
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
              padding: const EdgeInsets.fromLTRB(AppSizes.pagePadding, 0, AppSizes.pagePadding, _bottomPad),
              sliver: _RecentSessions(sessions: d.sessions, period: _period, offset: _offset),
            ),
        ],
      ),
    );
  }

  static const _bottomPad = 12.0;
}

class _NavButton extends StatelessWidget {
  const _NavButton({required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return IconButton.outlined(
      tooltip: label,
      constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
      style: IconButton.styleFrom(
        side: BorderSide(color: AppColors.border),
        backgroundColor: AppColors.surface,
      ),
      onPressed: onTap,
      icon: Icon(icon, size: 26),
    );
  }
}

/// Cardul principal: inelul cu media, cuvântul și comparația spusă în cuvinte, graficul,
/// iar dedesubt câteva cifre scurte (peste prag, doze, zile cu teste, tapping).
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
    final largeText = MediaQuery.textScalerOf(context).scale(16) > 20;
    final title = switch (period) {
      Period.day => tr('Media zilei'),
      Period.week => tr('Media săptămânii'),
      Period.month => tr('Media lunii'),
    };
    final before = switch (period) {
      Period.day => offset == 0 ? tr('ieri') : tr('ziua dinainte'),
      Period.week => offset == 0 ? tr('săptămâna trecută') : tr('săptămâna dinainte'),
      Period.month => offset == 0 ? tr('luna trecută') : tr('luna dinainte'),
    };
    final delta = s.deltaPercent;
    final better = delta == null || delta == 0 ? null : delta < 0;
    final compareColor = better == null ? AppColors.textMuted : (better ? AppColors.okFg : AppColors.badFg);
    final compare = switch (delta) {
      null => mean == null ? null : tr('fără comparație'),
      0 => tr('La fel ca {0}', [before]),
      final v when v < 0 => tr('Cu {0} % mai bine decât {1}', [-v, before]),
      final v => tr('Cu {0} % mai rău decât {1}', [v, before]),
    };
    final headline = switch (severity) {
      null => tr('Fără date'),
      Severity.mild => tr('Tremor ușor'),
      Severity.moderate => tr('Tremor moderat'),
      Severity.strong => tr('Tremor puternic'),
    };
    final divider = Container(width: 1, height: 30, margin: const EdgeInsets.symmetric(horizontal: 6), color: AppColors.border);

    return AppCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              MediaQuery.withNoTextScaling(
                child: TremorRing(index: mean, threshold: threshold, size: largeText ? 84 : 64),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SectionLabel(title),
                    Text(
                      headline,
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        height: 1.2,
                        color: severity?.foreground ?? AppColors.textMuted,
                      ),
                    ),
                    if (compare != null)
                      Text.rich(
                        TextSpan(
                          children: [
                            if (better != null)
                              WidgetSpan(
                                alignment: PlaceholderAlignment.middle,
                                child: Icon(
                                  delta! < 0 ? Icons.arrow_downward_rounded : Icons.arrow_upward_rounded,
                                  size: 16,
                                  color: compareColor,
                                ),
                              ),
                            TextSpan(text: compare),
                          ],
                        ),
                        style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: compareColor),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 4),
              IconButton.outlined(
                tooltip: tr('Profil multimodal'),
                constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                style: IconButton.styleFrom(
                  side: BorderSide(color: AppColors.border),
                  foregroundColor: AppColors.accentDark,
                  padding: EdgeInsets.zero,
                ),
                onPressed: onRadar,
                icon: const Icon(Symbols.radar_rounded, size: 21),
              ),
              const SizedBox(width: 6),
              IconButton.outlined(
                tooltip: tr('Trimite raportul perioadei'),
                constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                style: IconButton.styleFrom(
                  side: BorderSide(color: AppColors.border),
                  foregroundColor: AppColors.accentDark,
                  padding: EdgeInsets.zero,
                ),
                onPressed: onShare,
                icon: const Icon(Symbols.download_rounded, size: 21),
              ),
            ],
          ),
          SizedBox(height: period == Period.month ? 6 : 2),
          if (period == Period.month)
            MonthHeatmap(cells: s.cells, leadingBlanks: s.leadingBlanks, cellAspectRatio: 1.25)
          else
            IndexBarChart(
              height: 128,
              bars: [for (final b in s.bars) BarDatum(b.label, b.value, highlight: b.highlight, dose: b.dose)],
              threshold: threshold,
              semanticsLabel: [
                for (final b in s.bars)
                  if (b.value != null) '${b.label.isEmpty ? '' : b.label}: ${b.value!.round()}',
              ].join(', '),
            ),
          if (period == Period.day && s.bars.any((b) => b.dose))
            Text(tr('pastilele de sub bare = doze luate'), style: TextStyle(fontSize: 13, color: AppColors.textMuted)),
          Divider(height: 15, color: AppColors.border),
          Row(
            children: [
              Expanded(
                child: _MiniStat(value: s.overThreshold == null ? '—' : '${s.overThreshold!.round()} %', label: tr('Peste prag')),
              ),
              if (adherence != null) ...[
                divider,
                Expanded(
                  child: _MiniStat(value: '$adherence %', label: tr('Doze luate')),
                ),
              ],
              divider,
              Expanded(
                child: period == Period.day
                    ? _MiniStat(value: '${s.sessions}', label: tr('Evaluări'))
                    : _MiniStat(value: tr('{0} din {1}', [s.testDays, s.range.days]), label: tr('Zile cu teste')),
              ),
              if (tapping != null) ...[
                divider,
                Expanded(
                  child: _MiniStat(value: '${Fmt.decimal(tapping!)}/s', label: tr('Tapping')),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

/// O cifră mică din josul cardului principal, cu eticheta sub ea.
class _MiniStat extends StatelessWidget {
  const _MiniStat({required this.value, required this.label});
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    return MergeSemantics(
      child: Column(
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, fontFeatures: tabular),
            ),
          ),
          Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: AppColors.textMuted, height: 1.2),
          ),
        ],
      ),
    );
  }
}

/// Prima observație, pe cel mult două rânduri; o atingere le deschide pe toate, cu nota că nu sunt sfaturi medicale.
class _InsightStrip extends StatelessWidget {
  const _InsightStrip({required this.insights});
  final List<String> insights;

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
              Text(tr('Observații'), style: Theme.of(c).textTheme.titleLarge),
              const SizedBox(height: 12),
              for (final i in insights)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Symbols.lightbulb_rounded, color: AppColors.accentDark),
                      const SizedBox(width: 10),
                      Expanded(child: Text(i, style: const TextStyle(fontSize: 17, height: 1.4))),
                    ],
                  ),
                ),
              Text(tr('Observații din datele tale, nu sfaturi medicale.'), style: TextStyle(fontSize: 14, color: AppColors.textMuted)),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surfaceRaised,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: AppColors.cardBorder),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _open(context),
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(12, 9, 6, 9),
          child: Row(
            children: [
              Icon(Symbols.lightbulb_rounded, size: 22, color: AppColors.accentDark),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  insights.first,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 15, height: 1.3),
                ),
              ),
              if (insights.length > 1)
                Container(
                  margin: const EdgeInsetsDirectional.only(start: 6),
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(color: AppColors.accentSoft, borderRadius: BorderRadius.circular(999)),
                  child: Text(
                    '+${insights.length - 1}',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AppColors.accentDark),
                  ),
                ),
              Icon(Symbols.chevron_right_rounded, color: AppColors.textMuted),
            ],
          ),
        ),
      ),
    );
  }
}

/// Ultimele sesiuni ale perioadei: câte încap în spațiul rămas pe ecran,
/// iar „Toate” deschide lista completă, grupată pe zile.
class _RecentSessions extends StatelessWidget {
  const _RecentSessions({required this.sessions, required this.period, required this.offset});

  final List<SessionRecord> sessions;
  final Period period;
  final int offset;

  static const _rowHeight = 60.0;
  static const _headerHeight = 42.0;

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    final largeText = MediaQuery.textScalerOf(context).scale(16) > 20;
    return SliverLayoutBuilder(
      builder: (context, constraints) {
        // Spațiul de sub card, calculat din înălțimea ecranului (nu din derulare), ca numărul să nu sară la tragere.
        final left = constraints.viewportMainAxisExtent - constraints.precedingScrollExtent - _HistoryScreenState._bottomPad;
        final fit = ((left - _headerHeight - 2) / (_rowHeight + 1)).floor();
        final shown = sessions.take(largeText ? 3 : fit.clamp(0, 8)).toList();
        return SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: _headerHeight - 4,
                child: Row(
                  children: [
                    Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: SectionLabel(tr(S.sessions))),
                    const Spacer(),
                    if (sessions.length > shown.length)
                      TextButton(
                        style: TextButton.styleFrom(
                          minimumSize: const Size(48, 40),
                          padding: const EdgeInsetsDirectional.only(start: 10, end: 2),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => SessionsScreen(period: period, offset: offset),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(tr('Toate ({0})', [sessions.length]), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                            const Icon(Symbols.chevron_right_rounded),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 4),
              if (sessions.isEmpty)
                _SessionCard(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                    child: Text(tr('Nicio sesiune în această perioadă.'), style: TextStyle(fontSize: 16, color: AppColors.textMuted)),
                  ),
                )
              else if (shown.isNotEmpty)
                _SessionCard(
                  child: Column(
                    children: [
                      for (var i = 0; i < shown.length; i++) ...[
                        if (i > 0) Divider(height: 1, indent: 68, color: AppColors.border),
                        _SessionRow(session: shown[i], showDay: period != Period.day, height: largeText ? null : _rowHeight),
                      ],
                    ],
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// Toate sesiunile perioadei, grupate pe zile (din „Toate” în Istoric).
class SessionsScreen extends ConsumerWidget {
  const SessionsScreen({super.key, required this.period, required this.offset});

  final Period period;
  final int offset;

  static String _dayLabel(DateTime day) {
    final today = DateUtils.dateOnly(DateTime.now());
    final month = Fmt.months[day.month - 1];
    if (day == today) return tr('Azi · {0} {1}', [day.day, month]);
    if (day == today.subtract(const Duration(days: 1))) return tr('Ieri · {0} {1}', [day.day, month]);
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
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(AppSizes.pagePadding, 16, AppSizes.pagePadding, 24),
          children: [
            BackHeader(title: tr(S.sessions), subtitle: rangeFor(period, offset, DateTime.now()).label),
            const SizedBox(height: 16),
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
                        if (i > 0) Divider(height: 1, indent: 68, color: AppColors.border),
                        _SessionRow(session: list[i], showDay: false),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 10),
              ],
          ],
        ),
      ),
    );
  }
}

/// Tapping-ul din teste, pe două rânduri: eticheta și diferența, apoi ultima valoare lângă evoluție.
class TappingCard extends StatelessWidget {
  const TappingCard({super.key, required this.rates});
  final List<double> rates;

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    final last = rates.last;
    final before = rates.sublist(0, rates.length - 1);
    final avg = before.reduce((a, b) => a + b) / before.length;
    final delta = avg == 0 ? 0 : ((last - avg) / avg * 100).round();
    return AppCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: SectionLabel(tr('Tapping cu mănușa'))),
              DeltaBadge(percent: delta, lowerIsBetter: false),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: Text(
                  tr('{0} atingeri/s', [Fmt.decimal(last)]),
                  style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, fontFeatures: tabular),
                ),
              ),
              const SizedBox(width: 12),
              // 6 atingeri/s = sus; graficul folosește aceeași scară 0–100 ca restul.
              SizedBox(
                width: 120,
                child: TrendChart(
                  values: [for (final r in rates) (r / 6 * 100).clamp(0, 100).toDouble()],
                  height: 36,
                  semanticsLabel: tr('Tapping în ultimele teste'),
                ),
              ),
            ],
          ),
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
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(20), boxShadow: AppShadows.card),
      child: Material(
        color: AppColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: AppColors.cardBorder),
        ),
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
    final tr = translationsOf(context);
    final s = session;
    final severity = Severity.fromIndex(s.avgIndex);
    final kind = switch (s.kind) {
      SessionKind.assessment => tr('Evaluare completă'),
      SessionKind.test => tr('Test'),
      SessionKind.free => tr('Înregistrare liberă'),
    };
    final single = height != null;
    final row = Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(12, 8, 8, 8),
      child: Row(
        children: [
          SizedBox.square(
            dimension: 44,
            child: DecoratedBox(
              decoration: BoxDecoration(color: severity.background, borderRadius: BorderRadius.circular(13)),
              child: Center(
                child: MediaQuery.withNoTextScaling(
                  child: Text(
                    '${s.avgIndex}',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: severity.foreground, fontFeatures: tabular),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  kind,
                  maxLines: single ? 1 : null,
                  overflow: single ? TextOverflow.ellipsis : null,
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, height: 1.2),
                ),
                Text(
                  [showDay ? Fmt.dayAndTime(s.startedAt) : Fmt.time(s.startedAt), Fmt.duration(s.duration), severity.label].join(' · '),
                  maxLines: single ? 1 : null,
                  overflow: single ? TextOverflow.ellipsis : null,
                  style: TextStyle(fontSize: 15, color: AppColors.textMuted, height: 1.25),
                ),
              ],
            ),
          ),
          if (!readOnly || onTap != null) Icon(Symbols.chevron_right_rounded, color: AppColors.textMuted, size: 26),
        ],
      ),
    );
    return InkWell(
      onTap: onTap ??
          (readOnly ? null : () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => SessionDetailScreen(sessionId: s.id)))),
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
