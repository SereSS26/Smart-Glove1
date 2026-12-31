import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../app.dart' show showMessage;
import '../../core/leave_guard.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/emergency_contact.dart';
import '../../l10n/messages.dart';
import '../../state/providers.dart';
import '../../ui/ui.dart';
import '../live/sos_dialog.dart';

/// Numele și telefonul persoanei anunțate după un impact. Același formular la prima pornire și în Setări.
class EmergencyContactForm extends StatefulWidget {
  const EmergencyContactForm({super.key, this.initial, required this.saveLabel, required this.onSave, this.onChanged});

  final EmergencyContact? initial;
  final String saveLabel;
  final ValueChanged<EmergencyContact> onSave;

  /// Ce e scris acum în formular, salvat sau nu.
  final ValueChanged<EmergencyContact>? onChanged;

  @override
  State<EmergencyContactForm> createState() => _EmergencyContactFormState();
}

class _EmergencyContactFormState extends State<EmergencyContactForm> {
  late final _name = TextEditingController(text: widget.initial?.name);
  late final _phone = TextEditingController(text: widget.initial?.phone);
  String? _phoneError;

  EmergencyContact get _contact => EmergencyContact(name: _name.text.trim(), phone: _phone.text.trim());

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  void _changed(_) {
    if (_phoneError != null) setState(() => _phoneError = null);
    widget.onChanged?.call(_contact);
  }

  void _save() {
    if (!_contact.hasPhone) {
      setState(() => _phoneError = tr('Scrie numărul de telefon al persoanei.'));
      return;
    }
    FocusScope.of(context).unfocus();
    widget.onSave(_contact);
  }

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    return AutofillGroup(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LabeledField(
            label: tr('Cum se numește'),
            child: TextField(
              controller: _name,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.next,
              maxLength: 80,
              decoration: InputDecoration(hintText: tr('ex. Maria Popescu'), counterText: ''),
              onChanged: _changed,
            ),
          ),
          LabeledField(
            label: tr('Numărul de telefon'),
            child: TextField(
              controller: _phone,
              keyboardType: TextInputType.phone,
              textInputAction: TextInputAction.done,
              // Numerele se scriu de la stânga la dreapta și în arabă.
              textDirection: TextDirection.ltr,
              maxLength: 20,
              decoration: InputDecoration(hintText: '+40 7xx xxx xxx', counterText: '', errorText: _phoneError, errorMaxLines: 3),
              onChanged: _changed,
              onSubmitted: (_) => _save(),
            ),
          ),
          const SizedBox(height: 20),
          GradientButton(label: widget.saveLabel, icon: Symbols.check_rounded, onPressed: _save),
        ],
      ),
    );
  }
}

/// La ce folosește contactul și ce nu face aplicația singură.
class EmergencyContactHint extends StatelessWidget {
  const EmergencyContactHint({super.key});

  @override
  Widget build(BuildContext context) => Text(
    translationsOf(context)(
      'Dacă mănușa simte un impact brusc, aplicația întreabă „Ești bine?” și pregătește un mesaj de ajutor cu această persoană. Mesajul îl trimiți tu: aplicația nu sună singură. Numărul rămâne pe acest telefon.',
    ),
    style: TextStyle(fontSize: 18, height: 1.4, color: AppColors.textMuted),
  );
}

/// Contactul de urgență, din Setări: schimbare, probă a alertei și ștergere.
class EmergencyContactScreen extends ConsumerStatefulWidget {
  const EmergencyContactScreen({super.key});

  @override
  ConsumerState<EmergencyContactScreen> createState() => _EmergencyContactScreenState();
}

class _EmergencyContactScreenState extends ConsumerState<EmergencyContactScreen> {
  late final _saved = ref.read(emergencyContactProvider);
  late EmergencyContact _draft = _saved ?? const EmergencyContact(name: '', phone: '');

  bool get _changed => _draft.name != (_saved?.name ?? '') || _draft.phone != (_saved?.phone ?? '');

  Future<void> _close(EmergencyContact? contact, String message) async {
    await ref.read(emergencyContactProvider.notifier).set(contact);
    if (!mounted) return;
    Navigator.of(context).pop();
    showMessage(message);
  }

  Future<void> _delete() async {
    final ok = await confirmDialog(
      context,
      title: tr('Ștergi contactul de urgență?'),
      body: tr('Alerta „Ești bine?” va apărea în continuare, dar fără numele persoanei de anunțat.'),
      confirmLabel: tr('Șterge'),
      danger: true,
    );
    if (ok) await _close(null, tr('Contactul de urgență a fost șters.'));
  }

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    return UnsavedGuard(
      changed: _changed,
      child: Scaffold(
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: ListView(
                keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.fromLTRB(AppSizes.pagePadding, 16, AppSizes.pagePadding, 24),
                children: [
                  BackHeader(title: tr('Contact de urgență')),
                  const SizedBox(height: 12),
                  const EmergencyContactHint(),
                  EmergencyContactForm(
                    initial: _saved,
                    saveLabel: tr('Salvează contactul'),
                    onChanged: (contact) => setState(() => _draft = contact),
                    onSave: (contact) => _close(contact, tr('Contactul de urgență a fost salvat.')),
                  ),
                  const SizedBox(height: 10),
                  OutlineBigButton(
                    icon: Symbols.sos_rounded,
                    title: tr('Vezi cum arată alerta'),
                    centered: true,
                    onPressed: () => showSosCheckDialog(context, contact: _draft, patientName: ref.read(authProvider)?.name),
                  ),
                  if (_saved != null) ...[
                    const SizedBox(height: 20),
                    TextButton.icon(
                      style: TextButton.styleFrom(
                        minimumSize: const Size.fromHeight(AppSizes.touchTarget),
                        foregroundColor: AppColors.badFg,
                      ),
                      onPressed: _delete,
                      icon: const Icon(Symbols.delete_rounded),
                      label: Text(tr('Șterge contactul')),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
