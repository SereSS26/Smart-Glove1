import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../auth/auth.dart';
import '../../core/fit_words.dart';
import '../../core/strings.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../l10n/language_picker.dart';
import '../../l10n/messages.dart';
import '../../services/feedback.dart';
import '../../state/providers.dart';
import '../../ui/ui.dart';
import 'confirm_email_screen.dart';
import 'register_screen.dart';
import 'reset_password_screen.dart';

/// Intrarea în aplicație. Omul spune întâi dacă e pacient sau personal medical, ca textele, contul nou și
/// modul demonstrativ să i se potrivească. Drepturile le dă tot serverul, după contul cu care intră.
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
  UserRole _role = UserRole.patient;
  Timer? _cooldownTimer;
  int _cooldownSeconds = 0;
  bool _remember = true;
  bool _busy = false;
  bool _openingDemo = false;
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
    } on ConfirmEmailException catch (e) {
      if (mounted) _open(ConfirmEmailScreen(email: e.email));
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

  Future<void> _enterDemo() async {
    setState(() => _busy = _openingDemo = true);
    try {
      await ref.read(authProvider.notifier).enterDemo(_role);
    } finally {
      if (mounted) setState(() => _busy = _openingDemo = false);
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
                    const SizedBox(height: 14),
                    OutlineBigButton(
                      icon: Symbols.play_circle_rounded,
                      title: _openingDemo
                          ? tr('Pregătesc exemplul…')
                          : (_role == UserRole.doctor ? tr('Vezi un exemplu de medic') : tr('Vezi un exemplu de pacient')),
                      subtitle: tr('Fără cont, cu date inventate'),
                      onPressed: _busy ? null : _enterDemo,
                    ),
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
            FitWords.text(tr('Cum folosești aplicația?'), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, height: 1.2)),
            const SizedBox(height: 12),
            ChoiceTiles<UserRole>(
              height: 72,
              minTileWidth: 136,
              options: [
                Choice(UserRole.patient, tr('Pacient'), icon: Symbols.person_rounded),
                Choice(UserRole.doctor, tr('Personal medical'), icon: Symbols.stethoscope_rounded),
              ],
              selected: _role,
              onChanged: (role) => setState(() => _role = role),
            ),
            const SizedBox(height: 8),
            Text(
              _role == UserRole.doctor
                  ? tr('Vezi evoluția pacienților care ți-au dat codul lor.')
                  : tr('Îți urmărești mâna, vocea și medicamentele.'),
              style: TextStyle(fontSize: 16, height: 1.35, color: AppColors.textMuted),
            ),
            const SizedBox(height: 16),
            EmailField(
              controller: _email,
              label: tr('E-mail'),
              textInputAction: TextInputAction.next,
              onSubmitted: (_) => _passwordFocus.requestFocus(),
            ),
            const SizedBox(height: 12),
            PasswordField(
              controller: _password,
              focusNode: _passwordFocus,
              label: tr('Parolă'),
              textInputAction: TextInputAction.done,
              autofillHints: const [AutofillHints.password],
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
                      Expanded(child: FitWords.text(tr('Ține-mă minte'), style: const TextStyle(fontSize: 17))),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            GradientButton(
              label: _busy && !_openingDemo ? tr('Se verifică…') : (locked ? tr('Așteaptă {0} s', [_cooldownSeconds]) : tr('Intră')),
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
                    onPressed: _busy ? null : () => _open(RegisterScreen(medicalStaff: _role == UserRole.doctor)),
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
              boxShadow: AppColors.isDark ? const [] : const [BoxShadow(color: Color(0x18AD2454), blurRadius: 20, offset: Offset(0, 8))],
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
        Text(S.appTitle, style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w800, height: 1.15, letterSpacing: -0.4)),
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
