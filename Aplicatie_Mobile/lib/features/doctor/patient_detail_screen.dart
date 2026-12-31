import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../l10n/messages.dart';
import '../../app.dart';
import '../../core/fit_words.dart';
import '../../core/format.dart';
import '../../core/responsive.dart';
import '../../core/strings.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/clinic_repository.dart';
import '../../data/db/models.dart';
import '../../data/medications.dart';
import '../../data/motor_state.dart';
import '../../data/safety_event.dart';
import '../../services/dose_curve.dart';
import '../../services/period_days.dart';
import '../../state/clinic_providers.dart';
import '../../ui/ui.dart';
import '../history/dose_curve_card.dart';
import '../history/history_screen.dart';
import '../history/session_detail_screen.dart';
import '../report_preview_screen.dart';
import 'doctor_export.dart';
import 'doctor_prefs.dart';

enum _Tab { overview, sessions, meds }

/// Detaliul unui pacient: Prezentare · Sesiuni · Medicație, pe 7 / 30 / 90 de zile, cu export.
class PatientDetailScreen extends ConsumerStatefulWidget {
  const PatientDetailScreen({super.key, required this.patient, this.embedded = false});

  final ClinicPatient patient;

  /// În coloana din dreapta, pe tabletă: fără ecran propriu și fără butonul înapoi.
  final bool embedded;

  @override
  ConsumerState<PatientDetailScreen> createState() => _PatientDetailScreenState();
}

class _PatientDetailScreenState extends ConsumerState<PatientDetailScreen> {
  _Tab _tab = _Tab.overview;
  late int _days = ref.read(doctorPrefsProvider).days;
  bool _exporting = false;

