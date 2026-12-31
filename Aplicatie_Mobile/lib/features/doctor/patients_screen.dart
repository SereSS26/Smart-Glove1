import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../l10n/messages.dart';
import '../../app.dart' show showMessage;
import '../../core/adaptive_row.dart';
import '../../core/fit_words.dart';
import '../../core/format.dart';
import '../../core/strings.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/clinic_repository.dart';
import '../../state/clinic_providers.dart';
import '../../state/providers.dart';
import '../../ui/ui.dart';
import '../settings/account_widgets.dart';
import 'add_patient_screen.dart';
import 'patient_detail_screen.dart';

/// Cum se ordonează lista.
enum _Order { priority, name, tremor, adherence, lastData }

/// Lista pacienților medicului: cei care necesită atenție primii, fiecare cu motivul.
class PatientsScreen extends ConsumerStatefulWidget {
  const PatientsScreen({super.key});

  @override
  ConsumerState<PatientsScreen> createState() => _PatientsScreenState();
}

class _PatientsScreenState extends ConsumerState<PatientsScreen> {
  String _query = '';
  ClinicPatient? _selected;
  _Order _order = _Order.priority;

  /// null = toți pacienții.
  RiskFlag? _filter;

  /// Pe tabletă (lățime ≥ 840): lista în stânga, detaliul pacientului ales în dreapta.
  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    final summaries = ref.watch(patientSummariesProvider).value;
    final selected = (_selected != null && summaries != null)
        ? summaries.where((s) => s.patient.id == _selected!.id).map((s) => s.patient).firstOrNull
        : _selected;
    return LayoutBuilder(
      builder: (context, c) {
        if (c.maxWidth < 800) return _list(context, wide: false);
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(width: (c.maxWidth * 0.38).clamp(320, 410), child: _list(context, wide: true)),
            VerticalDivider(width: 0.6, color: AppColors.borderStrong),
            Expanded(
              child: selected == null
                  ? Center(
                      child: Padding(
                        padding: EdgeInsets.all(32),
                        child: EmptyState(
                          icon: Symbols.person_search_rounded,
                          text: tr('Alege un pacient din listă ca să-i vezi graficele.'),
                        ),
                      ),
                    )
                  : PatientDetailScreen(key: ValueKey(selected.id), patient: selected, embedded: true),
            ),
          ],
        );
      },
    );
  }

  Widget _card(PatientSummary s, bool wide) => PatientCard(
    summary: s,
    selected: wide && _selected?.id == s.patient.id,
    onOpen: wide ? () => setState(() => _selected = s.patient) : null,
  );

  Future<void> _addPatient() async {
    final added = await Navigator.of(context).push(MaterialPageRoute<bool>(builder: (_) => const AddPatientScreen()));
    if (added != true) return;
    ref.invalidate(patientSummariesProvider);
    ref.invalidate(clinicPatientsProvider);
    showMessage(tr('Pacientul a fost adăugat.'));
  }

  static String _riskName(RiskFlag flag) => switch (flag) {
    RiskFlag.impact => tr('Impact'),
    RiskFlag.overThreshold => tr('Peste prag azi'),
    RiskFlag.worsening => tr('Tremor în creștere'),
    RiskFlag.lowAdherence => tr('Aderență mică'),
    RiskFlag.silent => tr('Fără date'),
  };

  static String _orderName(_Order order) => switch (order) {
    _Order.priority => tr('Prioritate'),
    _Order.name => tr('Nume'),
    _Order.tremor => tr('Tremor'),
    _Order.adherence => tr('Aderență'),
    _Order.lastData => tr('Ultimele date'),
  };

  /// Valorile lipsă merg la coadă, oricare ar fi ordinea.
  int _compare(PatientSummary a, PatientSummary b) {
    int missingLast(num? x, num? y) => x == null || y == null ? (x == null ? 1 : 0) - (y == null ? 1 : 0) : x.compareTo(y);
    final result = switch (_order) {
      _Order.priority => a.priority.compareTo(b.priority),
      _Order.name => 0,
      _Order.tremor => missingLast(a.mean7 == null ? null : -a.mean7!, b.mean7 == null ? null : -b.mean7!),
      _Order.adherence => missingLast(a.adherence7, b.adherence7),
      _Order.lastData => missingLast(
        a.lastData == null ? null : -a.lastData!.millisecondsSinceEpoch,
        b.lastData == null ? null : -b.lastData!.millisecondsSinceEpoch,
      ),
    };
    return result != 0 ? result : a.patient.name.compareTo(b.patient.name);
  }

  Widget _list(BuildContext context, {required bool wide}) {
    final user = ref.watch(authProvider);
    final async = ref.watch(patientSummariesProvider);
    final all = async.value ?? const <PatientSummary>[];
    final q = _query.trim().toLowerCase();
    // Un filtru rămas fără pacienți (cineva și-a revenit) nu ascunde lista.
    final filter = all.any((s) => s.risks.containsKey(_filter)) ? _filter : null;
    final shown =
        all
            .where((s) => (q.isEmpty || s.patient.name.toLowerCase().contains(q)) && (filter == null || s.risks.containsKey(filter)))
            .toList()
          ..sort(_compare);
    final grouped = _order == _Order.priority;
    final attention = grouped ? shown.where((s) => s.needsAttention).toList() : const <PatientSummary>[];
    final others = grouped ? shown.where((s) => !s.needsAttention).toList() : shown;
    final canLink = ref.watch(clinicProvider).canLink;
    Widget label(String text) => Padding(padding: const EdgeInsets.fromLTRB(4, 20, 4, 8), child: SectionLabel(text));
    return AppPage(
      title: tr(S.tabPatients),
      subtitle: user == null ? null : '${Fmt.greeting(DateTime.now())} ${user.name}',
      showBack: false,
      trailing: canLink && all.isNotEmpty
          ? IconButton.filled(
              tooltip: tr('Adaugă pacient cu codul lui'),
              style: IconButton.styleFrom(
                minimumSize: const Size.square(AppSizes.touchTarget),
                backgroundColor: AppColors.accentFill,
                foregroundColor: Colors.white,
              ),
              onPressed: _addPatient,
              icon: const Icon(Symbols.person_add_rounded, fill: 1),
            )
          : null,
      onRefresh: () async {
        ref.invalidate(clinicPatientsProvider);
        ref.invalidate(patientSummariesProvider);
        await ref.read(patientSummariesProvider.future);
      },
      children: [
        if (all.isNotEmpty)
          // Cartonașele numără pacienții și, apăsate, arată doar pe cei cu acel motiv.
          TopicStrip(
            children: [
              TopicChip(
                leading: IconBadge(Symbols.group_rounded, color: AppColors.accent, size: 32),
                title: tr(S.tabPatients),
                value: '${all.length}',
                selected: filter == null,
                onTap: () => setState(() => _filter = null),
              ),
              for (final flag in RiskFlag.values)
                if (all.where((s) => s.risks.containsKey(flag)).length case final count when count > 0)
                  TopicChip(
                    leading: IconBadge(riskIcon(flag), color: flag == RiskFlag.impact ? AppColors.danger : AppColors.mod, size: 32),
                    title: _riskName(flag),
                    value: '$count',
                    selected: filter == flag,
                    onTap: () => setState(() => _filter = filter == flag ? null : flag),
                  ),
            ],
          ),
        if (all.length > 1) ...[
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: Semantics(
                  container: true,
                  label: tr('Caută pacient…'),
                  child: TextField(
                    onChanged: (v) => setState(() => _query = v),
                    style: const TextStyle(fontSize: 17),
                    decoration: InputDecoration(
                      fillColor: AppColors.track,
                      hint: ExcludeSemantics(
                        child: FitWords.text(tr('Caută pacient…'), style: TextStyle(fontSize: 17, color: AppColors.textMuted)),
                      ),
                      prefixIcon: const Icon(Symbols.search_rounded),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              PopupMenuButton<_Order>(
                tooltip: '${tr('Ordonează lista')}: ${_orderName(_order)}',
                onSelected: (order) => setState(() => _order = order),
                itemBuilder: (_) => [
                  for (final order in _Order.values)
                    CheckedPopupMenuItem(value: order, checked: order == _order, height: 56, child: Text(_orderName(order))),
                ],
                child: DecoratedBox(
                  decoration: ShapeDecoration(
                    color: AppColors.surface,
                    shape: CircleBorder(side: hairline()),
                  ),
                  child: const SizedBox.square(dimension: AppSizes.touchTarget, child: Icon(Symbols.swap_vert_rounded)),
                ),
              ),
            ],
          ),
        ],
        if (async.isLoading && !async.hasError && all.isEmpty) ...[
          const SkeletonCard(lines: 4),
          const SizedBox(height: 10),
          const SkeletonCard(lines: 4),
        ],
        if (async.hasError)
          Padding(
            padding: const EdgeInsets.only(top: 14),
            child: AppCard(
              child: EmptyState(
                icon: Symbols.cloud_off_rounded,
                text: tr('Nu am putut încărca pacienții. Verifică internetul și încearcă din nou.'),
                actionLabel: tr('Încearcă din nou'),
                onAction: () => ref.invalidate(patientSummariesProvider),
              ),
            ),
          ),
        if (!async.isLoading && !async.hasError && all.isEmpty)
          AppCard(
            child: EmptyState(
              icon: Symbols.group_rounded,
              text: tr('Nu ai pacienți în listă. Cere pacientului codul din aplicația lui, de la Setări › Codul pentru medic.'),
              actionLabel: canLink ? tr('Adaugă pacient') : null,
              onAction: _addPatient,
            ),
          ),
        if (attention.isNotEmpty) ...[
          label(tr('Necesită atenție')),
          Column(spacing: 10, children: [for (final s in attention) _card(s, wide)]),
        ],
        if (others.isNotEmpty) ...[
          label(attention.isEmpty ? tr('Pacienți') : tr('Ceilalți')),
          Column(spacing: 10, children: [for (final s in others) _card(s, wide)]),
        ],
        if (!async.isLoading && shown.isEmpty && q.isNotEmpty)
          Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              tr('Niciun pacient nu se potrivește cu „{0}”.', [_query]),
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.textMuted, fontSize: 16),
            ),
          ),
      ],
    );
  }
}

