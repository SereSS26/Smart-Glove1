import '../../l10n/messages.dart';
import '../../core/format.dart';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../app.dart';
import '../../core/leave_guard.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/medications.dart';
import '../../state/reminder_providers.dart';
import '../../ui/ui.dart';
import 'exact_alarm_prompt.dart';
import 'medication_form.dart';

String get testReminderTitle => tr('Evaluare completă');

/// Adaugă sau editează un reminder de test ori unul simplu.
class ReminderEditScreen extends ConsumerStatefulWidget {
  const ReminderEditScreen({super.key, this.reminder, this.kind = ReminderKind.other});

  final ReminderItem? reminder;
  final ReminderKind kind;

  @override
  ConsumerState<ReminderEditScreen> createState() => _ReminderEditScreenState();
}

class _ReminderEditScreenState extends ConsumerState<ReminderEditScreen> {
  late ReminderItem _r =
      widget.reminder ??
      ReminderItem(
        kind: widget.kind,
        title: widget.kind == ReminderKind.test ? testReminderTitle : '',
        time: widget.kind == ReminderKind.test ? '09:00' : '18:00',
      );
  late final _title = TextEditingController(text: _r.title);

  @override
  void initState() {
    super.initState();
    _initial; // Valorile de la deschidere, înainte de orice modificare.
  }

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  late final _initial = _r;
  bool _busy = false;
  bool get _changed => _r.title.trim() != _initial.title.trim() || _r.time != _initial.time || !listEquals(_r.days, _initial.days);
  bool get _test => _r.kind == ReminderKind.test;
  bool get _valid => _r.title.trim().isNotEmpty && _r.days.isNotEmpty;

  Future<void> _save() async {
    if (_busy || !_valid) return;
    setState(() => _busy = true);
    try {
      await ref.read(remindersActionsProvider).saveReminder(_r.copyWith(title: _r.title.trim()));
      if (!mounted) return;
      await askExactAlarms(context, ref);
      if (!mounted) return;
      Navigator.of(context).pop();
      showMessage(tr('Reminderul „{0}” sună la {1}, {2}.', [_r.title.trim(), _r.time, _r.daysLabel]));
    } catch (_) {
      if (mounted) {
        setState(() => _busy = false);
        showMessage(tr('Nu am putut salva. Încearcă din nou.'));
      }
    }
  }

  Future<void> _delete() async {
    if (_busy) return;
    final ok = await confirmDialog(
      context,
      title: tr('Ștergi acest reminder?'),
      body: _r.title.trim(),
      confirmLabel: tr('Șterge'),
      danger: true,
    );
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref.read(remindersActionsProvider).deleteReminder(_r);
      if (!mounted) return;
      Navigator.of(context).pop();
      showMessage(tr('Reminderul a fost șters.'));
    } catch (_) {
      if (mounted) {
        setState(() => _busy = false);
        showMessage(tr('Nu a mers. Încearcă din nou.'));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    final letters = Fmt.weekdayLabels();
    final names = [tr('luni'), tr('marți'), tr('miercuri'), tr('joi'), tr('vineri'), tr('sâmbătă'), tr('duminică')];
    final editing = widget.reminder != null;
    return UnsavedGuard(
      changed: _changed && !_busy,
      child: Scaffold(
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(AppSizes.pagePadding, 16, AppSizes.pagePadding, 32),
            children: [
              BackHeader(
                title: _test ? tr('Reminder de test') : (editing ? tr('Editează reminderul') : tr('Reminder nou')),
                subtitle: _test ? tr('Te anunță când e timpul pentru evaluarea zilnică (cam 3 minute).') : null,
              ),
              if (!_test) ...[
                LabeledField(
                  label: tr('Ce îți amintim'),
                  child: TextField(
                    controller: _title,
                    textCapitalization: TextCapitalization.sentences,
                    style: const TextStyle(fontSize: 18),
                    decoration: InputDecoration(hintText: tr('ex. Exerciții pentru mâini')),
                    onChanged: (v) => setState(() => _r = _r.copyWith(title: v)),
                  ),
                ),
              ],
              FieldLabel(tr('Ora')),
              OutlineBigButton(
                icon: Symbols.schedule_rounded,
                title: _r.time,
                subtitle: tr('Apasă ca s-o schimbi'),
                onPressed: () async {
                  final t = await pickTime(context, _r.time);
                  if (mounted && t != null) setState(() => _r = _r.copyWith(time: t));
                },
              ),
              FieldLabel(tr('Zilele'), hint: _r.days.isEmpty ? tr('alege cel puțin o zi') : _r.daysLabel),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (var d = 1; d <= 7; d++)
                    ToggleChip(
                      label: letters[d - 1],
                      semanticsLabel: names[d - 1],
                      selected: _r.days.contains(d),
                      onTap: () => setState(
                        () => _r = _r.copyWith(days: _r.days.contains(d) ? (_r.days.toList()..remove(d)) : ([..._r.days, d]..sort())),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 28),
              GradientButton(
                label: _busy ? tr('Se salvează…') : tr('Salvează'),
                icon: Symbols.check_rounded,
                onPressed: _valid && !_busy ? _save : null,
              ),
              if (editing) ...[
                const SizedBox(height: 20),
                TextButton.icon(
                  onPressed: _busy ? null : _delete,
                  style: TextButton.styleFrom(minimumSize: const Size.fromHeight(AppSizes.touchTarget)),
                  icon: Icon(Symbols.delete_rounded, color: AppColors.badFg),
                  label: Text(
                    tr('Șterge reminderul'),
                    style: TextStyle(color: AppColors.badFg, fontSize: 17, fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
