import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../l10n/messages.dart';
import '../../app.dart';
import '../../core/fit_words.dart';
import '../../core/leave_guard.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/prescription_parser.dart';
import '../../data/medication_repository.dart';
import '../../state/reminder_providers.dart';
import '../../ui/ui.dart';
import '../reminders/exact_alarm_prompt.dart';
import '../reminders/medication_form.dart';

/// „Verifică medicamentele”: după scanare sau import, nimic nu se salvează fără acest ecran.
class ReviewMedicationsScreen extends ConsumerStatefulWidget {
  const ReviewMedicationsScreen({super.key, required this.found, this.originLabel, this.dictated = false});

  final List<ParsedMed> found;
  final String? originLabel;

  /// Spus asistentului, nu citit de pe hârtie.
  final bool dictated;

  @override
  ConsumerState<ReviewMedicationsScreen> createState() => _ReviewMedicationsScreenState();
}

class _ReviewMedicationsScreenState extends ConsumerState<ReviewMedicationsScreen> {
  late final _meds = [for (var i = 0; i < widget.found.length; i++) widget.found[i].toMedication(color: i)];
  late final _keep = List<bool>.filled(widget.found.length, true);
  bool _saving = false;
  String? _error;

  int get _count => [
    for (var i = 0; i < _meds.length; i++)
      if (_keep[i]) i,
  ].length;

  bool get _valid {
    for (var i = 0; i < _meds.length; i++) {
      if (_keep[i] && (_meds[i].name.isEmpty || _meds[i].times.isEmpty)) return false;
    }
    return _count > 0;
  }

  Future<void> _save() async {
    if (_saving || !_valid) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final chosen = [
      for (var i = 0; i < _meds.length; i++)
        if (_keep[i]) (_meds[i].hasStock && _meds[i].packSize <= 0 ? _meds[i].copyWith(packSize: 30) : _meds[i]),
    ];
    try {
      if (!await confirmMedicationSchedule(context, chosen) || !mounted) return;
      await ref.read(remindersActionsProvider).saveAll(chosen);
      if (!mounted) return;
      await askExactAlarms(context, ref);
      if (!mounted) return;
      Navigator.of(context).popUntil((r) => r.isFirst);
      ref.read(patientTabProvider.notifier).go(Tabs.reminders);
      showMessage(chosen.length == 1 ? tr('Am adăugat {0}.', [chosen.first.title]) : tr('Am adăugat {0} medicamente.', [chosen.length]));
    } catch (e) {
      if (mounted) {
        setState(() => _error = e is MedicationSaveException ? e.message : tr('Nu am putut salva medicamentele. Încearcă din nou.'));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    final n = widget.found.length;
    return LeaveGuard(
      active: !_saving,
      title: tr('Ieși fără să adaugi medicamentele?'),
      body: tr('Ce am citit și ce ai completat aici se pierde.'),
      leaveLabel: tr('Nu le adăuga'),
      child: Scaffold(
        body: SafeArea(
          child: ListView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.fromLTRB(AppSizes.pagePadding, 16, AppSizes.pagePadding, 32),
            children: [
              BackHeader(
                title: widget.dictated
                    ? tr('Verifică medicamentul')
                    : n == 1
                    ? tr('Am găsit un medicament')
                    : tr('Am găsit {0} medicamente', [n]),
                subtitle: widget.originLabel == null
                    ? tr('Confirmă denumirea, nota și programul înainte de salvare.')
                    : tr('Citit din {0}. Confirmă denumirea și programul.', [widget.originLabel]),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppColors.warningBg,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: AppColors.warningBorder),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Symbols.visibility_rounded, color: AppColors.warningFg),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FitWords.text(
                        widget.dictated
                            ? tr('Aplicația poate auzi greșit. Compară numele, miligramele și orele cu rețeta.')
                            : tr(
                                'Aplicația poate citi greșit. Confirmă denumirea cu cutia și administrarea cu rețeta. Nu completăm automat orele.{0}',
                                [''],
                              ),
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.warningFg, height: 1.35),
                      ),
                    ),
                  ],
                ),
              ),
              for (var i = 0; i < n; i++) ...[
                const SizedBox(height: 14),
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      MergeSemantics(
                        child: Row(
                          children: [
                            Checkbox(value: _keep[i], onChanged: (v) => setState(() => _keep[i] = v ?? false)),
                            Expanded(
                              child: FitWords.text(
                                _keep[i] ? tr('Îl adaug') : tr('Nu îl adaug'),
                                style: TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w800,
                                  color: _keep[i] ? AppColors.text : AppColors.textMuted,
                                ),
                              ),
                            ),
                            PillAvatar(color: _meds[i].swatch, size: 36),
                          ],
                        ),
                      ),
                      Visibility(
                        visible: _keep[i],
                        maintainState: true,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            MedicationFields(
                              initial: _meds[i],
                              uncertain: widget.found[i].uncertain,
                              compact: true,
                              onChanged: (m) => setState(() => _meds[i] = m),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              widget.dictated
                                  ? tr('Am auzit: „{0}”', [widget.found[i].source.trim()])
                                  : tr('Citit din: „{0}”', [widget.found[i].source.trim()]),
                              style: TextStyle(fontSize: 14, color: AppColors.textMuted, fontStyle: FontStyle.italic),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(_error!, style: TextStyle(color: AppColors.badFg, fontSize: 17)),
                  ),
                ),
              const SizedBox(height: 24),
              if (!_valid)
                Padding(
                  padding: EdgeInsets.only(bottom: 12),
                  child: Text(
                    tr('Completează denumirea și fiecare oră pentru medicamentele pe care le adaugi.'),
                    style: TextStyle(fontSize: 17),
                  ),
                ),
              GradientButton(
                label: _saving
                    ? tr('Se salvează…')
                    : _count == 1
                    ? tr('Salvează medicamentul')
                    : tr('Salvează {0} medicamente', [_count]),
                icon: Symbols.check_rounded,
                onPressed: _valid && !_saving ? _save : null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Deschide verificarea, sau spune clar că nu s-a găsit nimic.
Future<void> openReview(BuildContext context, String text, {VoidCallback? onNothing}) async {
  final found = parsePrescription(text);
  if (found.isEmpty) {
    if (onNothing != null) {
      onNothing();
    } else {
      showMessage(tr('Nu am găsit niciun medicament în text. Verifică textul sau adaugă manual.'));
    }
    return;
  }
  await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ReviewMedicationsScreen(found: found)));
}
