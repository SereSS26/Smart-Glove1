import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../l10n/messages.dart';
import '../../auth/auth.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../services/feedback.dart';
import '../../state/providers.dart';
import '../../ui/ui.dart';

/// Pagina comună a formularelor de cont: antet cu înapoi, un card și mesajul de eroare.
class AuthFormPage extends StatelessWidget {
  const AuthFormPage({super.key, required this.title, required this.intro, required this.children});

  final String title;
  final String intro;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(AppSizes.pagePadding, 16, AppSizes.pagePadding, 24),
          children: [
            BackHeader(title: title),
            const SizedBox(height: 8),
            Text(intro, style: TextStyle(fontSize: 17, color: AppColors.textMuted, height: 1.35)),
            const SizedBox(height: 14),
            AppCard(
              child: AutofillGroup(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Eticheta de deasupra unui câmp.
Widget fieldLabel(String text) => Padding(
  padding: const EdgeInsets.only(top: 12, bottom: 6),
  child: Text(
    text,
    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.textMuted),
  ),
);

/// Mesajul de eroare de sub formular.
class FormError extends StatelessWidget {
  const FormError(this.message, {super.key});
  final String? message;

  @override
  Widget build(BuildContext context) {
    if (message == null) return const SizedBox(height: 8);
    return Padding(
      padding: const EdgeInsets.only(top: 10, bottom: 4),
      child: Semantics(
        liveRegion: true,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Symbols.error_rounded, size: 20, color: AppColors.recording),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                message!,
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.recording),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// „Creează cont”: doar conturi de pacient. Codul pentru medic apare apoi în Setări › Profil.
class RegisterScreen extends ConsumerStatefulWidget {
  const RegisterScreen({super.key});

  @override
  ConsumerState<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends ConsumerState<RegisterScreen> {
  final _name = TextEditingController();
  final _age = TextEditingController();
  final _diagnosis = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_name, _age, _diagnosis, _email, _password]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(authProvider.notifier)
          .signUp(
            name: _name.text,
            age: int.tryParse(_age.text.trim()),
            diagnosis: _diagnosis.text,
            email: _email.text,
            password: _password.text,
          );
      // Contul e deschis: AuthGate arată aplicația, deci închidem formularul.
      if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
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
      title: tr('Creează cont'),
      intro: tr('Contul e pentru pacient. După ce intri, găsești în Setări codul pe care îl dai medicului tău.'),
      children: [
        fieldLabel(tr('Nume și prenume')),
        TextField(
          controller: _name,
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.next,
          autofillHints: const [AutofillHints.name],
          style: const TextStyle(fontSize: 18),
          decoration: const InputDecoration(hintText: 'Ion Popescu'),
        ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 110,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  fieldLabel(tr('Vârsta')),
                  TextField(
                    controller: _age,
                    keyboardType: TextInputType.number,
                    textInputAction: TextInputAction.next,
                    style: const TextStyle(fontSize: 18),
                    decoration: const InputDecoration(hintText: '68'),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  fieldLabel(tr('Diagnostic (opțional)')),
                  TextField(
                    controller: _diagnosis,
                    textInputAction: TextInputAction.next,
                    style: const TextStyle(fontSize: 18),
                    decoration: InputDecoration(hintText: tr('tremor esențial')),
                  ),
                ],
              ),
            ),
          ],
        ),
        fieldLabel(tr('E-mail')),
        TextField(
          controller: _email,
          keyboardType: TextInputType.emailAddress,
          textDirection: TextDirection.ltr,
          textInputAction: TextInputAction.next,
          autofillHints: const [AutofillHints.email],
          autocorrect: false,
          style: const TextStyle(fontSize: 18),
          decoration: const InputDecoration(hintText: 'nume@exemplu.ro'),
        ),
        fieldLabel(tr('Parolă (cel puțin 6 caractere)')),
        TextField(
          controller: _password,
          obscureText: true,
          textInputAction: TextInputAction.done,
          autofillHints: const [AutofillHints.newPassword],
          style: const TextStyle(fontSize: 18),
          onSubmitted: (_) => _submit(),
        ),
        FormError(_error),
        GradientButton(label: _busy ? tr('Se creează…') : tr('Creează contul'), onPressed: _busy ? null : _submit, height: 60),
      ],
    );
  }
}
