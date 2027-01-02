import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../l10n/messages.dart';
import '../../auth/auth.dart';
import '../../core/fit_words.dart';
import '../../core/strings.dart';
import '../../core/theme.dart';
import '../../core/leave_guard.dart';
import '../../state/providers.dart';
import '../../ui/ui.dart';
import 'care_code_screen.dart';
import 'delete_account_screen.dart';
import 'privacy_screen.dart';

/// Cercul cu inițialele utilizatorului.
class Avatar extends StatelessWidget {
  const Avatar({super.key, required this.initials, this.size = 48, this.background, this.foreground});

  final String initials;
  final double size;
  final Color? background;
  final Color? foreground;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(shape: BoxShape.circle, color: background ?? AppColors.accentSoft),
      alignment: Alignment.center,
      child: Text(
        initials,
        textScaler: TextScaler.noScaling,
        style: TextStyle(fontSize: size * 0.36, fontWeight: FontWeight.w600, color: foreground ?? AppColors.accentDark),
      ),
    );
  }
}

/// Cartonașul de profil din Setări: inițiale, nume, e-mail și, la pacient, codul pentru medic.
class ProfileCard extends StatelessWidget {
  const ProfileCard({super.key, required this.user});

  final AppUser user;

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    final subtitle = [
      if (user.details.trim().isNotEmpty) tr(user.details.trim()),
      user.isDemo ? tr('mod demonstrativ') : user.email.trim(),
    ].where((s) => s.isNotEmpty).join(' · ');
    return SettingsGroup(
      icons: true,
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Avatar(initials: user.initials, size: 56),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FitWords.text(user.name, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w600)),
                    FitWords.text(subtitle, style: TextStyle(fontSize: 15, color: AppColors.textMuted)),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (user.isPatient && user.code != null)
          NavRow(
            icon: Symbols.qr_code_2_rounded,
            iconColor: AppColors.healthTeal,
            title: tr('Codul pentru medic'),
            subtitle: '${user.code} · ${tr('cine îmi vede datele')}',
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const CareCodeScreen())),
          ),
      ],
    );
  }
}

/// „Contul”: confidențialitatea și ștergerea, la fel pentru pacient și medic.
class AccountSection extends ConsumerWidget {
  const AccountSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tr = translationsOf(context);
    final demo = ref.watch(authProvider.select((user) => user?.isDemo ?? false));
    void open(Widget page) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
    return SettingsGroup(
      icons: true,
      children: [
        NavRow(
          icon: Symbols.shield_person_rounded,
          iconColor: AppColors.accent,
          title: tr('Datele mele'),
          subtitle: tr('ce se păstrează, unde și cine vede'),
          onTap: () => open(const PrivacyScreen()),
        ),
        NavRow(
          icon: Symbols.delete_forever_rounded,
          title: demo ? tr('Șterge datele demonstrative') : tr('Șterge contul și datele'),
          danger: true,
          onTap: () => open(const DeleteAccountScreen()),
        ),
      ],
    );
  }
}

/// Întreabă „Ieși din cont?” și, la confirmare, iese.
Future<void> confirmLogout(BuildContext context, WidgetRef ref) async {
  // Butonul poate ieși de pe ecran cât e deschisă întrebarea (telefon întors), iar „ref” merge odată cu el.
  final account = ref.read(authProvider.notifier);
  final ok = await confirmDialog(context, title: tr(S.logoutConfirm), body: tr(S.logoutBody), confirmLabel: tr(S.logout));
  if (ok) await account.signOut();
}

/// Butonul „Ieși din cont”, cu confirmare.
class LogoutButton extends ConsumerWidget {
  const LogoutButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tr = translationsOf(context);
    return OutlinedButton.icon(
      style: OutlinedButton.styleFrom(
        backgroundColor: AppColors.surface,
        foregroundColor: AppColors.badFg,
        minimumSize: const Size.fromHeight(56),
      ),
      onPressed: () => confirmLogout(context, ref),
      icon: const Icon(Symbols.logout_rounded),
      label: Text(tr(S.logout)),
    );
  }
}
