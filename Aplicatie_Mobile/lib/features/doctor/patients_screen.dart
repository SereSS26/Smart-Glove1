import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../l10n/messages.dart';
import '../../app.dart' show showMessage;
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/clinic_repository.dart';
import '../../state/clinic_providers.dart';
import '../../state/providers.dart';
import '../../ui/ui.dart';
import '../settings/account_widgets.dart';
import 'patient_detail_screen.dart';

/// Lista pacienților medicului: cei care necesită atenție primii, fiecare cu motivul.
class PatientsScreen extends ConsumerStatefulWidget {
  const PatientsScreen({super.key});

  @override
  ConsumerState<PatientsScreen> createState() => _PatientsScreenState();
}

class _PatientsScreenState extends ConsumerState<PatientsScreen> {
  String _query = '';
  ClinicPatient? _selected;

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

  /// Pacientul își vede codul în Setări › Profil; medicul îl scrie aici.
  Future<void> _addPatient(BuildContext context) async {
    final added = await showDialog<bool>(context: context, builder: (_) => const _AddPatientDialog());
    if (added == true) {
      ref.invalidate(patientSummariesProvider);
      ref.invalidate(clinicPatientsProvider);
      showMessage(tr('Pacientul a fost adăugat.'));
    }
  }

  Widget _list(BuildContext context, {required bool wide}) {
    final user = ref.watch(authProvider);
    final async = ref.watch(patientSummariesProvider);
    final all = async.value ?? const <PatientSummary>[];
    final q = _query.trim().toLowerCase();
    final shown = q.isEmpty ? all : all.where((s) => s.patient.name.toLowerCase().contains(q)).toList();
    final attention = shown.where((s) => s.needsAttention).toList();
    final others = shown.where((s) => !s.needsAttention).toList();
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
                  Text((largeText ? user?.shortName : user?.name) ?? '', style: const TextStyle(fontSize: 25, fontWeight: FontWeight.w800)),
                ],
              ),
            ),
            if (user != null && !largeText) Avatar(initials: user.initials, size: 48),
          ],
        ),
        const SizedBox(height: 14),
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
        if (ref.watch(clinicProvider).canLink) ...[
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: () => _addPatient(context),
            icon: const Icon(Symbols.person_add_rounded),
            label: Text(tr('Adaugă pacient cu codul lui')),
          ),
        ],
        const SizedBox(height: 12),
        TextField(
          onChanged: (v) => setState(() => _query = v),
          style: const TextStyle(fontSize: 17),
          decoration: InputDecoration(hintText: tr('Caută pacient…'), prefixIcon: Icon(Symbols.search_rounded)),
        ),
        if (async.isLoading && all.isEmpty)
          const Padding(
            padding: EdgeInsets.all(40),
            child: Center(child: CircularProgressIndicator()),
          ),
        if (async.hasError)
          AppCard(
            child: EmptyState(
              icon: Symbols.cloud_off_rounded,
              text: tr('Nu am putut încărca pacienții. Verifică internetul și încearcă din nou.'),
              actionLabel: tr('Încearcă din nou'),
              onAction: () => ref.invalidate(patientSummariesProvider),
            ),
          ),
        if (!async.isLoading && !async.hasError && all.isEmpty)
          AppCard(
            child: EmptyState(
              icon: Symbols.group_rounded,
              text: tr('Nu ai pacienți în listă. Cere pacientului codul din Setări › Profil.'),
              actionLabel: ref.watch(clinicProvider).canLink ? tr('Adaugă pacient') : null,
              onAction: () => _addPatient(context),
            ),
          ),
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
                  child: Text(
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
    final subtitle = s.reasons.isNotEmpty
        ? s.reasons.join(' · ')
        : (p.local
              ? tr('date de pe acest telefon')
              : (s.adherence7 == null ? tr('stabil') : tr('stabil · aderență {0} %', [s.adherence7])));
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
                        Text(p.nameAndAge, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                        Text(p.diagnosis, style: TextStyle(fontSize: 14, color: AppColors.textMuted)),
                      ],
                    ),
                  ),
                  Icon(Symbols.chevron_right_rounded, color: AppColors.textMuted),
                ],
              ),
              const SizedBox(height: 10),
              if (values.length >= 2)
                TrendChart(values: values, threshold: p.threshold, height: 44, semanticsLabel: tr('Tendința pe 14 zile'))
              else
                Text(tr('Fără date recente'), style: TextStyle(fontSize: 16, color: AppColors.textMuted)),
              if (s.mean7 != null) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      tr('Indice mediu: {0}', [s.mean7!.round()]),
                      style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800, fontFeatures: tabular),
                    ),
                    SeverityChip(sev!),
                  ],
                ),
              ],
              const SizedBox(height: 8),
              Row(
                children: [
                  if (s.needsAttention) ...[
                    Icon(Symbols.error_rounded, size: 18, color: AppColors.warningFg, fill: 1),
                    const SizedBox(width: 6),
                  ],
                  Expanded(
                    child: Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: s.needsAttention ? FontWeight.w700 : FontWeight.w400,
                        color: s.needsAttention ? AppColors.warningFg : AppColors.textMuted,
                      ),
                    ),
                  ),
                  if (s.delta7 != null && MediaQuery.textScalerOf(context).scale(16) <= 22) DeltaBadge(percent: s.delta7!, showWord: false),
                ],
              ),
              if (s.delta7 != null && MediaQuery.textScalerOf(context).scale(16) > 22)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: DeltaBadge(percent: s.delta7!, showWord: false),
                  ),
                ),
              if (s.lastData != null && !s.needsAttention)
                Text(tr('ultimele date: {0}', [Fmt.dayAndTime(s.lastData!)]), style: TextStyle(fontSize: 13, color: AppColors.textMuted)),
            ],
          ),
        ),
      ),
    );
  }
}

class _AddPatientDialog extends ConsumerStatefulWidget {
  const _AddPatientDialog();

  @override
  ConsumerState<_AddPatientDialog> createState() => _AddPatientDialogState();
}

class _AddPatientDialogState extends ConsumerState<_AddPatientDialog> {
  final _code = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(clinicProvider).linkPatient(_code.text);
      if (mounted) Navigator.pop(context, true);
    } on ClinicException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    return AlertDialog(
      title: Text(tr('Adaugă pacient')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            tr('Pacientul găsește codul în aplicația lui, la Setări › Profil.'),
            style: TextStyle(fontSize: 16, color: AppColors.textMuted),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _code,
            autofocus: true,
            textCapitalization: TextCapitalization.characters,
            autocorrect: false,
            style: const TextStyle(fontSize: 22, letterSpacing: 2, fontWeight: FontWeight.w800),
            decoration: InputDecoration(labelText: tr('Codul pacientului'), hintText: 'K7P-3QX', errorText: _error, errorMaxLines: 3),
            onSubmitted: (_) => _submit(),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.pop(context, false), child: Text(tr('Renunță'))),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size(120, 52)),
          onPressed: _busy ? null : _submit,
          child: Text(_busy ? tr('Se caută…') : tr('Adaugă')),
        ),
      ],
    );
  }
}
