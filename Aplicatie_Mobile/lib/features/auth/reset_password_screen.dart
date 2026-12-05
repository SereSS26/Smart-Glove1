import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/messages.dart';
import '../../auth/auth.dart';
import '../../services/feedback.dart';
import '../../state/providers.dart';
import '../../ui/ui.dart';
import 'register_screen.dart';

/// „Ai uitat parola?”: trimite pe e-mail un link. Deschis pe acest telefon, linkul pornește aplicația
/// direct pe ecranul „Parolă nouă” ([NewPasswordScreen]).
class ResetPasswordScreen extends ConsumerStatefulWidget {
  const ResetPasswordScreen({super.key, this.email = ''});

  final String email;

  @override
  ConsumerState<ResetPasswordScreen> createState() => _ResetPasswordScreenState();
}

class _ResetPasswordScreenState extends ConsumerState<ResetPasswordScreen> {
  late final _email = TextEditingController(text: widget.email);
  bool _sent = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(authProvider.notifier).sendResetLink(_email.text);
      if (mounted) setState(() => _sent = true);
    } on AuthException catch (e) {
      Haptics.medium();
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    return AuthFormPage(
      title: tr('Parolă nouă'),
      intro: _sent
          ? tr(
              'Ți-am trimis un e-mail pe {0}. Deschide linkul din el pe acest telefon: aplicația se deschide singură și îți cere parola nouă. Dacă nu-l găsești, uită-te și în Spam.',
              [_email.text.trim()],
            )
          : tr('Scrie e-mailul contului. Îți trimitem un link cu care pui o parolă nouă.'),
      children: [
        fieldLabel(tr('E-mail')),
        TextField(
          controller: _email,
          enabled: !_sent,
          keyboardType: TextInputType.emailAddress,
          textDirection: TextDirection.ltr,
          autofillHints: const [AutofillHints.email],
          autocorrect: false,
          style: const TextStyle(fontSize: 18),
          decoration: const InputDecoration(hintText: 'nume@exemplu.ro'),
          onSubmitted: (_) => _sent ? null : _send(),
        ),
        FormError(_error),
        if (!_sent)
          GradientButton(label: _busy ? tr('Se trimite…') : tr('Trimite linkul'), onPressed: _busy ? null : _send, height: 60)
        else ...[
          GradientButton(label: tr('Înapoi la autentificare'), onPressed: () => Navigator.of(context).pop(), height: 60),
          const SizedBox(height: 6),
          TextButton(onPressed: _busy ? null : _send, child: Text(tr('Nu a venit? Trimite din nou'))),
        ],
      ],
    );
  }
}

/// Ecranul deschis de linkul din e-mail: parola nouă, de două ori, apoi intrarea în cont.
class NewPasswordScreen extends ConsumerStatefulWidget {
  const NewPasswordScreen({super.key});

  @override
  ConsumerState<NewPasswordScreen> createState() => _NewPasswordScreenState();
}

class _NewPasswordScreenState extends ConsumerState<NewPasswordScreen> {
  final _password = TextEditingController();
  final _again = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    _again.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy) return;
    if (_password.text != _again.text) {
      setState(() => _error = tr('Cele două parole nu sunt la fel.'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(authProvider.notifier).setNewPassword(_password.text);
    } on AuthException catch (e) {
      Haptics.medium();
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    return AuthFormPage(
      title: tr('Parolă nouă'),
      intro: tr('Alege parola nouă a contului. După ce o salvezi, intri direct în aplicație.'),
      children: [
        fieldLabel(tr('Parola nouă (cel puțin 6 caractere)')),
        TextField(
          controller: _password,
          obscureText: true,
          autofillHints: const [AutofillHints.newPassword],
          style: const TextStyle(fontSize: 18),
        ),
        fieldLabel(tr('Încă o dată')),
        TextField(
          controller: _again,
          obscureText: true,
          autofillHints: const [AutofillHints.newPassword],
          style: const TextStyle(fontSize: 18),
          onSubmitted: (_) => _save(),
        ),
        FormError(_error),
        GradientButton(label: _busy ? tr('Se salvează…') : tr('Salvează și intră'), onPressed: _busy ? null : _save, height: 60),
      ],
    );
  }
}
