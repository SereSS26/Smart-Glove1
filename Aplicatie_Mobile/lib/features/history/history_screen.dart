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
import '../../core/tap_pause.dart';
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
    required this.insights,
    required this.simulated,
    this.tapping,
    this.adherence,
    this.curve,
  });
  final PeriodStats stats;
  final List<SessionRecord> sessions;

  /// Ultimul test de tapping din perioadă, în atingeri pe secundă: cu mănușa sau pe ecran, care a fost făcut mai târziu.
  final double? tapping;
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
  final taps = await db.tappingResults(simulated: demo, from: range.start, to: range.end, limit: 1);
  final month = await db.samplesBetween(now.subtract(const Duration(days: 30)), now, simulated: demo);
  return HistoryData(
    stats: stats,
    sessions: sessions.where((s) => range.contains(s.startedAt)).toList(),
    tapping: taps.firstOrNull?.value,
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

/// Istoricul: perioada, media ei cu graficul pe zile, câteva cifre, ce se observă din date și ultimele sesiuni.
class _HistoryScreenState extends ConsumerState<HistoryScreen> {
  final _once = OneAtATime();

  Future<void> _openRadar(HistoryData d) async {
    final db = ref.read(databaseProvider);
    final demo = ref.read(settingsProvider).demoMode;
    final taps = await db.tappingResults(simulated: demo, limit: 2);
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
    await showAppSheet<void>(
      context,
      (_) => AppSheet(
        title: tr('Profil motor multimodal'),
        subtitle: tr('Combină tremorul din mănușă, dexteritatea degetelor, spirala și vocea.'),
        children: [
          AppCard(
            child: profile.hasAny
                ? MultimodalRadarChart(profile: profile)
                : EmptyState(
                    icon: Symbols.radar_rounded,
                    text: tr('Fă câteva teste (tremor, tapping, spirală sau voce) ca să îți vezi profilul multimodal.'),
                  ),
          ),
          if (timeline.hasData) ...[const SizedBox(height: 12), MedicationTimelineCard(data: timeline)],
        ],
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
    final d = data.value;

    return AppPage(
      title: tr(S.tabHistory),
      showBack: false,
      maxWidth: 960,
      bottom: 28,
      onRefresh: () => ref.refresh(historyProvider.future),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          RoundIconButton(
            icon: Symbols.radar_rounded,
            label: tr('Profil multimodal'),
            onPressed: d == null ? null : () => _once(() => _openRadar(d)),
          ),
          RoundIconButton(
            icon: Symbols.ios_share_rounded,
            label: tr('Trimite raportul perioadei'),
            onPressed: d == null ? null : () => _once(() => _share(d)),
          ),
        ],
      ),
      children: [
        AppSegmented<Period>(
          options: [Choice(Period.day, tr(S.day)), Choice(Period.week, tr(S.week)), Choice(Period.month, tr('Lună'))],
          selected: period,
          onChanged: show,
        ),
        if (d?.simulated ?? false) ...[const SizedBox(height: 8), SimulatedBanner(tr('Sesiuni simulate · mod demonstrativ'))],
        const SizedBox(height: 16),
        data.when(
          loading: () => const SkeletonCard(lines: 6),
          error: (e, _) => EmptyState(
            icon: Symbols.cloud_off_rounded,
            text: tr('Istoricul nu s-a putut încărca. Încearcă din nou.'),
            actionLabel: tr('Reîncarcă istoricul'),
            onAction: () => ref.invalidate(historyDataProvider((period, offset))),
          ),
          data: (d) => TwoColumns(
            from: 760,
            spacing: 30,
            runSpacing: 28,
            first: _Period(
              period: period,
              offset: offset,
              stats: d.stats,
              threshold: ref.watch(settingsProvider.select((s) => s.alertThreshold)),
              adherence: d.adherence,
              tapping: d.tapping,
              onMove: (offset) => show(period, offset),
            ),
            second: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (d.insights.isNotEmpty) ...[
                  _Insights(insights: d.insights, curve: d.curve, trend: _trend(period, offset, d.stats)),
                  const SizedBox(height: 28),
                ],
                _RecentSessions(sessions: d.sessions, period: period, offset: offset),
              ],
            ),
          ),
        ),
      ],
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

/// Perioada: media mare, comparația spusă în cuvinte, graficul și câteva cifre scurte (peste prag, doze, teste, tapping).
class _Period extends StatelessWidget {
  const _Period({
    required this.period,
    required this.offset,
    required this.stats,
    required this.threshold,
    required this.adherence,
    required this.tapping,
    required this.onMove,
  });

  final Period period;
  final int offset;
  final PeriodStats stats;
  final int threshold;
  final int? adherence;
  final double? tapping;

  /// Mută la altă perioadă: cu câte în urmă.
  final ValueChanged<int> onMove;

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    final s = stats;
    final mean = s.mean?.round();
    final delta = s.deltaPercent;
    final better = delta == null || delta == 0 ? null : delta < 0;
    final compareColor = better == null ? AppColors.textMuted : (better ? AppColors.okFg : AppColors.badFg);
    final compare = mean == null ? null : tremorComparison(delta, _periodBefore(period, offset)) ?? tr('fără comparație');
    final header = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AdaptiveRow(
          minChildWidth: 190,
          spacing: 4,
          side: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              RoundIconButton(
                size: 42,
                icon: Symbols.chevron_left_rounded,
                label: tr('Perioada anterioară'),
                onPressed: () => onMove(offset + 1),
              ),
              RoundIconButton(
                size: 42,
                icon: Symbols.chevron_right_rounded,
                label: tr('Perioada următoare'),
                onPressed: offset == 0 ? null : () => onMove(offset - 1),
              ),
            ],
          ),
          child: _average(tr, mean),
        ),
        if (offset > 0)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              style: TextButton.styleFrom(padding: EdgeInsets.zero, minimumSize: const Size(AppSizes.touchTarget, 48)),
              onPressed: () => onMove(0),
              child: Text(tr('Înapoi la azi')),
            ),
          ),
        if (compare != null) ...[
          const SizedBox(height: 8),
          Row(
            children: [
              if (better != null) ...[
                Icon(better ? Icons.arrow_downward_rounded : Icons.arrow_upward_rounded, size: 18, color: compareColor),
                const SizedBox(width: 4),
              ],
              Expanded(
                child: FitWords.text(
                  compare,
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: compareColor),
                ),
              ),
            ],
          ),
        ],
        const SizedBox(height: 14),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (period == Period.month) ...[
          header,
          MonthHeatmap(cells: s.cells, leadingBlanks: s.leadingBlanks, cellAspectRatio: 1.15),
        ] else
          ChartWithHeader(
            key: ValueKey((period, offset)),
            header: header,
            chart: (onRead) => IndexBarChart(
              height: 236,
              ground: AppColors.background,
              bars: [for (final b in s.bars) BarDatum(b.label, b.value, highlight: b.highlight, dose: b.dose, detail: b.detail)],
              threshold: threshold,
              semanticsLabel: [
                for (final b in s.bars)
                  if (b.value != null) '${b.detail ?? b.label}: ${b.value!.round()}',
              ].join(', '),
              onRead: onRead,
            ),
          ),
        if (period == Period.day && s.bars.any((b) => b.dose))
          Text(tr('pastilele de sub bare = doze luate'), style: TextStyle(fontSize: 14, color: AppColors.textMuted)),
        const SizedBox(height: 22),
        MetricGrid(
          spacing: 20,
          children: [
            Metric(
              title: tr('Peste prag'),
              color: AppColors.healthRedFg,
              value: s.overThreshold == null ? '—' : '${s.overThreshold!.round()}',
              unit: s.overThreshold == null ? null : '%',
              detail: tr('din timp · prag {0}', [threshold]),
            ),
            if (adherence != null)
              Metric(
                title: tr('Doze luate'),
                color: AppColors.healthCyanFg,
                value: '$adherence',
                unit: '%',
                detail: tr('din cele programate'),
              ),
            if (period == Period.day)
              Metric(title: tr('Evaluări'), color: AppColors.modFg, value: '${s.sessions}')
            else
              Metric(title: tr('Zile cu teste'), color: AppColors.modFg, value: tr('{0} din {1}', [s.testDays, s.range.days])),
            if (tapping != null) Metric(title: tr('Tapping'), color: AppColors.healthTealFg, value: ltr('${Fmt.decimal(tapping!)}/s')),
          ],
        ),
      ],
    );
  }

  Widget _average(MessageLookup tr, int? mean) {
    final severity = mean == null ? null : Severity.fromIndex(mean);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FitWords.text(
          _periodTitle(period),
          style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, color: AppColors.healthRedFg),
        ),
        Semantics(
          label: mean == null
              ? tr('Indice de tremor: fără date')
              : tr('Indice de tremor {0} din 100; pragul tău este {1}', [mean, threshold]),
          excludeSemantics: true,
          child: FitWords(
            child: Text.rich(
              TextSpan(
                text: mean == null ? '—' : '$mean',
                children: [
                  TextSpan(
                    text: '  ${severity?.headline ?? tr('Fără date')}',
                    style: TextStyle(
                      fontFamily: UiMessages.fontFamily,
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                      color: severity?.foreground ?? AppColors.textMuted,
                    ),
                  ),
                ],
              ),
              style: AppText.display(40, height: 1.15).copyWith(fontFeatures: tabular),
            ),
          ),
        ),
        FitWords.text(stats.range.label, style: TextStyle(fontSize: 16, height: 1.3, color: AppColors.textMuted)),
      ],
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

