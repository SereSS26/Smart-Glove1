import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../app.dart';
import '../../core/adaptive_row.dart';
import '../../core/contract.dart';
import '../../core/format.dart';
import '../../core/strings.dart';
import '../../core/fit_words.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/emergency_contact.dart';
import '../../data/settings_store.dart';
import '../../l10n/language_picker.dart';
import '../../l10n/messages.dart';
import '../../services/biometric_auth.dart';
import '../../services/feedback.dart';
import '../../state/providers.dart';
import '../../state/reminder_providers.dart';
import '../../ui/ui.dart';
import '../calibrate/calibrate_screen.dart';
import '../connect/connect_screen.dart';
import '../connect/glove_status.dart';
import 'account_widgets.dart';
import 'emergency_contact_screen.dart';
import 'info_screens.dart';
import 'theme_picker.dart';

/// Pagina de setări a pacientului: curată, aerisită și strict cu opțiunile utile.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  void _open(BuildContext context, Widget screen) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tr = translationsOf(context);
    final settings = ref.watch(settingsProvider);
    final source = ref.watch(gloveSourceProvider);
    final link = ref.watch(gloveLinkProvider).value ?? source.link;
    final packet = ref.watch(liveProvider.select((l) => l.stale ? null : l.packet));
    final notifier = ref.read(settingsProvider.notifier);
    final user = ref.watch(authProvider);

    void setThreshold(int value) {
      final v = value.clamp(AppSettings.minThreshold, AppSettings.maxThreshold);
      notifier.update((s) => s.copyWith(alertThreshold: v));
      source.send(ControlCommand.alertThreshold, v);
    }

    final gloveState = [
      gloveStatusLabel(link, receiving: packet != null),
      if (packet?.batteryPercent case final battery?) tr('baterie {0} %', [battery]),
    ].join(' · ');

    final remPrefs = ref.watch(reminderPrefsProvider);
    final sosContact = ref.watch(emergencyContactProvider);
    Widget label(String text) => Padding(padding: const EdgeInsets.fromLTRB(4, 20, 4, 8), child: SectionLabel(text));

    return ListView(
      padding: const EdgeInsets.fromLTRB(AppSizes.pagePadding, 16, AppSizes.pagePadding, 28),
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 8,
          children: [PageTitle(tr(S.settingsTitle)), const LanguagePicker()],
        ),
        if (user != null) ...[const SizedBox(height: 16), ProfileCard(user: user)],
        label(tr(S.gloveSection)),
        SettingsGroup(
          children: [
            NavRow(
              icon: Symbols.back_hand_rounded,
              title: source.deviceName ?? tr('Nicio mănușă aleasă'),
              subtitle: gloveState,
              onTap: () => _open(context, const ConnectScreen()),
            ),
            NavRow(
              icon: Symbols.tune_rounded,
              title: tr(S.calibration),
              subtitle:
                  '${tr(S.lastCalibration)} ${settings.lastCalibration == null ? tr(S.neverCalibrated) : Fmt.dayAndTime(settings.lastCalibration!)}',
              onTap: () => _open(context, const CalibrateScreen()),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
              child: AdaptiveRow(
                minChildWidth: 130,
                spacing: 8,
                side: StepperField(
                  valueWidth: 46,
                  value: '${settings.alertThreshold}',
                  minusLabel: tr(S.decrease),
                  plusLabel: tr(S.increase),
                  onMinus: () => setThreshold(settings.alertThreshold - AppSettings.thresholdStep),
                  onPlus: () => setThreshold(settings.alertThreshold + AppSettings.thresholdStep),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(color: AppColors.accentSoft, borderRadius: BorderRadius.circular(12)),
                      child: Icon(Symbols.notifications_active_rounded, size: 22, color: AppColors.accentDark),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          FitWords.text(tr(S.alertThreshold), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                          FitWords.text(tr(S.alertThresholdHint), style: TextStyle(fontSize: 15, color: AppColors.textMuted)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        if (!kIsWeb) ...[
          label(tr('Notificări')),
          SettingsGroup(
            children: [
              SwitchRow(
                title: tr('Medicamente'),
                value: remPrefs.meds,
                onChanged: (v) => ref.read(reminderPrefsProvider.notifier).update((p) => p.copyWith(meds: v)),
              ),
              SwitchRow(
                title: tr('Testul zilnic'),
                value: remPrefs.tests,
                onChanged: (v) => ref.read(reminderPrefsProvider.notifier).update((p) => p.copyWith(tests: v)),
              ),
              SwitchRow(
                title: tr('Stoc mic'),
                value: remPrefs.stock,
                onChanged: (v) => ref.read(reminderPrefsProvider.notifier).update((p) => p.copyWith(stock: v)),
              ),
            ],
          ),
        ],
        label(tr(S.appSection)),
        SettingsGroup(
          children: [
            if (ref.watch(biometricSupportedProvider).value == true)
              SwitchRow(
                title: tr('Face ID / amprentă'),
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
                  Text(tr(S.theme), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 10),
                  const ThemePicker(),
                ],
              ),
            ),
            SwitchRow(
              title: tr('Ghidare vocală'),
              value: ref.watch(voiceGuideEnabledProvider),
              onChanged: (v) => ref.read(voiceGuideEnabledProvider.notifier).set(v),
            ),
            SwitchRow(
              title: tr('Vibrație'),
              value: ref.watch(hapticsProvider),
              onChanged: (v) => ref.read(hapticsProvider.notifier).set(v),
            ),
            NavRow(
              icon: Symbols.emergency_rounded,
              title: tr('Contact SOS'),
              subtitle: sosContact == null
                  ? tr('Neconfigurat')
                  : [if (sosContact.name.isNotEmpty) sosContact.name, if (sosContact.phone.isNotEmpty) sosContact.phone].join(' · '),
              onTap: () => _open(context, const EmergencyContactScreen()),
            ),
            NavRow(icon: Symbols.menu_book_rounded, title: tr(S.instructions), onTap: () => _open(context, const InstructionsScreen())),
            NavRow(icon: Symbols.info_rounded, title: tr(S.about), onTap: () => _open(context, const AboutScreen())),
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
