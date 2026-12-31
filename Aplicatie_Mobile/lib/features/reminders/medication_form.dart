import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../l10n/messages.dart';
import '../../app.dart';
import '../../core/fit_words.dart';
import '../../core/format.dart';
import '../../core/leave_guard.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/medications.dart';
import '../../data/medication_repository.dart';
import '../../state/reminder_providers.dart';
import '../../ui/ui.dart';
import 'exact_alarm_prompt.dart';

/// Ora se scrie numeric; nu cere rotirea precisă a unui cadran.
Future<String?> pickTime(BuildContext context, String initial) async {
  final (h, m) = parseHm(initial);
  final t = await showTimePicker(
    context: context,
    initialTime: TimeOfDay(hour: h, minute: m),
    initialEntryMode: TimePickerEntryMode.input,
    helpText: tr('Ora din programul tău'),
    cancelText: tr('Renunță'),
    confirmText: tr('Gata'),
    builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true), child: child!),
  );
  return t == null ? null : hm(t.hour, t.minute);
}

/// Nicio oră nu este completată automat. Sloturile goale trebuie alese explicit.
class MedicationFields extends StatefulWidget {
  const MedicationFields({super.key, required this.initial, required this.onChanged, this.uncertain = const {}, this.compact = false});
  final Medication initial;
  final ValueChanged<Medication> onChanged;
  final Set<String> uncertain;
  final bool compact;
  @override
  State<MedicationFields> createState() => _MedicationFieldsState();
}

class _MedicationFieldsState extends State<MedicationFields> {
  late Medication _m = widget.initial;
  late final _name = TextEditingController(text: _m.name);
  late final _strength = TextEditingController(text: _m.strength);
  late final _note = TextEditingController(text: _m.note);
  late final List<String?> _slots = _m.times.isEmpty ? [null] : [..._m.times];
  String? _timeError;

  @override
  void dispose() {
    _name.dispose();
    _strength.dispose();
    _note.dispose();
    super.dispose();
  }

  void _set(Medication m) {
    setState(() => _m = m);
    widget.onChanged(m);
  }

  void _scheduleChanged() => _set(_m.copyWith(times: _slots.any((t) => t == null) ? [] : sortTimes(_slots.cast<String>())));
  void _frequency(int n) {
    setState(() {
      if (n < _slots.length) {
        _slots.removeRange(n, _slots.length);
      }
      while (_slots.length < n) {
        _slots.add(null);
      }
      _timeError = null;
    });
    _scheduleChanged();
  }

