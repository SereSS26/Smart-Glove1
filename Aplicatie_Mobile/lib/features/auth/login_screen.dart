import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../l10n/messages.dart';
import '../../auth/auth.dart';
import '../../core/strings.dart';
import '../../l10n/language_picker.dart';
import '../../core/theme.dart';
import '../../state/providers.dart';
import '../../ui/ui.dart';
import '../../services/feedback.dart';
import 'register_screen.dart';
import 'reset_password_screen.dart';

/// Autentificare simplă, derulabilă, cu formulare lizibile și butoane mari.
/// Butoanele demonstrative completează și intră dintr-o apăsare. Cu serverul pornit apar și
/// „Creează cont” și „Ai uitat parola?”.
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _passwordFocus = FocusNode();
  bool _remember = true;
  bool _showPassword = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  Future<void> _signIn() async {
    if (_busy) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(authProvider.notifier).signIn(_email.text, _password.text, remember: _remember);
    } on AuthException catch (e) {
      Haptics.medium();
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _open(Widget page) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

  void _demo(AppUser user) {
    _email.text = user.email;
    _password.text = user.isDoctor ? 'medic123' : 'pacient123';
    _signIn();
  }

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.fromLTRB(20, 28, 20, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const _Brand(),
                  const SizedBox(height: 12),
                  const Align(alignment: Alignment.center, child: LanguagePicker()),
                  const SizedBox(height: 24),
                  _card(),
                  const SizedBox(height: 20),
                  Text(
                    tr('Valorile sunt orientative și nu înlocuiesc consultația medicală.'),
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 16, height: 1.4, color: AppColors.textMuted),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _card() {
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 22, 18, 18),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: AppColors.border),
      ),
      child: AutofillGroup(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(tr('Bine ai venit'), style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
            Text(tr('Pentru pacient și medic'), style: TextStyle(fontSize: 17, color: AppColors.textMuted)),
            const SizedBox(height: 16),
            TextField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              textDirection: TextDirection.ltr,
              textInputAction: TextInputAction.next,
              autofillHints: const [AutofillHints.email],
              autocorrect: false,
              style: const TextStyle(fontSize: 18),
              decoration: InputDecoration(labelText: tr('E-mail'), hintText: 'nume@exemplu.ro'),
              onSubmitted: (_) => _passwordFocus.requestFocus(),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _password,
              focusNode: _passwordFocus,
              obscureText: !_showPassword,
              textInputAction: TextInputAction.done,
              autofillHints: const [AutofillHints.password],
              style: const TextStyle(fontSize: 18),
              decoration: InputDecoration(
                labelText: tr('Parolă'),
                hintText: tr('Parola ta'),
                suffixIcon: IconButton(
                  iconSize: 26,
                  style: IconButton.styleFrom(minimumSize: const Size.square(56)),
                  tooltip: _showPassword ? tr('Ascunde parola') : tr('Arată parola'),
                  onPressed: () => setState(() => _showPassword = !_showPassword),
                  icon: Icon(_showPassword ? Symbols.visibility_off_rounded : Symbols.visibility_rounded, color: AppColors.textMuted),
                ),
              ),
              onSubmitted: (_) => _signIn(),
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Semantics(
                liveRegion: true,
                child: Row(
                  children: [
                    Icon(Symbols.error_rounded, size: 20, color: AppColors.recording),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        _error!,
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.recording),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 6),
            MergeSemantics(
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => setState(() => _remember = !_remember),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 56),
                  child: Row(
                    children: [
                      Checkbox(value: _remember, onChanged: (v) => setState(() => _remember = v ?? true)),
                      Expanded(child: Text(tr('Ține-mă minte'), style: TextStyle(fontSize: 17))),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 6),
            GradientButton(label: _busy ? tr('Se verifică…') : tr('Intră'), onPressed: _busy ? null : _signIn),
            if (ref.watch(authRepositoryProvider).canRegister) ...[
              const SizedBox(height: 6),
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextButton(
                    onPressed: _busy ? null : () => _open(ResetPasswordScreen(email: _email.text.trim())),
                    child: Text(tr('Ai uitat parola?')),
                  ),
                  TextButton(onPressed: _busy ? null : () => _open(const RegisterScreen()), child: Text(tr('Creează cont'))),
                ],
              ),
            ],
            const SizedBox(height: 14),
            Text(
              tr('Încearcă aplicația'),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 17, color: AppColors.textMuted),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _busy ? null : () => _demo(HardcodedAuth.patient),
              icon: const Icon(Symbols.person_rounded),
              label: Text(tr('Pacient'), textAlign: TextAlign.center),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _busy ? null : () => _demo(HardcodedAuth.doctor),
              icon: const Icon(Symbols.stethoscope_rounded),
              label: Text(tr('Medic'), textAlign: TextAlign.center),
            ),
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
            width: 72,
            height: 72,
            decoration: BoxDecoration(color: AppColors.accentSoft, borderRadius: BorderRadius.circular(20)),
            alignment: Alignment.center,
            child: HandPulseLogo(size: 54, color: AppColors.accentDark),
          ),
        ),
        const SizedBox(height: 12),
        Text(S.appTitle, style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w800, height: 1.15)),
        const SizedBox(height: 6),
        Text(
          tr('Monitorizarea mâinii, pas cu pas'),
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 18, height: 1.35, color: AppColors.textMuted),
        ),
      ],
    );
  }
}
