import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../app.dart';
import '../../core/strings.dart';
import '../../core/theme.dart';
import '../../core/fit_words.dart';
import '../../core/widgets.dart';
import '../../l10n/language_picker.dart';
import '../../l10n/messages.dart';
import '../../services/biometric_auth.dart';
import '../../state/providers.dart';
import '../../ui/ui.dart';
import '../settings/account_widgets.dart';
import '../settings/info_screens.dart';
import '../settings/theme_picker.dart';
import 'doctor_prefs.dart';
import 'weekly_summary.dart';

/// Setările medicului: profil, notificări, exportul implicit, despre și ieșirea din cont.
class DoctorSettingsScreen extends ConsumerWidget {
  const DoctorSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tr = translationsOf(context);
    final user = ref.watch(authProvider);
    final prefs = ref.watch(doctorPrefsProvider);
    final notifier = ref.read(doctorPrefsProvider.notifier);
    Widget label(String text) => Padding(padding: const EdgeInsets.fromLTRB(4, 20, 4, 8), child: SectionLabel(text));

    return AppPage(
      title: tr(S.settingsTitle),
      showBack: false,
      trailing: const LanguagePicker(),
      children: [
        if (user != null) ProfileCard(user: user),
        if (!kIsWeb) ...[
          label(tr('Notificări')),
          SettingsGroup(
            icons: true,
            children: [
              SwitchRow(
                icon: Symbols.summarize_rounded,
                iconColor: AppColors.healthRed,
                title: tr('Rezumatul săptămânal'),
                subtitle: tr('luni, la 09:00 · pacienții de urmărit'),
                value: prefs.weeklySummary,
                onChanged: (v) async {
                  if (v) {
                    try {
                      await ref.read(notificationsProvider).requestPermission();
                    } catch (_) {}
                  }
                  if (!context.mounted) return;
                  notifier.update((p) => p.copyWith(weeklySummary: v));
                  syncWeeklySummary(ref);
                },
              ),
            ],
          ),
        ],
        label(tr('Export')),
        SettingsGroup(
          icons: true,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  FitWords.text(tr('Format implicit'), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 8),
                  AppSegmented<bool>(
                    options: const [Choice(true, 'PDF'), Choice(false, 'CSV')],
                    selected: prefs.pdf,
                    onChanged: (v) => notifier.update((p) => p.copyWith(pdf: v)),
                  ),
                  const SizedBox(height: 14),
                  FitWords.text(tr('Perioada implicită'), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 8),
                  AppSegmented<int>(
                    options: [Choice(7, tr('7 zile')), Choice(30, tr('30 de zile')), Choice(90, tr('90 de zile'))],
                    selected: prefs.days,
                    onChanged: (v) => notifier.update((p) => p.copyWith(days: v)),
                  ),
                ],
              ),
            ),
          ],
        ),
        label(tr(S.appSection)),
        SettingsGroup(
          icons: true,
          children: [
            if (ref.watch(biometricSupportedProvider).value == true)
              SwitchRow(
                icon: Symbols.fingerprint_rounded,
                iconColor: AppColors.ok,
                title: tr('Deblocare cu Face ID / amprentă'),
                subtitle: tr('intrare rapidă și sigură fără să tastezi parola'),
                value: ref.watch(biometricEnabledProvider),
                onChanged: (v) async {
                  if (v) {
                    final ok = await ref.read(biometricServiceProvider).authenticate();
                    if (!context.mounted) return;
                    if (!ok) {
                      showMessage(tr('Nu s-a putut activa deblocarea biometrică.'));
                      return;
                    }
                    ref.read(biometricUnlockedProvider.notifier).unlock();
                  }
                  await ref.read(biometricEnabledProvider.notifier).set(v);
                },
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  RowLabel(icon: Symbols.contrast_rounded, iconColor: AppColors.healthIndigo, title: tr(S.theme)),
                  const SizedBox(height: 12),
                  const ThemePicker(),
                ],
              ),
            ),
            NavRow(
              icon: Symbols.info_rounded,
              iconColor: AppColors.mutedDot,
              title: tr('Despre aplicație'),
              subtitle: tr(S.notMedicalDevice),
              onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const AboutScreen())),
            ),
          ],
        ),
        label(tr('Contul')),
        const AccountSection(),
        const SizedBox(height: 22),
        const LogoutButton(),
      ],
    );
  }
}
