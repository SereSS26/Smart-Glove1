import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../l10n/messages.dart';
import '../../app.dart';
import '../../core/format.dart';
import '../../core/strings.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/clinic_repository.dart';
import '../../data/db/models.dart';
import '../../data/medications.dart';
import '../../data/motor_state.dart';
import '../../state/clinic_providers.dart';
import '../../ui/ui.dart';
import '../history/charts.dart';
import '../history/history_screen.dart';
import '../history/session_detail_screen.dart';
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
    final pdf = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(AppSizes.pagePadding, 0, AppSizes.pagePadding, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(tr('Exportă · ultimele {0} zile', [_days]), style: Theme.of(c).textTheme.titleLarge),
              const SizedBox(height: 12),
              SettingsGroup(
                children: [
                  NavRow(
                    icon: Symbols.picture_as_pdf_rounded,
                    title: tr('Raport PDF'),
                    subtitle: tr('cifrele, graficul cu pragul, sesiunile, medicația'),
                    onTap: () => Navigator.pop(c, true),
                  ),
                  NavRow(
                    icon: Symbols.table_rows_rounded,
                    title: tr('Date CSV'),
                    subtitle: tr('un rând pe zi, pentru Excel'),
                    onTap: () => Navigator.pop(c, false),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (pdf == null || !mounted) return;
    setState(() => _exporting = true);
    try {
      await exportPatients(ref, [widget.patient], ExportOptions(days: _days, pdf: pdf));
    } catch (e) {
      showMessage(tr('Nu am putut face exportul: {0}', [e]));
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    final p = widget.patient;
    final async = ref.watch(patientDetailProvider((p.id, _days)));
    final list = RefreshIndicator(
      onRefresh: () => ref.refresh(patientDetailProvider((p.id, _days)).future),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(AppSizes.pagePadding, 16, AppSizes.pagePadding, 32),
      children: [
        BackHeader(
          showBack: !widget.embedded,
          title: p.name,
          subtitle: p.local ? tr('{0} · date de pe acest telefon', [p.details]) : p.details,
          trailing: IconButton.filledTonal(
            tooltip: tr('Exportă'),
            onPressed: _export,
            style: IconButton.styleFrom(
              minimumSize: const Size(56, 56),
              backgroundColor: AppColors.accentSoft,
              foregroundColor: AppColors.accentDark,
            ),
            icon: const Icon(Symbols.ios_share_rounded),
          ),
        ),
        const SizedBox(height: 12),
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
          loading: () => [
            const Padding(
              padding: EdgeInsets.all(40),
              child: Center(child: CircularProgressIndicator()),
            ),
          ],
          error: (e, _) => [
            AppCard(
              child: EmptyState(
                icon: Symbols.cloud_off_rounded,
                text: tr('Datele pacientului nu s-au putut încărca. Verifică internetul și încearcă din nou.'),
                actionLabel: tr('Încearcă din nou'),
                onAction: () => ref.invalidate(patientDetailProvider((p.id, _days))),
              ),
            ),
          ],
        ),
      ],
    ),
    );
    if (widget.embedded) return list;
    return Scaffold(body: SafeArea(child: list));
  }

  List<Widget> _overview(PatientDetail d) {
    final s = d.stats;
    final threshold = d.record.patient.threshold;
    if (s.mean == null) {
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
    final motorSummary = MotorStateStore.summarize(d.record.motorStates);
    return [
      MetricGrid(
        children: [
          MetricTile(
            label: tr('Media indicelui'),
            value: '${s.mean!.round()}',
            badge: s.deltaPercent == null ? null : DeltaBadge(percent: s.deltaPercent!, showWord: false),
            sub: s.deltaPercent == null ? tr('fără comparație') : tr('față de cele {0} zile dinainte', [_days]),
          ),
          MetricTile(label: tr('Peste prag'), value: '${s.overThreshold!.round()} %', sub: tr('din timp · prag {0}', [threshold])),
          MetricTile(label: tr('Aderență'), value: d.adherence == null ? '—' : '${d.adherence} %', sub: tr('doze luate la timp')),
          MetricTile(label: tr('Sesiuni'), value: '${s.sessions}', sub: tr('{0} zile cu evaluare', [s.testDays])),
        ],
      ),
      const SizedBox(height: 12),
      AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              _days == 90 ? tr('Indicele pe săptămâni') : tr('Indicele pe zile'),
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 10),
            IndexBarChart(
              bars: [for (final b in s.bars) BarDatum(b.label, b.value, highlight: b.highlight)],
              threshold: threshold,
              semanticsLabel: tr('Indicele de tremor, ultimele {0} zile', [_days]),
            ),
          ],
        ),
      ),
      if (s.cells.length >= 7) ...[
        const SizedBox(height: 12),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(tr('Ultimele {0} zile', [s.cells.length]), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              const SizedBox(height: 10),
              MonthHeatmap(cells: s.cells, leadingBlanks: s.leadingBlanks),
            ],
          ),
        ),
      ],
      if (d.record.tapping.length >= 2) ...[
        const SizedBox(height: 12),
        TappingCard(rates: d.record.tapping.length > 12 ? d.record.tapping.sublist(d.record.tapping.length - 12) : d.record.tapping),
      ],
      const SizedBox(height: 12),
      AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SectionLabel(tr('Profil motor multimodal')),
            const SizedBox(height: 6),
            MultimodalRadarChart(
              profile: MultimodalProfile.clinic(
                tremorAvg: s.mean,
                previousTremorAvg: (s.mean != null && s.deltaPercent != null && s.deltaPercent! > -100)
                    ? (s.mean! / (1 + s.deltaPercent! / 100.0)).clamp(0.0, 100.0)
                    : null,
                tappingRate: d.record.tapping.isEmpty ? null : d.record.tapping.last,
                previousTappingRate: d.record.tapping.length >= 2 ? d.record.tapping[d.record.tapping.length - 2] : null,
                spiralIndex: d.record.spirals.isEmpty ? null : d.record.spirals.last,
                previousSpiralIndex: d.record.spirals.length >= 2 ? d.record.spirals[d.record.spirals.length - 2] : null,
                voiceIndex: d.record.voices.isEmpty ? null : d.record.voices.last,
                previousVoiceIndex: d.record.voices.length >= 2 ? d.record.voices[d.record.voices.length - 2] : null,
                adherencePercent: d.adherence?.toDouble(),
                overThresholdPercent: s.overThreshold,
              ),
              size: 236,
            ),
          ],
        ),
      ),
      if (timeline.hasData) ...[
        const SizedBox(height: 12),
        MedicationTimelineCard(data: timeline),
      ],
      if (motorSummary.total > 0) ...[
        const SizedBox(height: 12),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SectionLabel(tr('Stare ON / OFF raportată')),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: _MotorCountTile(label: tr('Bine (ON)'), count: motorSummary.onCount, color: AppColors.ok),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _MotorCountTile(label: tr('Rigid (OFF)'), count: motorSummary.offCount, color: AppColors.bad),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _MotorCountTile(label: tr('Mișcări'), count: motorSummary.dyskinesiaCount, color: AppColors.mod),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
      if (d.insights.isNotEmpty) ...[
        const SizedBox(height: 12),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SectionLabel(tr('Perspective')),
              const SizedBox(height: 6),
              for (final i in d.insights)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Symbols.lightbulb_rounded, size: 20, color: AppColors.accentDark),
                      const SizedBox(width: 8),
                      Expanded(child: Text(i, style: const TextStyle(fontSize: 16, height: 1.35))),
                    ],
                  ),
                ),
              Text(tr('Observații din date, nu diagnostic.'), style: TextStyle(fontSize: 13, color: AppColors.textMuted)),
            ],
          ),
        ),
      ],
    ];
  }

  Future<void> _openRemoteSession(SessionRecord s) async {
    final kind = switch (s.kind) {
      SessionKind.assessment => tr('Evaluare completă'),
      SessionKind.test => tr('Test'),
      SessionKind.free => tr('Înregistrare liberă'),
    };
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
              Text(kind, style: Theme.of(c).textTheme.titleLarge),
              const SizedBox(height: 2),
              Text('${Fmt.longDate(s.startedAt)} · ${s.activity.label}', style: TextStyle(fontSize: 15, color: AppColors.textMuted)),
              const SizedBox(height: 14),
              MetricGrid(
                children: [
                  MetricTile(label: tr(S.durationLabel), value: Fmt.duration(s.duration)),
                  MetricTile(label: tr(S.avgFrequency), value: s.avgFrequency == null ? '—' : tr('{0} Hz', [Fmt.hz(s.avgFrequency!)])),
                  MetricTile(label: tr(S.avgIndex), value: '${s.avgIndex}', sub: Severity.fromIndex(s.avgIndex).label),
                  MetricTile(label: tr(S.maxIndex), value: '${s.maxIndex}', sub: Severity.fromIndex(s.maxIndex).label),
                ],
              ),
              if (s.alertCount > 0) ...[
                const SizedBox(height: 10),
                Text(
                  s.alertCount == 1 ? tr('1 alertă peste prag') : tr('{0} alerte peste prag', [s.alertCount]),
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.recordingText),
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
                      Text(s.note, style: const TextStyle(fontSize: 16)),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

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
              ? () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => SessionDetailScreen(sessionId: s.id, readOnly: true)))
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
                        final color = due == 0
                            ? AppColors.divider
                            : (ok == due ? AppColors.ok : (ok == 0 ? AppColors.bad : AppColors.modFg));
                        return Semantics(
                          label: tr('{0}: {1} din {2} doze', [Fmt.weekdayDate(day), ok, due]),
                          excludeSemantics: true,
                          child: Container(
                            height: 28,
                            margin: const EdgeInsets.symmetric(horizontal: 2),
                            decoration: BoxDecoration(
                              color: color.withValues(alpha: due == 0 ? 1 : 0.85),
                              borderRadius: BorderRadius.circular(6),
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
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(tr('acum 2 săpt.'), style: TextStyle(fontSize: 13, color: AppColors.textMuted)),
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
                        Text(m.title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                        Text('${m.doseShort} · ${m.times.join(', ')}', style: TextStyle(fontSize: 15, color: AppColors.textMuted)),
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
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: m.lowStock ? AppColors.bad : AppColors.textMuted),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
      ],
    ];
  }
}

class _MotorCountTile extends StatelessWidget {
  const _MotorCountTile({required this.label, required this.count, required this.color});
  final String label;
  final int count;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Column(
        children: [
          Text(
            '$count',
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: color),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.textMuted),
          ),
        ],
      ),
    );
  }
}
