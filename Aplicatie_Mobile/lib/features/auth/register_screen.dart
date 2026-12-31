import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../auth/auth.dart';
import '../../core/fit_words.dart';
import '../../core/leave_guard.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../l10n/messages.dart';
import '../../services/feedback.dart';
import '../../state/providers.dart';
import '../../ui/ui.dart';
import '../settings/privacy_screen.dart';
import 'confirm_email_screen.dart';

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

/// Mesajul de eroare de sub formular, într-un chenar clar cu contrast ridicat.
class FormError extends StatelessWidget {
  const FormError(this.message, {super.key});
  final String? message;

  @override
  Widget build(BuildContext context) {
    if (message == null) return const SizedBox(height: 16);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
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

/// Câmpul de e-mail, la fel pe toate ecranele contului.
class EmailField extends StatelessWidget {
  const EmailField({super.key, required this.controller, this.label, this.enabled = true, this.textInputAction, this.onSubmitted});

  final TextEditingController controller;
  final String? label;
  final bool enabled;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    return TextField(
      controller: controller,
      enabled: enabled,
      keyboardType: TextInputType.emailAddress,
      textDirection: TextDirection.ltr,
      textInputAction: textInputAction,
      autofillHints: const [AutofillHints.email],
      autocorrect: false,
      style: const TextStyle(fontSize: 18),
      onSubmitted: onSubmitted,
      decoration: InputDecoration(
        label: label == null ? null : FieldName(label!),
        hint: FitWords.text(tr('nume@exemplu.ro'), style: TextStyle(fontSize: 18, color: AppColors.textMuted)),
        prefixIcon: Icon(Symbols.mail_rounded, color: AppColors.textMuted),
      ),
    );
  }
}

/// Numele scris în câmp; pe ecrane înguste se micșorează, ca să se citească întreg.
class FieldName extends StatelessWidget {
  const FieldName(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => FittedBox(fit: BoxFit.scaleDown, alignment: AlignmentDirectional.centerStart, child: Text(text));
}

/// Câmp de parolă reutilizabil, cu buton mare de afișare/ascundere.
class PasswordField extends StatefulWidget {
  const PasswordField({
    super.key,
    required this.controller,
    this.focusNode,
    this.label,
    this.textInputAction = TextInputAction.next,
    this.autofillHints = const [AutofillHints.newPassword],
    this.onChanged,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final FocusNode? focusNode;
  final String? label;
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
      focusNode: widget.focusNode,
      obscureText: !_visible,
      enableSuggestions: false,
      autocorrect: false,
      textInputAction: widget.textInputAction,
      autofillHints: widget.autofillHints,
      style: const TextStyle(fontSize: 18),
      onChanged: widget.onChanged,
      onSubmitted: widget.onSubmitted,
      decoration: InputDecoration(
        label: widget.label == null ? null : FieldName(widget.label!),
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
                      decoration: BoxDecoration(color: i <= bars ? color : AppColors.track, borderRadius: BorderRadius.circular(999)),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 5),
            Text(
              label,
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AppColors.textMuted),
            ),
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
          child: Text(
            text,
            style: TextStyle(fontSize: 14, fontWeight: met ? FontWeight.w700 : FontWeight.w500, color: color),
          ),
        ),
      ],
    );
  }
}

/// Cont nou. Pacientul intră direct; personalul medical trece întâi prin verificare.
class RegisterScreen extends ConsumerStatefulWidget {
  const RegisterScreen({super.key, this.medicalStaff = false});

