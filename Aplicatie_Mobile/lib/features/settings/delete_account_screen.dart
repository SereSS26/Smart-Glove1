import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../app.dart' show showMessage;
import '../../auth/auth.dart';
import '../../core/fit_words.dart';
import '../../core/leave_guard.dart';
import '../../core/theme.dart';
import '../../l10n/messages.dart';
import '../../services/feedback.dart';
import '../../state/providers.dart';
import '../../ui/ui.dart';
import '../auth/register_screen.dart';

/// Ștergerea definitivă a contului și a datelor, de pe server și de pe acest telefon.
class DeleteAccountScreen extends ConsumerStatefulWidget {
  const DeleteAccountScreen({super.key});

  @override
  ConsumerState<DeleteAccountScreen> createState() => _DeleteAccountScreenState();
}

class _DeleteAccountScreenState extends ConsumerState<DeleteAccountScreen> {
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _delete(bool demo) async {
    FocusManager.instance.primaryFocus?.unfocus();
    if (!demo && _password.text.isEmpty) {
      setState(() => _error = tr('Scrie parola contului.'));
      return;
    }
    final ok = await confirmDialog(
      context,
      title: demo ? tr('Ștergi datele demonstrative?') : tr('Ștergi contul definitiv?'),
      body: tr('Nu se mai poate recupera nimic.'),
      confirmLabel: tr('Șterge tot'),
      danger: true,
    );
    if (!ok || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final navigator = Navigator.of(context);
    try {
      await ref.read(authProvider.notifier).deleteAccount(_password.text);
      navigator.popUntil((r) => r.isFirst);
      showMessage(demo ? tr('Datele demonstrative au fost șterse.') : tr('Contul și datele tale au fost șterse.'));
    } on AuthException catch (e) {
      Haptics.medium();
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    final user = ref.watch(authProvider);
    if (user == null) return const Scaffold();
    return PopScope(
      canPop: !_busy,
      child: AuthFormPage(
        title: user.isDemo ? tr('Șterge datele demonstrative') : tr('Șterge contul'),
        intro: user.isDemo
            ? tr('Se șterg sesiunile, testele și medicamentele inventate de pe acest telefon.')
            : tr('Se șterg de pe server și de pe acest telefon:'),
        children: [
          if (!user.isDemo) ...[
            for (final item
                in user.isPatient
                    ? [
                        tr('profilul și codul pentru medic'),
                        tr('sesiunile, testele și stările ON / OFF'),
                        tr('medicamentele, dozele și reminderele'),
                        tr('accesul tuturor medicilor'),
                      ]
                    : [tr('profilul și datele de verificare'), tr('legăturile cu pacienții; datele lor rămân în conturile lor')])
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Symbols.close_rounded, size: 22, color: AppColors.recording),
                    const SizedBox(width: 10),
                    Expanded(child: FitWords.text(item, style: const TextStyle(fontSize: 17, height: 1.3))),
                  ],
                ),
              ),
            if (user.isPatient)
              Text(
                tr('Dacă vrei să păstrezi istoricul, descarcă întâi raportul PDF sau CSV din Istoric.'),
                style: TextStyle(fontSize: 16, height: 1.35, color: AppColors.textMuted),
              ),
            LabeledField(
              label: tr('Parola contului'),
              child: PasswordField(
                controller: _password,
                textInputAction: TextInputAction.done,
                autofillHints: const [AutofillHints.password],
              ),
            ),
          ],
          FormError(_error),
          GradientButton(
            label: _busy ? tr('Se șterge…') : (user.isDemo ? tr('Șterge datele') : tr('Șterge contul definitiv')),
            icon: Symbols.delete_forever_rounded,
            danger: true,
            onPressed: _busy ? null : () => _delete(user.isDemo),
          ),
        ],
      ),
    );
  }
}