  Future<void> _time(int i) async {
    final chosen = await pickTime(context, _slots[i] ?? '08:00');
    if (!mounted || chosen == null) return;
    if (_slots.asMap().entries.any((e) => e.key != i && e.value == chosen)) {
      setState(() => _timeError = tr('Ora {0} este deja aleasă. Pune o oră diferită.', [chosen]));
      return;
    }
    setState(() {
      _slots[i] = chosen;
      _timeError = null;
    });
    _scheduleChanged();
  }

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.uncertain.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Row(
              children: [
                Tooltip(
                  message: tr('Citit nesigur: verifică cu rețeta'),
                  child: Icon(Symbols.info_rounded, color: AppColors.warningFg),
                ),
                const SizedBox(width: 8),
                Expanded(child: Text(tr('Verifică datele citite și completează ce lipsește.'), style: TextStyle(fontSize: 17))),
              ],
            ),
          ),
        LabeledField(
          label: tr('Denumirea medicamentului'),
          hint: tr('verifică denumirea de pe cutie sau rețetă'),
          child: TextField(
            key: const ValueKey('medication-name'),
            controller: _name,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.next,
            decoration: InputDecoration(hintText: tr('ex. Madopar')),
            onChanged: (v) => _set(_m.copyWith(name: v.trim())),
          ),
        ),
        LabeledField(
          label: tr('Concentrația'),
          hint: tr('opțional, exact cum scrie pe cutie'),
          child: TextField(
            key: const ValueKey('medication-strength'),
            controller: _strength,
            textInputAction: TextInputAction.next,
            decoration: InputDecoration(hintText: tr('ex. 250 mg')),
            onChanged: (v) => _set(_m.copyWith(strength: v.trim())),
          ),
        ),
        LabeledField(
          label: tr('Notă'),
          hint: tr('opțional, ex. „după masă”'),
          child: TextField(
            key: const ValueKey('medication-note'),
            controller: _note,
            minLines: 1,
            maxLines: 3,
            textInputAction: TextInputAction.done,
            onChanged: (v) => _set(_m.copyWith(note: v.trim())),
          ),
        ),
        FieldLabel(tr('De câte ori pe zi?'), hint: tr('alege frecvența din programul prescris')),
        Wrap(
          spacing: 12,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            StepperField(
              value: '${_slots.length}',
              minusLabel: tr('Mai puține administrări pe zi'),
              plusLabel: tr('Mai multe administrări pe zi'),
              onMinus: _slots.length > 1 ? () => _frequency(_slots.length - 1) : null,
              onPlus: _slots.length < 8 ? () => _frequency(_slots.length + 1) : null,
            ),
            Text(_slots.length == 1 ? tr('o dată pe zi') : tr('de {0} ori pe zi', [_slots.length]), style: const TextStyle(fontSize: 18)),
          ],
        ),
        FieldLabel(tr('La ce ore?'), hint: tr('completează fiecare oră; aplicația nu alege ore în locul tău')),
        for (var i = 0; i < _slots.length; i++) ...[
          OutlinedButton.icon(
            onPressed: () => _time(i),
            icon: const Icon(Symbols.schedule_rounded),
            label: FitWords.text(tr('Administrarea {0}: {1}', [i + 1, _slots[i] ?? tr('Alege ora')]), textAlign: TextAlign.center),
          ),
          const SizedBox(height: 10),
        ],
        if (_timeError != null)
          Semantics(
            liveRegion: true,
            child: Text(_timeError!, style: TextStyle(color: AppColors.badFg, fontSize: 17)),
          ),
        const SizedBox(height: 8),
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: FitWords.text(tr('Doza și forma (opțional)'), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          subtitle: Text(_m.doseShort),
          initiallyExpanded: _m.hasDose,
          children: [
            FitWords.text(tr('Dacă nu completezi doza, reminderul va spune „conform rețetei”.'), style: TextStyle(fontSize: 17)),
            SwitchRow(
              title: tr('Completez cantitatea unei administrări'),
              value: _m.hasDose,
              onChanged: (on) => _set(_m.copyWith(dose: on ? 1 : 0)),
            ),
            if (_m.hasDose) ...[
              FieldLabel(tr('Cantitatea unei administrări')),
              StepperField(
                value: Fmt.qty(_m.dose),
                minusLabel: tr('Cantitate mai mică'),
                plusLabel: tr('Cantitate mai mare'),
                onMinus: _m.dose > _m.form.step ? () => _set(_m.copyWith(dose: _m.dose - _m.form.step)) : null,
                onPlus: _m.dose < 99 ? () => _set(_m.copyWith(dose: _m.dose + _m.form.step)) : null,
              ),
              FieldLabel(tr('Forma')),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final form in MedForm.values)
                    ToggleChip(
                      label: form.label,
                      selected: _m.form == form,
                      onTap: () => _set(_m.copyWith(form: form, dose: (_m.hasDose && form.step >= 1) ? _m.dose.ceilToDouble() : _m.dose)),
                    ),
                ],
              ),
            ],
          ],
        ),
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: Text(tr('Stoc (opțional)'), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          subtitle: Text(_m.hasStock ? tr('{0} bucăți', [Fmt.stock(_m.stock)]) : tr('Necompletat')),
          initiallyExpanded: _m.hasStock && !widget.compact,
          children: [
            SwitchRow(
              title: tr('Vreau să urmăresc stocul'),
              value: _m.hasStock,
              onChanged: (on) => _set(_m.copyWith(stock: on ? 0 : -1)),
            ),
            if (_m.hasStock) ...[
              FieldLabel(tr('Câte unități ai acum?')),
              StepperField(
                value: Fmt.stock(_m.stock),
                minusLabel: tr('Mai puține în stoc'),
                plusLabel: tr('Mai multe în stoc'),
                onMinus: _m.stock > 0 ? () => _set(_m.copyWith(stock: (_m.stock - 1).clamp(0, double.infinity))) : null,
                onPlus: () => _set(_m.copyWith(stock: _m.stock + 1)),
              ),
              if (!_m.hasDose)
                Padding(
                  padding: EdgeInsets.symmetric(vertical: 10),
                  child: Text(
                    tr('Stocul nu se scade automat cât timp cantitatea unei administrări nu este completată.'),
                    style: TextStyle(fontSize: 17),
                  ),
                ),
            ],
          ],
        ),
      ],
    );
  }
}

