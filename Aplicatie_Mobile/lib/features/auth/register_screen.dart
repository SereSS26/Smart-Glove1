import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../auth/auth.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../l10n/messages.dart';
import '../../services/feedback.dart';
import '../../state/providers.dart';
import '../../ui/ui.dart';

/// Pagina comună a formularelor de cont: fundal calm, antet cu înapoi și card elevat.
class AuthFormPage extends StatelessWidget {
  const AuthFormPage({super.key, required this.title, required this.intro, required this.children, this.showBack = true});

  final String title;
  final String intro;
  final List<Widget> children;
  final bool showBack;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            stops: const [0, 0.3, 1],
            colors: [
              AppColors.accentSoft.withValues(alpha: AppColors.isDark ? 0.45 : 0.65),
              AppColors.background,
              AppColors.background,
            ],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: ListView(
                keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.fromLTRB(AppSizes.pagePadding, 16, AppSizes.pagePadding, 28),
                children: [
                  BackHeader(title: title, showBack: showBack),
                  const SizedBox(height: 8),
                  Text(intro, style: TextStyle(fontSize: 16, color: AppColors.textMuted, height: 1.38)),
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(28),
                      border: Border.all(color: AppColors.border),
                      boxShadow: AppColors.isDark
                          ? const []
                          : const [BoxShadow(color: Color(0x0D24151D), blurRadius: 18, offset: Offset(0, 6))],
                    ),
                    child: AutofillGroup(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
                    ),
                  ),
                ],
              ),
            ),
          ),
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

/// Mesajul de eroare de sub formular, într-un chenar clar cu contrast ridicat.
class FormError extends StatelessWidget {
  const FormError(this.message, {super.key});
  final String? message;

  @override
  Widget build(BuildContext context) {
    if (message == null) return const SizedBox(height: 10);
    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 6),
      child: Semantics(
        liveRegion: true,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: AppColors.recordingSoft,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.recordingBorder),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Symbols.error_rounded, size: 20, color: AppColors.recordingText),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  message!,
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, height: 1.3, color: AppColors.recordingText),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Câmp de parolă reutilizabil, cu buton mare de afișare/ascundere.
class PasswordField extends StatefulWidget {
  const PasswordField({
    super.key,
    required this.controller,
    this.hintText,
    this.textInputAction = TextInputAction.next,
    this.autofillHints = const [AutofillHints.newPassword],
    this.onChanged,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final String? hintText;
  final TextInputAction textInputAction;
  final Iterable<String> autofillHints;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  @override
  State<PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<PasswordField> {
  bool _visible = false;

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    return TextField(
      controller: widget.controller,
      obscureText: !_visible,
      enableSuggestions: false,
      autocorrect: false,
      textInputAction: widget.textInputAction,
      autofillHints: widget.autofillHints,
      style: const TextStyle(fontSize: 18),
      onChanged: widget.onChanged,
      onSubmitted: widget.onSubmitted,
      decoration: InputDecoration(
        hintText: widget.hintText,
        prefixIcon: Icon(Symbols.lock_rounded, color: AppColors.textMuted),
        suffixIcon: IconButton(
          iconSize: 24,
          style: IconButton.styleFrom(minimumSize: const Size.square(56)),
          tooltip: _visible ? tr('Ascunde parola') : tr('Arată parola'),
          onPressed: () => setState(() => _visible = !_visible),
          icon: Icon(_visible ? Symbols.visibility_off_rounded : Symbols.visibility_rounded, color: AppColors.textMuted),
        ),
      ),
    );
  }
}

/// Indicator de putere a parolei: culoare, etichetă text și regulile minime.
class PasswordStrengthMeter extends StatelessWidget {
  const PasswordStrengthMeter({super.key, required this.password});

  final String password;

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    final strength = AuthValidation.strengthOf(password);
    final hasLen = AuthValidation.hasMinLength(password);
    final hasMix = AuthValidation.hasLetter(password) && AuthValidation.hasDigit(password);

    final (bars, color, label) = switch (strength) {
      PasswordStrength.empty => (0, AppColors.track, ''),
      PasswordStrength.weak => (1, AppColors.bad, tr('Parolă slabă')),
      PasswordStrength.medium => (2, AppColors.mod, tr('Parolă medie')),
      PasswordStrength.strong => (3, AppColors.ok, tr('Parolă puternică')),
    };

    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (strength != PasswordStrength.empty) ...[
            Row(
              children: [
                for (var i = 1; i <= 3; i++)
                  Expanded(
                    child: Container(
                      height: 6,
                      margin: EdgeInsetsDirectional.only(end: i < 3 ? 6 : 0),
                      decoration: BoxDecoration(
                        color: i <= bars ? color : AppColors.track,
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 5),
            Text(label, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AppColors.textMuted)),
            const SizedBox(height: 6),
          ],
          _RequirementRow(met: hasLen, text: tr('Cel puțin 8 caractere')),
          const SizedBox(height: 4),
          _RequirementRow(met: hasMix, text: tr('Cel puțin o literă și o cifră')),
        ],
      ),
    );
  }
}

class _RequirementRow extends StatelessWidget {
  const _RequirementRow({required this.met, required this.text});