/// Cardul unui pacient: inițiale, mini-grafic pe 14 zile, indicele pe 7 zile, tendința și motivul pentru care e de urmărit.
class PatientCard extends StatelessWidget {
  const PatientCard({super.key, required this.summary, this.onOpen, this.selected = false});

  final PatientSummary summary;

  /// Ce face apăsarea (pe tabletă: alege pacientul); implicit deschide detaliul pe tot ecranul.
  final VoidCallback? onOpen;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    final s = summary;
    final p = s.patient;
    final values = [for (final v in s.daily) ?v];
    final sev = s.mean7 == null ? null : Severity.fromIndex(s.mean7!.round());
    // „Stabil” se spune doar despre tremorul măsurat cu mănușa.
    final calm = switch ((s.mean7, s.adherence7)) {
      (null, null) => null,
      (null, final adherence?) => tr('aderență {0} %', [adherence]),
      (_, null) => tr('stabil'),
      (_, final adherence?) => tr('stabil · aderență {0} %', [adherence]),
    };
    return AppCard(
      padding: EdgeInsets.zero,
      color: selected ? AppColors.accentSoft : null,
      child: InkWell(
        borderRadius: BorderRadius.circular(AppSizes.radius),
        onTap: onOpen ?? () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => PatientDetailScreen(patient: p))),
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 14, 12, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Avatar(
                    initials: p.initials,
                    size: 46,
                    background: s.needsAttention ? AppColors.warningBg : null,
                    foreground: s.needsAttention ? AppColors.warningFg : null,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        FitWords.text(
                          p.nameAndAge.replaceFirst('${p.age} ', '${p.age}\u00A0'),
                          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                        ),
                        FitWords.text(tr(p.diagnosis), style: TextStyle(fontSize: 15, color: AppColors.textMuted)),
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right_rounded, size: 28, color: AppColors.mutedDot),
                ],
              ),
              const SizedBox(height: 12),
              if (sev == null)
                Text(
                  s.risks.containsKey(RiskFlag.silent) ? tr('Fără date recente') : tr('Doar teste făcute cu telefonul'),
                  style: TextStyle(fontSize: 16, color: AppColors.textMuted),
                )
              else
                LayoutBuilder(
                  builder: (context, c) {
                    final numbers = Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Semantics(
                          label: tr('Indice mediu: {0}', [s.mean7!.round()]),
                          excludeSemantics: true,
                          child: Text.rich(
                            TextSpan(
                              text: '${s.mean7!.round()}',
                              children: [
                                TextSpan(
                                  text: '\u00A0${tr('din 100')}',
                                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, letterSpacing: 0, color: AppColors.textMuted),
                                ),
                              ],
                            ),
                            style: const TextStyle(
                              fontSize: 32,
                              height: 1.1,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.8,
                              fontFeatures: tabular,
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            SeverityChip(sev),
                            if (s.delta7 != null) DeltaBadge(percent: s.delta7!, showWord: false),
                          ],
                        ),
                      ],
                    );
                    if (values.length < 2) return numbers;
                    final chart = TrendChart(values: values, threshold: p.threshold, height: 50, semanticsLabel: tr('Tendința pe 14 zile'));
                    return AdaptiveRow.columns(context, c.maxWidth, 150) < 2
                        ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 8, children: [numbers, chart])
                        : Row(
                            children: [
                              Expanded(child: numbers),
                              const SizedBox(width: 12),
                              Expanded(child: chart),
                            ],
                          );
                  },
                ),
              const SizedBox(height: 8),
              if (!s.needsAttention) ...[
                if (calm != null) FitWords.text(calm, style: TextStyle(fontSize: 15, color: AppColors.textMuted)),
              ] else
                for (final MapEntry(key: flag, value: reason) in s.risks.entries)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(riskIcon(flag), size: 19, color: flag == RiskFlag.impact ? AppColors.badFg : AppColors.warningFg),
                        const SizedBox(width: 6),
                        Expanded(
                          child: FitWords.text(
                            reason,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: flag == RiskFlag.impact ? AppColors.badFg : AppColors.warningFg,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              if (s.lastData != null && !s.needsAttention)
                FitWords.text(
                  tr('ultimele date: {0}', [Fmt.dayAndTime(s.lastData!)]),
                  style: TextStyle(fontSize: 13, color: AppColors.textMuted),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

IconData riskIcon(RiskFlag flag) => switch (flag) {
  RiskFlag.impact => Symbols.emergency_rounded,
  RiskFlag.overThreshold => Symbols.error_rounded,
  RiskFlag.worsening => Symbols.trending_up_rounded,
  RiskFlag.lowAdherence => Symbols.medication_rounded,
  RiskFlag.silent => Symbols.sensors_off_rounded,
};
