import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/auth.dart';
import '../../services/feedback.dart';
import '../../state/providers.dart';
import '../../ui/ui.dart';
import 'register_screen.dart';

/// „Ai uitat parola?”: întâi e-mailul, apoi codul de 6 cifre primit și parola nouă.
/// Codul se scrie în aplicație, deci nu e nevoie de linkuri care să deschidă aplicația.
class ResetPasswordScreen extends ConsumerStatefulWidget {
  const ResetPasswordScreen({super.key, this.email = ''});

  final String email;

  @override
  ConsumerState<ResetPasswordScreen> createState() => _ResetPasswordScreenState();
}

class _ResetPasswordScreenState extends ConsumerState<ResetPasswordScreen> {
  late final _email = TextEditingController(text: widget.email);
  final _code = TextEditingController();
  final _password = TextEditingController();
  bool _codeSent = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _code.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } on AuthException catch (e) {
      Haptics.medium();
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _sendCode() => _run(() async {
    await ref.read(authProvider.notifier).sendResetCode(_email.text);
    if (mounted) setState(() => _codeSent = true);
  });

  Future<void> _reset() => _run(() async {
    await ref.read(authProvider.notifier).resetPassword(email: _email.text, code: _code.text, newPassword: _password.text);
    if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
  });

  @override
  Widget build(BuildContext context) {
    return AuthFormPage(
      title: 'Parolă nouă',
      intro: _codeSent
          ? 'Ți-am trimis un cod de 6 cifre pe ${_email.text.trim()}. Scrie-l aici, împreună cu parola nouă.'
          : 'Scrie e-mailul contului. Îți trimitem un cod cu care pui o parolă nouă.',
      children: [
        fieldLabel('E-mail'),
        TextField(
          controller: _email,
          enabled: !_codeSent,
          keyboardType: TextInputType.emailAddress,
          autofillHints: const [AutofillHints.email],
          autocorrect: false,
          style: const TextStyle(fontSize: 18),
          decoration: const InputDecoration(hintText: 'nume@exemplu.ro'),
          onSubmitted: (_) => _codeSent ? null : _sendCode(),
        ),
        if (_codeSent) ...[
          fieldLabel('Codul din e-mail'),
          TextField(
            controller: _code,
            keyboardType: TextInputType.number,
            autofillHints: const [AutofillHints.oneTimeCode],
            maxLength: 10,
            style: const TextStyle(fontSize: 22, letterSpacing: 4, fontWeight: FontWeight.w800),
            decoration: const InputDecoration(hintText: '123456', counterText: ''),
          ),
          fieldLabel('Parola nouă (cel puțin 6 caractere)'),
          TextField(
            controller: _password,
            obscureText: true,
            autofillHints: const [AutofillHints.newPassword],
            style: const TextStyle(fontSize: 18),
            onSubmitted: (_) => _reset(),
          ),
        ],
        FormError(_error),
        if (!_codeSent)
          GradientButton(label: _busy ? 'Se trimite…' : 'Trimite codul', onPressed: _busy ? null : _sendCode, height: 60)
        else ...[
          GradientButton(label: _busy ? 'Se verifică…' : 'Schimbă parola și intră', onPressed: _busy ? null : _reset, height: 60),
          const SizedBox(height: 6),
          TextButton(onPressed: _busy ? null : _sendCode, child: const Text('Nu a venit? Trimite din nou')),
        ],
      ],
    );
  }
}