  Future<void> _export() async {
    if (_exporting) return;
    setState(() => _exporting = true);
    try {
      final report = await patientReport(ref, widget.patient, ExportOptions(days: _days));
      if (mounted) await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ReportPreviewScreen(report: report)));
    } catch (_) {
      showMessage(tr('Nu am putut face raportul. Verifică internetul și încearcă din nou.'));
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    final p = widget.patient;
    final async = ref.watch(patientDetailProvider((p.id, _days)));
    final page = AppPage(
      title: p.name,
      subtitle: p.local ? tr('{0} · date de pe acest telefon', [p.details]) : p.details,
      showBack: !widget.embedded,
      maxWidth: 1040,
      onRefresh: () => ref.refresh(patientDetailProvider((p.id, _days)).future),
      trailing: IconButton.filled(
        tooltip: tr('Raport PDF sau CSV'),
        onPressed: _exporting ? null : _export,
        style: IconButton.styleFrom(
          minimumSize: const Size.square(AppSizes.touchTarget),
          backgroundColor: AppColors.accentFill,
          foregroundColor: Colors.white,
        ),
        icon: _exporting
            ? const SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2.6))
            : const Icon(Symbols.description_rounded, fill: 1),
      ),
      children: [
        AppSegmented<_Tab>(
          options: [Choice(_Tab.overview, tr('Prezentare')), Choice(_Tab.sessions, tr('Sesiuni')), Choice(_Tab.meds, tr('Medicație'))],
          selected: _tab,
          onChanged: (t) => setState(() => _tab = t),
        ),
        const SizedBox(height: 10),
        AppSegmented<int>(
          options: [Choice(7, tr('7 zile')), Choice(30, tr('30 zile')), Choice(90, tr('90 zile'))],
          selected: _days,
          height: 46,
          onChanged: (d) => setState(() => _days = d),
        ),
        const SizedBox(height: 14),
        ...async.when(
          data: (d) => switch (_tab) {
            _Tab.overview => _overview(d),
            _Tab.sessions => _sessions(d),
            _Tab.meds => _meds(d),
          },
          loading: () => const [SkeletonCard(lines: 3), SizedBox(height: 12), SkeletonCard(lines: 6)],
          error: (e, _) => [
            AppCard(
              child: EmptyState(
                icon: Symbols.cloud_off_rounded,
                text: e is ClinicException
                    ? e.message
                    : tr('Datele pacientului nu s-au putut încărca. Verifică internetul și încearcă din nou.'),
                actionLabel: tr('Încearcă din nou'),
                onAction: () => ref.invalidate(patientDetailProvider((p.id, _days))),
              ),
            ),
          ],
        ),
      ],
    );
    return widget.embedded ? page : Scaffold(body: page);
  }

  List<Widget> _overview(PatientDetail d) {
    final s = d.stats;
    final threshold = d.record.patient.threshold;
    // Un pacient fără mănușă poate avea doar teste făcute cu telefonul: vocea și spirala.
    final mean = s.mean;
    if (mean == null && s.sessions == 0) {
      return [
        AppCard(
          child: EmptyState(icon: Symbols.monitoring_rounded, text: tr('Nicio înregistrare în această perioadă.')),
        ),
      ];
    }
    final timeline = DailyCorrelationData.fromRecords(
      samples: d.record.samples,
      intakes: d.record.intakes,
      motorStates: d.record.motorStates,
      threshold: threshold,
    );
    final curve = DoseCurve.of(samples: d.record.samples, intakes: d.record.intakes, now: DateTime.now());
    final motorSummary = MotorStateSummary.of(d.record.motorStates, from: s.range.start, to: s.range.end);
    final days = summarizeDays(d.record, from: s.range.start, to: s.range.end, now: DateTime.now());
    final dates = [for (final day in days) day.day];
    final impacts = d.record.safetyEvents.where((e) => s.range.contains(e.at)).toList();
    final alerts = alertEpisodes(d.record.sessions.where((x) => s.range.contains(x.startedAt)).toList());
    bool has(double? Function(DaySummary day) value) => days.where((day) => value(day) != null).length >= 2;
    ChartSeries series(
      String label,
      double? Function(DaySummary day) value,
      Color color, {
      String unit = '',
      int decimals = 0,
      bool bars = false,
    }) => ChartSeries(label: label, values: [for (final day in days) value(day)], color: color, unit: unit, decimals: decimals, bars: bars);
    Widget chart(EvolutionChart chart) => AppCard(child: chart);
    final tremorSeries = series(tr('Tremor'), (day) => day.tremor, AppColors.healthRed);
    double? average(double? Function(DaySummary day) value) {
      final all = [for (final day in days) ?value(day)];
      return all.isEmpty ? null : all.reduce((a, b) => a + b) / all.length;
    }

    final index = mean?.round();
    return [
      if (d.record.simulated) ...[SimulatedBanner(tr('Date simulate · mod demonstrativ')), const SizedBox(height: 10)],
      TwoColumns(
        from: 640,
        spacing: 24,
        runSpacing: 18,
        first: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (index != null) ...[
              Center(
                child: HeroHand(
                  index: index,
                  threshold: threshold,
                  fingers: [average((day) => day.thumb)?.round(), average((day) => day.indexFinger)?.round()],
                  describeFingers: true,
                  height: 210,
                ),
              ),
              const SizedBox(height: 14),
            ],
            Headline(
              index == null ? tr('Fără date') : Severity.fromIndex(index).headline,
              detail: index == null
                  ? tr('fără măsurători cu mănușa')
                  : tremorComparison(s.deltaPercent, tr('cele {0} zile dinainte', [_days])) ?? tr('fără comparație'),
            ),
          ],
        ),
        second: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (impacts.isNotEmpty || alerts.isNotEmpty) ...[_EpisodesCard(impacts: impacts, alerts: alerts), const SizedBox(height: 18)],
            MetricGrid(
              spacing: 18,
              children: [
                Metric(
                  title: tr('Media indicelui'),
                  color: AppColors.healthRedFg,
                  value: index == null ? '—' : '$index',
                  unit: index == null ? null : tr('din 100'),
                  detail: index == null ? null : Severity.fromIndex(index).label,
                ),
                Metric(
                  title: tr('Peste prag'),
                  color: AppColors.healthRedFg,
                  value: s.overThreshold == null ? '—' : '${s.overThreshold!.round()}',
                  unit: s.overThreshold == null ? null : '%',
                  detail: tr('din timp · prag {0}', [threshold]),
                ),
                Metric(
                  title: tr('Aderență'),
                  color: AppColors.accentDark,
                  value: d.adherence == null ? '—' : '${d.adherence}',
                  unit: d.adherence == null ? null : '%',
                  detail: tr('doze luate la timp'),
                ),
                Metric(
                  title: tr('Sesiuni'),
                  color: AppColors.healthTealFg,
                  value: '${s.sessions}',
                  detail: s.testDays == 1 ? tr('o zi cu evaluare') : tr('{0} zile cu evaluare', [s.testDays]),
                ),
              ],
            ),
          ],
        ),
      ),
      const SizedBox(height: 20),
      CardColumns(
        children: [
          if (mean != null)
            chart(EvolutionChart(title: tr('Indicele de tremor'), days: dates, bands: true, threshold: threshold, series: [tremorSeries])),
          if (mean != null && has((day) => day.adherence))
            chart(
              EvolutionChart(
                title: tr('Medicamente și tremor'),
                days: dates,
                series: [
                  series(tr('Doze luate'), (day) => day.adherence, AppColors.accent.withValues(alpha: 0.22), unit: '%', bars: true),
                  tremorSeries,
                ],
              ),
            ),
          if (curve.hasChart) DoseCurveCard(curve: curve, forDoctor: true),
          if (has((day) => day.voice) || has((day) => day.spiral))
            chart(
              EvolutionChart(
                title: tr('Vocea și spirala'),
                days: dates,
                series: [
                  series(tr('Voce'), (day) => day.voice, AppColors.healthIndigo),
                  series(tr('Spirală'), (day) => day.spiral, AppColors.healthPurple),
                ],
              ),
            ),
          if (has((day) => day.tapping))
            chart(
              EvolutionChart(
                title: tr('Viteza la tapping'),
                days: dates,
                max: 6,
                height: 130,
                series: [series(tr('Atingeri/s'), (day) => day.tapping, AppColors.healthTeal, decimals: 1)],
              ),
            ),
          if (has((day) => day.thumb) || has((day) => day.indexFinger))
            chart(
              EvolutionChart(
                title: tr('Îndoirea degetelor'),
                days: dates,
                height: 130,
                series: [
                  series(tr('Deget mare'), (day) => day.thumb, fingerColor(0), unit: '%'),
                  series(tr('Arătător'), (day) => day.indexFinger, fingerColor(1), unit: '%'),
                ],
              ),
            ),
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FitWords.text(tr('Profil motor multimodal'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                const SizedBox(height: 6),
                MultimodalRadarChart(
                  profile: MultimodalProfile.clinic(
                    tremorAvg: mean,
                    previousTremorAvg: s.previousMean,
                    tappingRate: d.record.tapping.lastOrNull?.value,
                    previousTappingRate: d.record.tapping.reversed.elementAtOrNull(1)?.value,
                    spiralIndex: d.record.spirals.lastOrNull?.value,
                    previousSpiralIndex: d.record.spirals.reversed.elementAtOrNull(1)?.value,
                    voiceIndex: d.record.voices.lastOrNull?.value,
                    previousVoiceIndex: d.record.voices.reversed.elementAtOrNull(1)?.value,
                    adherencePercent: d.adherence?.toDouble(),
                    overThresholdPercent: s.overThreshold,
                  ),
                  size: 236,
                ),
              ],
            ),
          ),
          if (timeline.hasData) MedicationTimelineCard(data: timeline),
          if (motorSummary.total > 0) MotorStatesCard(summary: motorSummary),
          if (d.insights.isNotEmpty)
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  FitWords.text(tr('Perspective'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 8),
                  for (final i in d.insights) Padding(padding: const EdgeInsets.only(bottom: 16), child: InsightRow(i)),
                  Text(tr('Observații din date, nu diagnostic.'), style: TextStyle(fontSize: 15, color: AppColors.textMuted)),
                ],
              ),
            ),
        ],
      ),
    ];
  }

  Future<void> _openRemoteSession(SessionRecord s) =>
      showModalBottomSheet<void>(context: context, showDragHandle: true, isScrollControlled: true, builder: (_) => _RemoteSessionSheet(s));

  List<Widget> _sessions(PatientDetail d) {
    final list = d.record.sessions.where((s) => d.stats.range.contains(s.startedAt)).toList();
    if (list.isEmpty) {
      return [
        AppCard(
          child: EmptyState(icon: Symbols.history_rounded, text: tr('Nicio sesiune în această perioadă.')),
        ),
      ];
    }
    return [
      for (final s in list.take(60)) ...[
        SessionTile(
          session: s,
          readOnly: !d.record.patient.local,
          onTap: d.record.patient.local
              ? () =>
                    Navigator.of(context)
                        .push(MaterialPageRoute<void>(builder: (_) => SessionDetailScreen(sessionId: s.id, readOnly: true)))
              : () => _openRemoteSession(s),
        ),
        const SizedBox(height: 8),
      ],
      if (list.length > 60)
        Text(
          tr('… și încă {0}. Exportul CSV le cuprinde pe toate.', [list.length - 60]),
          textAlign: TextAlign.center,
          style: TextStyle(color: AppColors.textMuted),
        ),
    ];
  }

  List<Widget> _meds(PatientDetail d) {
    final meds = d.record.meds;
    if (meds.isEmpty) {
      return [
        AppCard(
          child: EmptyState(icon: Symbols.medication_rounded, text: tr('Pacientul nu are medicamente înregistrate.')),
        ),
      ];
    }
    final now = DateTime.now();
    final today = dayOf(now);
    final twoWeeksAgo = DateTime(today.year, today.month, today.day - 13);
    final adh14 = adherence(
      meds: meds,
      intakes: d.record.intakes,
      from: twoWeeksAgo,
      to: DateTime(today.year, today.month, today.day + 1),
      now: now,
    );
    final taken = {
      for (final i in d.record.intakes)
        if (i.status == IntakeStatus.taken) '${i.medId}@${i.scheduledAt.millisecondsSinceEpoch}',
    };
    return [
      AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: SectionLabel(tr('Aderența, ultimele 14 zile'))),
                if (adh14 != null) Text('$adh14 %', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
              ],
            ),
            const SizedBox(height: 10),
            // O căsuță pe zi: verde = toate dozele, chihlimbar = o parte, roșu = niciuna.
            Row(
              children: [
                for (var k = 13; k >= 0; k--)
                  Expanded(
                    child: Builder(
                      builder: (_) {
                        final day = DateTime(today.year, today.month, today.day - k);
                        var due = 0, ok = 0;
                        for (final m in meds) {
                          if (day.isBefore(dayOf(m.createdAt))) continue;
                          for (final t in m.times) {
                            final at = atTime(day, t);
                            if (at.isBefore(m.createdAt) || at.isAfter(now)) continue;
                            due++;
                            if (taken.contains('${m.id}@${at.millisecondsSinceEpoch}')) ok++;
                          }
                        }
                        final color = due == 0 ? AppColors.divider : (ok == due ? AppColors.ok : (ok == 0 ? AppColors.bad : AppColors.mod));
                        return Semantics(
                          label: tr('{0}: {1} din {2} doze', [Fmt.weekdayDate(day), ok, due]),
                          excludeSemantics: true,
                          child: Container(
                            height: 28,
                            margin: const EdgeInsets.symmetric(horizontal: 2),
                            decoration: ShapeDecoration(
                              color: color.withValues(alpha: due == 0 ? 1 : 0.85),
                              shape: smooth(6),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: FitWords.text(tr('acum 2 săpt.'), style: TextStyle(fontSize: 13, color: AppColors.textMuted)),
                ),
                Text(tr('azi'), style: TextStyle(fontSize: 13, color: AppColors.textMuted)),
              ],
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      for (final m in meds) ...[
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  PillAvatar(color: m.swatch, size: 40),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        FitWords.text(m.title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                        FitWords.text('${m.doseShort} · ${m.times.join(', ')}', style: TextStyle(fontSize: 15, color: AppColors.textMuted)),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (m.hasStock && m.packSize > 0) StockBar(fraction: m.stockFraction, low: m.lowStock),
              const SizedBox(height: 4),
              Text(
                m.hasStock
                    ? tr('stoc {0} buc.{1}', [
                        Fmt.stock(m.stock),
                        m.daysLeft == null
                            ? ''
                            : (m.daysLeft!.floor() == 1 ? tr(' · ajunge o zi') : tr(' · ajunge {0} zile', [m.daysLeft!.floor()])),
                      ])
                    : tr('Stoc necompletat'),
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: m.lowStock ? AppColors.badFg : AppColors.textMuted),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
      ],
    ];
  }
}

/// Ce merită întrebat la consultație: impacturile și sesiunile cu alerte, cele mai noi primele.
class _EpisodesCard extends StatelessWidget {
  const _EpisodesCard({required this.impacts, required this.alerts});

  final List<SafetyEvent> impacts;
  final List<SessionRecord> alerts;

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    final rows = [
      for (final e in impacts.take(3))
        (Symbols.emergency_rounded, tr('{0}: impact detectat, {1}', [Fmt.dayAndTime(e.at), e.outcome.label])),
      for (final s in alerts.take(3)) (Symbols.error_rounded, alertText(s, now: DateTime.now())),
    ];
    final fg = impacts.isEmpty ? AppColors.warningFg : AppColors.badFg;
    return AppCard(
      color: impacts.isEmpty ? AppColors.warningBg : AppColors.badBg,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            tr('Episoade de urmărit'),
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: fg),
          ),
          for (final (icon, text) in rows)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(icon, size: 20, color: fg),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(text, style: TextStyle(fontSize: 16, height: 1.3, color: fg)),
                  ),
                ],
              ),
            ),
          if (alerts.length > 3)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(tr('și încă {0} sesiuni cu alerte', [alerts.length - 3]), style: TextStyle(fontSize: 15, color: fg)),
            ),
        ],
      ),
    );
  }
}