  final bool met;
  final String text;

  @override
  Widget build(BuildContext context) {
    final color = met ? AppColors.okFg : AppColors.textMuted;
    return Row(
      children: [
        Icon(met ? Symbols.check_circle_rounded : Symbols.radio_button_unchecked_rounded, size: 17, fill: met ? 1 : 0, color: color),
        const SizedBox(width: 6),
        Expanded(
          child: Text(text, style: TextStyle(fontSize: 14, fontWeight: met ? FontWeight.w700 : FontWeight.w500, color: color)),
        ),
      ],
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
  final _confirm = TextEditingController();
  bool _busy = false;
  bool _pendingConfirm = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_name, _age, _diagnosis, _email, _password, _confirm]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final ageErr = AuthValidation.validateAge(_age.text);
    if (ageErr != null) {
      Haptics.medium();
      setState(() => _error = ageErr);
      return;
    }
    final passErr = AuthValidation.validateNewPassword(_password.text);
    if (passErr != null) {
      Haptics.medium();
      setState(() => _error = passErr);
      return;
    }
    if (_password.text != _confirm.text) {
      Haptics.medium();
      setState(() => _error = tr('Cele două parole nu sunt la fel.'));
      return;
    }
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
      if (e.message == tr('Contul e creat. Deschide e-mailul de confirmare, apoi intră în cont.')) {
        if (mounted) {
          setState(() {
            _pendingConfirm = true;
            _error = null;
          });
        }
      } else {
        Haptics.medium();
        if (mounted) setState(() => _error = e.message);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    if (_pendingConfirm) {
      return AuthFormPage(
        title: tr('Verifică e-mailul'),
        intro: tr('Contul e creat. Deschide e-mailul de confirmare, apoi intră în cont.'),
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.okBg,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: AppColors.ok.withValues(alpha: 0.35)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Symbols.mark_email_read_rounded, color: AppColors.okFg, size: 24),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    _email.text.trim(),
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.okFg),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          GradientButton(
            label: tr('Înapoi la autentificare'),
            icon: Symbols.login_rounded,
            onPressed: () => Navigator.of(context).pop(),
            height: 60,
          ),
        ],
      );
    }
    final textScale = MediaQuery.textScalerOf(context).scale(16) / 16;
    final ageCol = Column(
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
    );
    final diagCol = Column(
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
    );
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
          decoration: InputDecoration(
            hintText: 'Ion Popescu',
            prefixIcon: Icon(Symbols.person_rounded, color: AppColors.textMuted),
          ),
        ),
        LayoutBuilder(
          builder: (context, c) {
            if (c.maxWidth < 340 || textScale > 1.25) {
              return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [ageCol, diagCol]);
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                SizedBox(width: 112, child: ageCol),
                const SizedBox(width: 12),
                Expanded(child: diagCol),
              ],
            );
          },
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
          decoration: InputDecoration(
            hintText: 'nume@exemplu.ro',
            prefixIcon: Icon(Symbols.mail_rounded, color: AppColors.textMuted),
          ),
        ),
        fieldLabel(tr('Parolă (cel puțin 8 caractere)')),
        PasswordField(
          controller: _password,
          hintText: tr('Parola ta'),
          textInputAction: TextInputAction.next,
          onChanged: (_) => setState(() {}),
        ),
        PasswordStrengthMeter(password: _password.text),
        fieldLabel(tr('Confirmă parola')),
        PasswordField(
          controller: _confirm,
          hintText: tr('Scrie parola din nou'),
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _submit(),
        ),
        FormError(_error),
        GradientButton(
          label: _busy ? tr('Se creează…') : tr('Creează contul'),
          icon: _busy ? null : Symbols.person_add_rounded,
          onPressed: _busy ? null : _submit,
          height: 60,
        ),
      ],
    );
  }
}
