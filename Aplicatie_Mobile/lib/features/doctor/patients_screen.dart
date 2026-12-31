import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../l10n/messages.dart';
import '../../app.dart' show showMessage;
import '../../core/fit_words.dart';
import '../../core/format.dart';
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
        if (c.maxWidth < 840) return _list(context, wide: false);
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(width: 400, child: _list(context, wide: true)),
            VerticalDivider(width: 1, color: AppColors.divider),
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
    final largeText = MediaQuery.textScalerOf(context).scale(16) > 22;
    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(clinicPatientsProvider);
        ref.invalidate(patientSummariesProvider);
        await ref.read(patientSummariesProvider.future);
      },
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(AppSizes.pagePadding, 14, AppSizes.pagePadding, 24),
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(Fmt.greeting(DateTime.now()), style: TextStyle(fontSize: 16, color: AppColors.textMuted)),
                    Text(
                      (largeText ? user?.shortName : user?.name) ?? '',
                      style: const TextStyle(fontSize: 25, fontWeight: FontWeight.w800),
                    ),
                  ],
                ),
              ),
              if (user != null && !largeText) Avatar(initials: user.initials, size: 48),
            ],
          ),
          const SizedBox(height: 14),
          if (all.isNotEmpty)
            MetricGrid(
              children: [
                _CountTile(icon: Symbols.group_rounded, value: '${all.length}', label: all.length == 1 ? tr('pacient') : tr('pacienți')),
                _CountTile(
                  icon: Symbols.priority_high_rounded,
                  value: '${all.where((s) => s.needsAttention).length}',
                  label: tr('de urmărit'),
                  warn: all.any((s) => s.needsAttention),
                ),
              ],
            ),
          if (ref.watch(clinicProvider).canLink && all.isNotEmpty) ...[
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _addPatient,
              icon: const Icon(Symbols.person_add_rounded),
              label: Text(tr('Adaugă pacient cu codul lui')),
            ),
          ],
          if (all.length > 1) ...[
            const SizedBox(height: 12),
            Semantics(
              container: true,
              label: tr('Caută pacient…'),
              child: TextField(
                onChanged: (v) => setState(() => _query = v),
                style: const TextStyle(fontSize: 17),
                decoration: InputDecoration(
                  hint: ExcludeSemantics(
                    child: FitWords.text(tr('Caută pacient…'), style: TextStyle(fontSize: 17, color: AppColors.textMuted)),
                  ),
                  prefixIcon: const Icon(Symbols.search_rounded),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                PopupMenuButton<_Order>(
                  tooltip: tr('Ordonează lista'),
                  onSelected: (order) => setState(() => _order = order),
                  itemBuilder: (_) => [
                    for (final order in _Order.values)
                      CheckedPopupMenuItem(value: order, checked: order == _order, height: 52, child: Text(_orderName(order))),
                  ],
                  child: _FilterChip(icon: Symbols.sort_rounded, label: _orderName(_order), selected: false),
                ),
                for (final flag in RiskFlag.values)
                  if (all.where((s) => s.risks.containsKey(flag)).length case final count when count > 0)
                    _FilterChip(
                      icon: filter == flag ? Symbols.check_rounded : riskIcon(flag),
                      label: '${_riskName(flag)} · $count',
                      selected: filter == flag,
                      onTap: () => setState(() => _filter = filter == flag ? null : flag),
                    ),
              ],
            ),
          ],
          if (async.isLoading && !async.hasError && all.isEmpty) ...[
            const SizedBox(height: 16),
            const SkeletonCard(lines: 4),
            const SizedBox(height: 10),
            const SkeletonCard(lines: 4),
          ],
          if (async.hasError) ...[
            const SizedBox(height: 16),
            AppCard(
              child: EmptyState(
                icon: Symbols.cloud_off_rounded,
                text: tr('Nu am putut încărca pacienții. Verifică internetul și încearcă din nou.'),
                actionLabel: tr('Încearcă din nou'),
                onAction: () => ref.invalidate(patientSummariesProvider),
              ),
            ),
          ],
          if (!async.isLoading && !async.hasError && all.isEmpty) ...[
            const SizedBox(height: 16),
            AppCard(
              child: EmptyState(
                icon: Symbols.group_rounded,
                text: tr('Nu ai pacienți în listă. Cere pacientului codul din aplicația lui, de la Setări › Codul pentru medic.'),
                actionLabel: ref.watch(clinicProvider).canLink ? tr('Adaugă pacient') : null,
                onAction: _addPatient,
              ),
            ),
          ],
          if (attention.isNotEmpty) ...[
            Padding(padding: EdgeInsets.fromLTRB(4, 20, 4, 8), child: SectionLabel(tr('Necesită atenție'))),
            for (final s in attention) ...[_card(s, wide), const SizedBox(height: 10)],
          ],
          if (others.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 14, 4, 8),
              child: SectionLabel(attention.isEmpty ? tr('Pacienți') : tr('Ceilalți')),
            ),
            for (final s in others) ...[_card(s, wide), const SizedBox(height: 10)],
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
      ),
    );
  }
}

