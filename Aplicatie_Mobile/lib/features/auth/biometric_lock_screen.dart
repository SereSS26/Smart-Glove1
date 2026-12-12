import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../core/strings.dart';
import '../../core/theme.dart';
import '../../l10n/messages.dart';
import '../../services/biometric_auth.dart';
import '../../state/providers.dart';
import '../../ui/ui.dart';

/// Ecran de deblocare rapidă cu Face ID / Touch ID / amprentă, cu ieșire sigură către parolă.
class BiometricLockScreen extends ConsumerStatefulWidget {
  const BiometricLockScreen({super.key});

  @override
  ConsumerState<BiometricLockScreen> createState() => _BiometricLockScreenState();
}

class _BiometricLockScreenState extends ConsumerState<BiometricLockScreen> {
  bool _checking = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _unlock());
  }

  Future<void> _unlock() async {
    if (_checking) return;
    setState(() {
      _checking = true;
      _failed = false;
    });
    final ok = await ref.read(biometricServiceProvider).authenticate();
    if (!mounted) return;
    if (ok) {
      ref.read(biometricUnlockedProvider.notifier).unlock();
    } else {
      setState(() {
        _checking = false;
        _failed = true;
      });
    }
  }

  Future<void> _usePassword() async {
    // Ieșim întâi din cont, ca să nu apară niciodată scurt ecranul pacientului/medicului.
    await ref.read(authProvider.notifier).signOut();
  }

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    final user = ref.watch(authProvider);
    return Scaffold(
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            stops: const [0, 0.38, 1],
            colors: [AppColors.accentSoft.withValues(alpha: 0.75), AppColors.background, AppColors.background],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 84,
                        height: 84,
                        decoration: BoxDecoration(
                          color: AppColors.surface,
                          borderRadius: BorderRadius.circular(26),
                          border: Border.all(color: AppColors.borderStrong, width: 1.5),
                          boxShadow: AppShadows.card,
                        ),
                        alignment: Alignment.center,
                        child: Icon(Symbols.fingerprint_rounded, size: 46, color: AppColors.accentDark),
                      ),
                    ),
                    const SizedBox(height: 18),
                    Text(
                      S.appTitle,
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800, letterSpacing: -0.3),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      user == null
                          ? tr('Deblochează aplicația pentru a continua')
                          : tr('Bine ai revenit, {0}', [user.shortName]),
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 18, color: AppColors.textMuted),
                    ),
                    const SizedBox(height: 28),
                    GradientButton(
                      label: _checking ? tr('Se verifică…') : tr('Deblochează'),
                      icon: Symbols.fingerprint_rounded,
                      onPressed: _checking ? null : _unlock,
                    ),
                    if (_failed) ...[
                      const SizedBox(height: 12),
                      Text(
                        tr('Nu s-a confirmat identitatea. Încearcă din nou sau intră cu parola.'),
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.recordingText),
                      ),
                    ],
                    const SizedBox(height: 12),
                    TextButton(
                      onPressed: _checking ? null : _usePassword,
                      child: Text(tr('Intră cu e-mail și parolă')),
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
}