/// Ce se observă din date: prima observație; o atingere le deschide pe toate, cu nota că nu sunt sfaturi medicale.
class _Insights extends StatelessWidget {
  const _Insights({required this.insights, required this.curve, required this.trend});
  final List<Insight> insights;
  final DoseCurve? curve;

  /// Perioada aceasta față de cea dinainte; propoziția e deja lângă medie, deci apare doar în listă.
  final Insight? trend;

  void _open(BuildContext context) {
    showAppSheet<void>(
      context,
      (_) => AppSheet(
        title: tr('Observații'),
        children: [
          for (final i in [?trend, ...insights]) ...[AppCard(child: InsightRow(i)), const SizedBox(height: 10)],
          if (curve case final curve? when curve.hasChart) ...[DoseCurveCard(curve: curve), const SizedBox(height: 10)],
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
            child: Text(tr('Observații din datele tale, nu sfaturi medicale.'), style: TextStyle(fontSize: 15, color: AppColors.textMuted)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(padding: const EdgeInsets.fromLTRB(4, 0, 4, 12), child: SectionLabel(tr('Observații'))),
        AppCard(
          glow: AppColors.mod,
          onTap: () => _open(context),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              InsightRow(insights.first),
              const Divider(height: 27),
              Row(
                children: [
                  Expanded(
                    child: FitWords.text(
                      insights.length > 1 ? tr('Toate observațiile ({0})', [insights.length]) : tr('Vezi mai mult'),
                      style: TextStyle(fontSize: 17, color: AppColors.accentDark),
                    ),
                  ),
                  const RowChevron(),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Ultimele sesiuni ale perioadei, apoi lista completă, grupată pe zile, și pagina pentru consultație.
class _RecentSessions extends StatelessWidget {
  const _RecentSessions({required this.sessions, required this.period, required this.offset});

  final List<SessionRecord> sessions;
  final Period period;
  final int offset;

  static const _shown = 4;

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    void open(Widget screen) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(padding: const EdgeInsets.fromLTRB(4, 0, 4, 12), child: SectionLabel(tr(S.sessions))),
        if (sessions.isEmpty)
          AppCard(
            child: FitWords.text(tr('Nicio sesiune în această perioadă.'), style: TextStyle(fontSize: 17, color: AppColors.textMuted)),
          )
        else
          _SessionCard(sessions: sessions.take(_shown).toList(), showDay: period != Period.day),
        const SizedBox(height: 10),
        if (sessions.isEmpty && offset == 0) ...[
          CapsuleRow(icon: Symbols.play_arrow_rounded, title: tr('Fă un test'), onTap: () => open(const TestPickerScreen())),
          const SizedBox(height: 10),
        ],
        if (sessions.length > _shown) ...[
          CapsuleRow(
            icon: Symbols.list_rounded,
            color: AppColors.healthRed,
            title: tr('Toate sesiunile'),
            detail: '${sessions.length}',
            onTap: () => open(SessionsScreen(period: period, offset: offset)),
          ),
          const SizedBox(height: 10),
        ],
        CapsuleRow(icon: Symbols.stethoscope_rounded, title: tr('Consultația'), onTap: () => open(const ConsultationScreen())),
      ],
    );
  }
}

/// Sesiunile grupate pe zile: cele dintr-o perioadă (din Istoric) sau toate (din Explorează).
class SessionsScreen extends ConsumerWidget {
  const SessionsScreen({super.key, required Period this.period, required this.offset});
  const SessionsScreen.all({super.key}) : period = null, offset = 0;

  /// null = toate.
  final Period? period;
  final int offset;

  static String _dayLabel(DateTime day) {
    final today = DateUtils.dateOnly(DateTime.now());
    if (day == today) return tr('Azi · {0}', [Fmt.dayMonth(day)]);
    if (day == DateTime(today.year, today.month, today.day - 1)) return tr('Ieri · {0}', [Fmt.dayMonth(day)]);
    final s = Fmt.weekdayDate(day, year: day.year != today.year);
    return s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tr = translationsOf(context);
    final period = this.period;
    final sessions =
        (period == null ? ref.watch(historyProvider).value : ref.watch(historyDataProvider((period, offset))).value?.sessions) ??
        const <SessionRecord>[];
    // Cele mai noi primele; le grupăm pe zile, păstrând ordinea.
    final days = <DateTime, List<SessionRecord>>{};
    for (final x in sessions) {
      days.putIfAbsent(DateUtils.dateOnly(x.startedAt), () => []).add(x);
    }
    return Scaffold(
      body: AppPage(
        title: period == null ? tr('Toate sesiunile') : tr(S.sessions),
        subtitle: period == null ? null : rangeFor(period, offset, DateTime.now()).label,
        children: [
          if (days.isEmpty)
            EmptyState(
              icon: Symbols.insights_rounded,
              text: period == null ? tr('Încă nu ai nicio sesiune.') : tr('Nicio sesiune în această perioadă.'),
            )
          else
            for (final MapEntry(key: day, value: list) in days.entries) ...[
              if (period != Period.day)
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 4, 4, 6),
                  child: Text(
                    _dayLabel(day),
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppColors.textMuted),
                  ),
                ),
              _SessionCard(sessions: list, showDay: false),
              const SizedBox(height: 10),
            ],
        ],
      ),
    );
  }
}

class _SessionCard extends StatelessWidget {
  const _SessionCard({required this.sessions, required this.showDay});

  final List<SessionRecord> sessions;
  final bool showDay;

  @override
  Widget build(BuildContext context) => AppCard(
    padding: EdgeInsets.zero,
    child: Column(
      children: [
        for (final (i, session) in sessions.indexed) ...[
          if (i > 0) const Divider(indent: 72, endIndent: 16),
          _SessionRow(session: session, showDay: showDay),
        ],
      ],
    ),
  );
}

/// O sesiune pe un rând: indicele într-un pătrat colorat după severitate, tipul și „ora · durata · severitatea”.
class _SessionRow extends StatelessWidget {
  const _SessionRow({required this.session, required this.showDay, this.readOnly = false, this.onTap});

  final SessionRecord session;
  final bool showDay;
  final bool readOnly;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    translationsOf(context); // Se redesenează la schimbarea limbii.
    final s = session;
    final voice = s.test == TestKind.voice ? VoiceBand.of(s.avgIndex) : null;
    final severity = voice?.severity ?? Severity.fromIndex(s.avgIndex);
    final row = Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 9, 12, 9),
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
                          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: severity.foreground, fontFeatures: tabular),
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
                FitWords.text(s.title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600, height: 1.25)),
                Text(
                  [
                    showDay ? Fmt.dayAndTime(s.startedAt) : Fmt.time(s.startedAt),
                    Fmt.duration(s.duration),
                    if (s.hasIndex) voice?.label ?? severity.label,
                  ].join(' · '),
                  style: TextStyle(fontSize: 15, color: AppColors.textMuted, height: 1.3),
                ),
              ],
            ),
          ),
          if (!readOnly || onTap != null) const RowChevron(),
        ],
      ),
    );
    return Pressable(
      onTap:
          onTap ??
          (readOnly
              ? null
              : () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => SessionDetailScreen(sessionId: s.id)))),
      child: row,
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
    return AppCard(
      padding: EdgeInsets.zero,
      child: _SessionRow(session: session, showDay: true, readOnly: readOnly, onTap: onTap),
    );
  }
}
