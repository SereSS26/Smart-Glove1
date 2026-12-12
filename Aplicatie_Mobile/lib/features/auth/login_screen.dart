import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../auth/auth.dart';
import '../../core/backend.dart';
import '../../core/strings.dart';
import '../../core/theme.dart';
import '../../l10n/language_picker.dart';
import '../../l10n/messages.dart';
import '../../services/feedback.dart';
import '../../state/providers.dart';
import '../../ui/ui.dart';
import 'register_screen.dart';
import 'reset_password_screen.dart';

/// Autentificare curată, accesibilă și protejată împotriva încercărilor repetate.
/// Butoanele demonstrative autentifică fără a completa parole în câmpurile formularului.
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _passwordFocus = FocusNode();
  final _throttle = LoginThrottle();
  Timer? _cooldownTimer;
  int _cooldownSeconds = 0;
  bool _remember = true;
  bool _showPassword = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _cooldownTimer?.cancel();
    _email.dispose();
    _password.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  void _syncCooldown() {
    final rem = _throttle.remaining(DateTime.now());
    if (rem <= Duration.zero) {
      _cooldownTimer?.cancel();
      _cooldownTimer = null;
      if (_cooldownSeconds != 0 && mounted) setState(() => _cooldownSeconds = 0);
      return;
    }
    final secs = (rem.inMilliseconds / 1000).ceil();
    if (mounted) setState(() => _cooldownSeconds = secs);
    _cooldownTimer ??= Timer.periodic(const Duration(seconds: 1), (_) => _syncCooldown());
  }

  Future<void> _signIn() async {
    if (_busy) return;
    _syncCooldown();
    if (_cooldownSeconds > 0) {
      Haptics.medium();
      setState(() => _error = tr('Prea multe încercări. Așteaptă {0} s.', [_cooldownSeconds]));
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(authProvider.notifier).signIn(_email.text, _password.text, remember: _remember);
      _throttle.reset();
    } on AuthException catch (e) {
      Haptics.medium();
      _throttle.recordFailure(DateTime.now());
      _syncCooldown();
      if (mounted) {
        setState(() {
          _error = _cooldownSeconds > 0 ? tr('Prea multe încercări. Așteaptă {0} s.', [_cooldownSeconds]) : e.message;
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _demo(AppUser user) async {
    if (_busy) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final pass = user.isDoctor ? 'medic123' : 'pacient123';
      await ref.read(authProvider.notifier).signIn(user.email, pass, remember: _remember);
      _throttle.reset();
    } on AuthException catch (e) {
      Haptics.medium();
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _open(Widget page) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    return Scaffold(
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            stops: const [0, 0.34, 1],
            colors: [
              AppColors.accentSoft.withValues(alpha: AppColors.isDark ? 0.55 : 0.75),
              AppColors.background,
              AppColors.background,
            ],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: SingleChildScrollView(
                keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.fromLTRB(20, 22, 20, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const _Brand(),
                    const SizedBox(height: 14),
                    const Align(alignment: Alignment.center, child: LanguagePicker()),
                    const SizedBox(height: 22),
                    _card(context),
                    if (Backend.showDemoAccounts) ...[const SizedBox(height: 16), _demoSection(context)],
                    const SizedBox(height: 18),
                    Text(
                      tr('Valorile sunt orientative și nu înlocuiesc consultația medicală.'),
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 15, height: 1.4, color: AppColors.textMuted),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _card(BuildContext context) {
    final tr = translationsOf(context);
    final canRegister = ref.watch(authRepositoryProvider).canRegister;
    final locked = _cooldownSeconds > 0;
    final textScale = MediaQuery.textScalerOf(context).scale(16) / 16;
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 22, 20, 20),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: AppColors.border),
        boxShadow: AppColors.isDark
            ? const []
            : const [
                BoxShadow(color: Color(0x0D24151D), blurRadius: 20, offset: Offset(0, 8)),
                BoxShadow(color: Color(0x0A140D11), blurRadius: 4, offset: Offset(0, 1)),
              ],
      ),
      child: AutofillGroup(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (textScale > 1.35) ...[
              const Align(alignment: AlignmentDirectional.centerStart, child: _SecurityBadge()),
              const SizedBox(height: 8),
              Text(tr('Bine ai venit'), style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, letterSpacing: -0.3)),
              const SizedBox(height: 2),
              Text(tr('Pentru pacient și medic'), style: TextStyle(fontSize: 16, color: AppColors.textMuted)),
            ] else
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(tr('Bine ai venit'), style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, letterSpacing: -0.3)),
                        const SizedBox(height: 2),
                        Text(tr('Pentru pacient și medic'), style: TextStyle(fontSize: 16, color: AppColors.textMuted)),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  const _SecurityBadge(),
                ],
              ),
            const SizedBox(height: 18),
            TextField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              textDirection: TextDirection.ltr,
              textInputAction: TextInputAction.next,
              autofillHints: const [AutofillHints.email],
              autocorrect: false,
              style: const TextStyle(fontSize: 18),
              decoration: InputDecoration(
                labelText: tr('E-mail'),
                hintText: 'nume@exemplu.ro',
                prefixIcon: Icon(Symbols.mail_rounded, color: AppColors.textMuted),
              ),
              onSubmitted: (_) => _passwordFocus.requestFocus(),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _password,
              focusNode: _passwordFocus,
              obscureText: !_showPassword,
              textInputAction: TextInputAction.done,
              autofillHints: const [AutofillHints.password],
              enableSuggestions: false,
              autocorrect: false,
              style: const TextStyle(fontSize: 18),
              decoration: InputDecoration(
                labelText: tr('Parolă'),
                hintText: tr('Parola ta'),
                prefixIcon: Icon(Symbols.lock_rounded, color: AppColors.textMuted),
                suffixIcon: IconButton(
                  iconSize: 24,
                  style: IconButton.styleFrom(minimumSize: const Size.square(56)),
                  tooltip: _showPassword ? tr('Ascunde parola') : tr('Arată parola'),
                  onPressed: () => setState(() => _showPassword = !_showPassword),
                  icon: Icon(_showPassword ? Symbols.visibility_off_rounded : Symbols.visibility_rounded, color: AppColors.textMuted),
                ),
              ),
              onSubmitted: (_) => _signIn(),
            ),
            FormError(_error),
            MergeSemantics(
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => setState(() => _remember = !_remember),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: AppSizes.touchTarget),
                  child: Row(
                    children: [
                      Checkbox(value: _remember, onChanged: (v) => setState(() => _remember = v ?? true)),
                      Expanded(child: Text(tr('Ține-mă minte'), style: const TextStyle(fontSize: 17))),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            GradientButton(
              label: _busy ? tr('Se verifică…') : (locked ? tr('Așteaptă {0} s', [_cooldownSeconds]) : tr('Intră')),
              icon: _busy ? null : Symbols.login_rounded,
              onPressed: _busy || locked ? null : _signIn,
            ),
            if (canRegister) ...[
              const SizedBox(height: 10),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 4,
                children: [
                  TextButton(
                    onPressed: _busy ? null : () => _open(ResetPasswordScreen(email: _email.text.trim())),
                    child: Text(tr('Ai uitat parola?')),
                  ),
                  TextButton.icon(
                    onPressed: _busy ? null : () => _open(const RegisterScreen()),
                    icon: const Icon(Symbols.person_add_rounded, size: 20),
                    label: Text(tr('Creează cont')),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _demoSection(BuildContext context) {
    final tr = translationsOf(context);
    final textScale = MediaQuery.textScalerOf(context).scale(16) / 16;
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      decoration: BoxDecoration(
        color: AppColors.surfaceRaised,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (textScale > 1.35)
            Text(
              tr('Încearcă aplicația'),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.textMuted),
            )
          else
            Row(
              children: [
                Expanded(child: Divider(color: AppColors.borderStrong)),
                Flexible(
                  flex: 0,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Text(
                      tr('Încearcă aplicația'),
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.textMuted),
                    ),
                  ),
                ),
                Expanded(child: Divider(color: AppColors.borderStrong)),
              ],
            ),
          const SizedBox(height: 6),
          Text(
            tr('Conturi demonstrative cu date fictive'),
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 14, color: AppColors.textMuted),
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              final sideBySide = constraints.maxWidth >= 320 && textScale <= 1.35;
              final patientBtn = OutlinedButton.icon(
                onPressed: _busy ? null : () => _demo(HardcodedAuth.patient),
                icon: const Icon(Symbols.person_rounded),
                label: Text(tr('Pacient'), textAlign: TextAlign.center),
              );
              final doctorBtn = OutlinedButton.icon(
                onPressed: _busy ? null : () => _demo(HardcodedAuth.doctor),
                icon: const Icon(Symbols.stethoscope_rounded),
                label: Text(tr('Medic'), textAlign: TextAlign.center),
              );
              if (sideBySide) {
                return Row(
                  children: [
                    Expanded(child: patientBtn),
                    const SizedBox(width: 10),
                    Expanded(child: doctorBtn),
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [patientBtn, const SizedBox(height: 10), doctorBtn],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _SecurityBadge extends StatelessWidget {
  const _SecurityBadge();

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.okBg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Symbols.verified_user_rounded, size: 16, color: AppColors.okFg),
          const SizedBox(width: 5),
          Text(
            tr('Protejat'),
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AppColors.okFg),
          ),
        ],
      ),
    );
  }
}

class _Brand extends StatelessWidget {
  const _Brand();

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    return Column(
      children: [
        ExcludeSemantics(
          child: Container(
            width: 78,
            height: 78,
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: AppColors.borderStrong, width: 1.5),
              boxShadow: AppColors.isDark
                  ? const []
                  : const [BoxShadow(color: Color(0x18AD2454), blurRadius: 20, offset: Offset(0, 8))],
            ),
            alignment: Alignment.center,
            child: Container(
              width: 62,
              height: 62,
              decoration: BoxDecoration(color: AppColors.accentSoft, borderRadius: BorderRadius.circular(18)),
              alignment: Alignment.center,
              child: HandPulseLogo(size: 46, color: AppColors.accentDark),
            ),
          ),
        ),
        const SizedBox(height: 14),
        Text(
          S.appTitle,
          style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w800, height: 1.15, letterSpacing: -0.4),
        ),
        const SizedBox(height: 4),
        Text(
          tr('Monitorizarea mâinii, pas cu pas'),
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 17, height: 1.35, color: AppColors.textMuted),
        ),
      ],
    );
  }
}
