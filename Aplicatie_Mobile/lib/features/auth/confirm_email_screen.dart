import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../app.dart';
import '../../auth/auth.dart';
import '../../core/fit_words.dart';
import '../../core/theme.dart';
import '../../l10n/messages.dart';
import '../../state/providers.dart';
import '../../ui/ui.dart';
import 'register_screen.dart';

/// Contul e creat, dar adresa nu e confirmată încă. Linkul din e-mail, deschis pe acest telefon,
/// intră direct în cont.
class ConfirmEmailScreen extends ConsumerStatefulWidget {
  const ConfirmEmailScreen({super.key, required this.email});

  final String email;

  @override
  ConsumerState<ConfirmEmailScreen> createState() => _ConfirmEmailScreenState();
}

class _ConfirmEmailScreenState extends ConsumerState<ConfirmEmailScreen> {
  static const _pause = 60;
  Timer? _timer;
  int _wait = _pause;
  String? _error;

  @override
  void initState() {
    super.initState();
    _countDown();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _countDown() {
    _wait = _pause;
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (_wait <= 1) t.cancel();
      setState(() => _wait--);
    });
  }

  Future<void> _resend() async {
    setState(() {
      _error = null;
      _countDown();
    });
    try {
      await ref.read(authRepositoryProvider).resendConfirmation(widget.email);
      showMessage(tr('Am trimis din nou e-mailul.'));
    } on AuthException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    // Linkul din e-mail a deschis contul: AuthGate arată aplicația.
    ref.listen(authProvider, (_, user) {
      if (user != null) Navigator.of(context).popUntil((r) => r.isFirst);
    });
    return AuthFormPage(
      title: tr('Confirmă adresa'),
      intro: tr('Ți-am trimis un e-mail cu un link. Deschide-l pe acest telefon și intri direct în cont. Uită-te și în dosarul Spam.'),
      children: [
        Row(
          children: [
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(color: AppColors.okBg, borderRadius: BorderRadius.circular(16)),
              child: Icon(Symbols.mark_email_unread_rounded, color: AppColors.okFg, size: 28),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: FitWords.text(widget.email, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            ),
          ],
        ),
        FormError(_error),
        GradientButton(
          label: tr('Am confirmat, intru în cont'),
          icon: Symbols.login_rounded,
          onPressed: () => Navigator.of(context).popUntil((r) => r.isFirst),
        ),
        const SizedBox(height: 8),
        TextButton(
          style: TextButton.styleFrom(minimumSize: const Size.fromHeight(AppSizes.touchTarget)),
          onPressed: _wait > 0 ? null : _resend,
          child: Text(_wait > 0 ? tr('Trimite din nou peste {0} s', [_wait]) : tr('Trimite din nou')),
        ),
      ],
    );
  }
}