  final bool medicalStaff;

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
  bool _agreed = false;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    for (final c in _fields) {
      c.addListener(() => setState(() {}));
    }
  }

  List<TextEditingController> get _fields => [_name, _age, _diagnosis, _email, _password, _confirm];

  @override
  void dispose() {
    for (final c in _fields) {
      c.dispose();
    }
    super.dispose();
  }

  String? _problem() {
    if (_name.text.trim().isEmpty) return tr('Scrie numele tău.');
    final problem = AuthValidation.validateAge(_age.text) ?? AuthValidation.validateNewPassword(_password.text);
    if (problem != null) return problem;
    if (_password.text != _confirm.text) return tr('Cele două parole nu sunt la fel.');
    return _agreed ? null : tr('Ca să creezi contul, bifează acordul pentru datele despre sănătate.');
  }

  Future<void> _submit() async {
    if (_busy) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final problem = _problem();
    if (problem != null) {
      Haptics.medium();
      setState(() => _error = problem);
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
            medicalStaff: widget.medicalStaff,
          );
      // Contul e deschis: AuthGate arată aplicația, deci închidem formularul.
      if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
    } on ConfirmEmailException catch (e) {
      if (mounted) {
        await Navigator.of(context).pushReplacement(MaterialPageRoute<void>(builder: (_) => ConfirmEmailScreen(email: e.email)));
      }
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
    final staff = widget.medicalStaff;
    final textScale = MediaQuery.textScalerOf(context).scale(16) / 16;
    final ageCol = LabeledField(
      label: tr('Vârsta'),
      child: TextField(
        controller: _age,
        keyboardType: TextInputType.number,
        textInputAction: TextInputAction.next,
        style: const TextStyle(fontSize: 18),
        decoration: const InputDecoration(hintText: '68'),
      ),
    );
    final diagCol = LabeledField(
      label: tr('Diagnostic (opțional)'),
      child: TextField(
        controller: _diagnosis,
        textInputAction: TextInputAction.next,
        style: const TextStyle(fontSize: 18),
        decoration: InputDecoration(
          hint: FitWords.text(tr('tremor esențial'), style: TextStyle(fontSize: 18, color: AppColors.textMuted)),
        ),
      ),
    );
    return LeaveGuard(
      active: !_busy && _fields.any((c) => c.text.isNotEmpty),
      title: tr('Renunți la contul nou?'),
      body: tr('Ce ai scris până acum nu se păstrează.'),
      leaveLabel: tr('Renunț'),
      child: AuthFormPage(
        title: staff ? tr('Cont de personal medical') : tr('Cont de pacient'),
        intro: staff
            ? tr('După ce creezi contul, îl verificăm: cu codul de invitație de la clinică sau cu datele tale profesionale.')
            : tr('După ce intri, primești un cod pe care îl dai medicului tău. Fără el, nimeni nu îți vede datele.'),
        children: [
          LabeledField(
            label: tr('Nume și prenume'),
            child: TextField(
              controller: _name,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.next,
              autofillHints: const [AutofillHints.name],
              style: const TextStyle(fontSize: 18),
              decoration: InputDecoration(
                hintText: staff ? tr('Andreea Pavel') : tr('Ion Popescu'),
                prefixIcon: Icon(staff ? Symbols.stethoscope_rounded : Symbols.person_rounded, color: AppColors.textMuted),
              ),
            ),
          ),
          if (!staff)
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
          LabeledField(
            label: tr('E-mail'),
            child: EmailField(controller: _email, textInputAction: TextInputAction.next),
          ),
          LabeledField(
            label: tr('Parolă (cel puțin 8 caractere)'),
            child: PasswordField(controller: _password, textInputAction: TextInputAction.next),
          ),
          PasswordStrengthMeter(password: _password.text),
          LabeledField(
            label: tr('Confirmă parola'),
            child: PasswordField(controller: _confirm, textInputAction: TextInputAction.done, onSubmitted: (_) => _submit()),
          ),
          const SizedBox(height: 10),
          _Consent(value: _agreed, staff: staff, onChanged: (v) => setState(() => _agreed = v)),
          FormError(_error),
          GradientButton(
            label: _busy ? tr('Se creează…') : tr('Creează contul'),
            icon: _busy ? null : Symbols.person_add_rounded,
            onPressed: _busy ? null : _submit,
          ),
        ],
      ),
    );
  }
}

/// Acordul pentru datele despre sănătate, cu explicația completă la o atingere distanță.
class _Consent extends StatelessWidget {
  const _Consent({required this.value, required this.staff, required this.onChanged});

  final bool value;
  final bool staff;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MergeSemantics(
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => onChanged(!value),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: AppSizes.touchTarget),
              child: Row(
                children: [
                  Checkbox(value: value, onChanged: (v) => onChanged(v ?? false)),
                  Expanded(
                    child: FitWords.text(
                      staff
                          ? tr('Folosesc datele pacienților doar pentru îngrijirea lor și sunt de acord cu păstrarea datelor mele de cont.')
                          : tr('Sunt de acord ca datele mele despre sănătate să fie păstrate în contul meu.'),
                      style: const TextStyle(fontSize: 16, height: 1.35),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PrivacyScreen())),
            icon: const Icon(Symbols.shield_person_rounded, size: 22),
            label: Text(tr('Ce se întâmplă cu datele mele')),
          ),
        ),
      ],
    );
  }
}