/// O sesiune de pe telefonul pacientului: rezumatul ei și rezultatul fiecărui test, citite de pe server.
class _RemoteSessionSheet extends ConsumerWidget {
  const _RemoteSessionSheet(this.session);

  final SessionRecord session;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tr = translationsOf(context);
    final s = session;
    // Testele cu telefonul au doar rezultatul lor, fără frecvență, medie și maxim.
    final glove = s.usesGlove;
    final remoteId = s.kind == SessionKind.free ? null : s.remoteId;
    final results = remoteId == null ? null : ref.watch(sessionResultsProvider(remoteId));
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(AppSizes.pagePadding, 0, AppSizes.pagePadding, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            FitWords.text(s.title, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 2),
            FitWords.text(
              [Fmt.longDate(s.startedAt), if (glove) s.activity.label].join(' · '),
              style: TextStyle(fontSize: 15, color: AppColors.textMuted),
            ),
            const SizedBox(height: 14),
            if (glove) SessionNumbers(session: s),
            if (s.alertCount > 0) ...[
              const SizedBox(height: 10),
              Text(
                s.alertCount == 1 ? tr('1 alertă peste prag') : tr('{0} alerte peste prag', [s.alertCount]),
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.recordingText),
              ),
            ],
            if (results != null) ...[
              if (glove) const SizedBox(height: 12),
              results.when(
                data: (r) => r.isEmpty ? const SizedBox.shrink() : TestResultsCard(results: r),
                loading: () => const SkeletonCard(lines: 2),
                error: (_, _) => ErrorCard(
                  message: tr('Rezultatele testelor nu s-au putut încărca.'),
                  onRetry: () => ref.invalidate(sessionResultsProvider(remoteId!)),
                ),
              ),
            ],
            if (s.note.trim().isNotEmpty) ...[
              const SizedBox(height: 12),
              AppCard(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(tr(S.note), style: TextStyle(fontSize: 14, color: AppColors.textMuted)),
                    const SizedBox(height: 2),
                    FitWords.text(s.note, style: const TextStyle(fontSize: 16)),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