class _CountTile extends StatelessWidget {
  const _CountTile({required this.icon, required this.value, required this.label, this.warn = false});

  final IconData icon;
  final String value;
  final String label;
  final bool warn;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      color: warn ? AppColors.warningBg : null,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: MediaQuery.textScalerOf(context).scale(17) > 22
          ? Row(
              children: [
                Icon(icon, color: warn ? AppColors.warningFg : AppColors.accentDark, fill: 1),
                const SizedBox(width: 12),
                Text(
                  value,
                  style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800, fontFeatures: tabular),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FitWords.text(
                    label,
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: warn ? AppColors.warningFg : AppColors.textMuted),
                  ),
                ),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, color: warn ? AppColors.warningFg : AppColors.accentDark, fill: 1),
                const SizedBox(height: 4),
                Text(
                  value,
                  style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800, fontFeatures: tabular),
                ),
                const SizedBox(height: 4),
                Text(
                  label,
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: warn ? AppColors.warningFg : AppColors.textMuted),
                ),
              ],
            ),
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
          padding: const EdgeInsets.fromLTRB(14, 14, 10, 14),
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
                        FitWords.text(p.nameAndAge, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                        FitWords.text(tr(p.diagnosis), style: TextStyle(fontSize: 14, color: AppColors.textMuted)),
                      ],
                    ),
                  ),
                  Icon(Symbols.chevron_right_rounded, color: AppColors.textMuted),
                ],
              ),
              const SizedBox(height: 10),
              if (values.length >= 2)
                TrendChart(values: values, threshold: p.threshold, height: 44, semanticsLabel: tr('Tendința pe 14 zile'))
              else if (s.mean7 == null)
                Text(
                  s.risks.containsKey(RiskFlag.silent) ? tr('Fără date recente') : tr('Doar teste făcute cu telefonul'),
                  style: TextStyle(fontSize: 16, color: AppColors.textMuted),
                ),
              if (s.mean7 != null) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    FitWords.text(
                      tr('Indice mediu: {0}', [s.mean7!.round()]),
                      style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800, fontFeatures: tabular),
                    ),
                    SeverityChip(sev!),
                    if (s.delta7 != null) DeltaBadge(percent: s.delta7!, showWord: false),
                  ],
                ),
              ],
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

class _FilterChip extends StatelessWidget {
  const _FilterChip({required this.icon, required this.label, required this.selected, this.onTap});

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final fg = selected ? AppColors.onAccent : AppColors.text;
    final chip = Material(
      color: selected ? AppColors.accent : AppColors.surface,
      shape: StadiumBorder(side: BorderSide(color: selected ? AppColors.accent : AppColors.borderStrong)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(12, 6, 16, 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 20, color: fg),
                const SizedBox(width: 8),
                Flexible(
                  child: FitWords.text(
                    label,
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: fg),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    return onTap == null ? chip : Semantics(button: true, selected: selected, child: chip);
  }
}