/// Ultima verificare este comună pentru manual, rețetă, cutie și cod.
Future<bool> confirmMedicationSchedule(BuildContext context, List<Medication> meds) async =>
    await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        scrollable: true,
        title: Text(tr('Verifică înainte de salvare')),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(tr('Confirmă denumirea și programul pe care le-ai ales. Urmează indicațiile din rețetă.')),
            for (final m in meds)
              Padding(
                padding: const EdgeInsets.only(top: 18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(m.title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 20)),
                    Text(
                      tr('{0} pe zi · {1}', [
                        m.times.length == 1 ? tr('O dată') : tr('De {0} ori', [m.times.length]),
                        m.times.join(', '),
                      ]),
                    ),
                    Text(tr('Cantitate: {0}', [m.doseShort])),
                    if (m.note.isNotEmpty) Text(tr('Notă: {0}', [m.note])),
                    Text(m.hasStock ? tr('Stoc: {0}', [Fmt.stock(m.stock)]) : tr('Stoc necompletat')),
                  ],
                ),
              ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('Înapoi la editare'))),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(tr('Confirmă și salvează'), textAlign: TextAlign.center),
          ),
        ],
      ),
    ) ??
    false;

class MedicationEditScreen extends ConsumerStatefulWidget {
  const MedicationEditScreen({super.key, this.medication});
  final Medication? medication;
  @override
  ConsumerState<MedicationEditScreen> createState() => _MedicationEditScreenState();
}

class _MedicationEditScreenState extends ConsumerState<MedicationEditScreen> {
  @override
  void initState() {
    super.initState();
    _initial; // Valorile de la deschidere, înainte de orice modificare.
  }

  late Medication _m =
      widget.medication ?? Medication(name: '', dose: 0, stock: -1, packSize: 30, times: const [], createdAt: DateTime.now());
  bool _saving = false;
  String? _error;
  late final _initial = '${_m.toRow()}';
  bool get _valid => _m.name.trim().isNotEmpty && _m.times.isNotEmpty;
  Future<void> _save() async {
    if (_saving || !_valid) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final toSave = (_m.hasStock && _m.packSize <= 0) ? _m.copyWith(packSize: 30) : _m;
      if (!await confirmMedicationSchedule(context, [toSave]) || !mounted) return;
      await ref.read(remindersActionsProvider).save(toSave);
      if (!mounted) return;
      await askExactAlarms(context, ref);
      if (!mounted) return;
      Navigator.of(context).pop();
      showMessage(widget.medication == null ? tr('{0} a fost adăugat.', [_m.title]) : tr('Am salvat {0}.', [_m.title]));
    } catch (e) {
      if (mounted) setState(() => _error = e is MedicationSaveException ? e.message : tr('Nu am putut salva. Încearcă din nou.'));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _delete() async {
    if (_saving) return;
    final ok = await confirmDialog(
      context,
      title: tr('Ștergi {0}?', [_m.title]),
      body: tr('Dispar programul și dozele bifate ale acestui medicament.'),
      confirmLabel: tr('Șterge'),
      danger: true,
    );
    if (!ok || !mounted) return;
    setState(() => _saving = true);
    try {
      await ref.read(remindersActionsProvider).delete(_m);
      if (mounted) Navigator.of(context).pop();
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = tr('Nu am putut șterge medicamentul.');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    return UnsavedGuard(
      changed: !_saving && '${_m.toRow()}' != _initial,
      child: Scaffold(
        body: SafeArea(
          child: ListView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
            children: [
              BackHeader(title: widget.medication == null ? tr('Medicament nou') : tr('Editează medicamentul')),
              MedicationFields(initial: _m, onChanged: (m) => setState(() => _m = m)),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(_error!, style: TextStyle(color: AppColors.badFg, fontSize: 17)),
                  ),
                ),
              const SizedBox(height: 24),
              GradientButton(
                label: _saving ? tr('Se salvează…') : tr('Salvează'),
                icon: Symbols.check_rounded,
                onPressed: _valid && !_saving ? _save : null,
              ),
              if (!_valid)
                Padding(
                  padding: EdgeInsets.only(top: 10),
                  child: Text(tr('Completează denumirea și fiecare oră înainte de salvare.'), style: TextStyle(fontSize: 17)),
                ),
              if (widget.medication != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: TextButton.icon(
                    style: TextButton.styleFrom(minimumSize: const Size.fromHeight(AppSizes.touchTarget), foregroundColor: AppColors.badFg),
                    onPressed: _saving ? null : _delete,
                    icon: const Icon(Symbols.delete_rounded),
                    label: Text(tr('Șterge medicamentul')),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
