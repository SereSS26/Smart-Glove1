import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../app.dart';
import '../../core/contract.dart';
import '../../core/format.dart';
import '../../core/glove_source.dart';
import '../../core/strings.dart';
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
import '../live/sos_dialog.dart';
import 'account_widgets.dart';
import 'info_screens.dart';

/// Pagina de setări a pacientului: curată, aerisită și strict cu opțiunile utile.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  void _open(BuildContext context, Widget screen) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));

  Future<void> _editEmergencyContact(BuildContext context, WidgetRef ref) async {
    final current = ref.read(emergencyContactProvider);
    final nameCtrl = TextEditingController(text: current?.name ?? '');
    final phoneCtrl = TextEditingController(text: current?.phone ?? '');
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (c) => Padding(
        padding: EdgeInsets.fromLTRB(AppSizes.pagePadding, 0, AppSizes.pagePadding, MediaQuery.viewInsetsOf(c).bottom + 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(tr('Contact de urgență (SOS)'), style: Theme.of(c).textTheme.titleLarge),
            const SizedBox(height: 6),
            Text(
              tr('Apare automat în alerta „Ești bine?” dacă mănușa detectează un impact brusc.'),
              style: TextStyle(fontSize: 14, color: AppColors.textMuted),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: nameCtrl,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(labelText: tr('Nume persoană de contact'), hintText: tr('ex. Maria Popescu')),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: phoneCtrl,
              keyboardType: TextInputType.phone,
              decoration: InputDecoration(labelText: tr('Număr de telefon'), hintText: '07xx xxx xxx'),
            ),
            const SizedBox(height: 16),
            GradientButton(label: tr('Salvează contactul'), icon: Symbols.check_rounded, onPressed: () => Navigator.pop(c, 'save')),
            const SizedBox(height: 10),
            OutlineBigButton(
              icon: Symbols.sos_rounded,
              title: tr('Testează alerta SOS'),
              centered: true,
              onPressed: () => Navigator.pop(c, 'test'),
            ),
          ],
        ),
      ),
    );
    final name = nameCtrl.text.trim();
    final phone = phoneCtrl.text.trim();
    nameCtrl.dispose();
    phoneCtrl.dispose();

    if (action == 'save') {
      final next = (name.isEmpty && phone.isEmpty) ? null : EmergencyContact(name: name, phone: phone);
      await ref.read(emergencyContactProvider.notifier).set(next);
      showMessage(next == null ? tr('Contactul de urgență a fost șters.') : tr('Contactul de urgență a fost salvat.'));
    } else if (action == 'test' && context.mounted) {
      final preview = (name.isNotEmpty || phone.isNotEmpty) ? EmergencyContact(name: name, phone: phone) : ref.read(emergencyContactProvider);
      await showSosCheckDialog(context, contact: preview, patientName: ref.read(authProvider)?.name);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tr = translationsOf(context);
    final settings = ref.watch(settingsProvider);
    final source = ref.watch(gloveSourceProvider);
    final connection = ref.watch(connectionProvider).value ?? GloveConnection.disconnected;
    final packet = ref.watch(liveProvider.select((l) => l.stale ? null : l.packet));
    final notifier = ref.read(settingsProvider.notifier);
    final user = ref.watch(authProvider);

    void setThreshold(int value) {
      final v = value.clamp(AppSettings.minThreshold, AppSettings.maxThreshold);
      notifier.update((s) => s.copyWith(alertThreshold: v));
      source.send(ControlCommand.alertThreshold, v);
    }

    final gloveState = switch (connection) {
      GloveConnection.connected =>
        packet == null ? tr('conectată · fără date') : tr('conectată · {0}', [packet.onUsb ? 'USB' : '${packet.batteryPercent} %']),
      GloveConnection.connecting => tr(S.gloveConnecting).toLowerCase(),
      GloveConnection.disconnected => tr('deconectată'),
    };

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
          children: [
            Text(tr(S.settingsTitle), style: Theme.of(context).textTheme.headlineMedium),
            const LanguagePicker(),
          ],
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
                        Text(tr(S.alertThreshold), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                        Text(tr(S.alertThresholdHint), style: TextStyle(fontSize: 15, color: AppColors.textMuted)),
                      ],
                    ),
                  ),
                  StepperField(
                    value: '${settings.alertThreshold}',
                    minusLabel: tr(S.decrease),
                    plusLabel: tr(S.increase),
                    onMinus: () => setThreshold(settings.alertThreshold - AppSettings.thresholdStep),
                    onPlus: () => setThreshold(settings.alertThreshold + AppSettings.thresholdStep),
                  ),
                ],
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
                subtitle: tr('la ora fiecărei doze, cu „Am luat” și „Amână”'),
                value: remPrefs.meds,
                onChanged: (v) => ref.read(reminderPrefsProvider.notifier).update((p) => p.copyWith(meds: v)),
              ),
              SwitchRow(
                title: tr('Testul zilnic'),
                subtitle: tr('la ora din reminderul de test'),
                value: remPrefs.tests,
                onChanged: (v) => ref.read(reminderPrefsProvider.notifier).update((p) => p.copyWith(tests: v)),
              ),
              SwitchRow(
                title: tr('Stoc mic'),
                subtitle: tr('când un medicament mai ajunge pentru puține zile'),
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
                title: tr('Deblocare cu Face ID / amprentă'),
                subtitle: tr('intrare rapidă și sigură fără să tastezi parola'),
                value: ref.watch(biometricEnabledProvider),
                onChanged: (v) async {
                  if (v) {
                    final ok = await ref.read(biometricServiceProvider).authenticate();
                    if (!ok) {
                      showMessage(tr('Nu s-a putut activa deblocarea biometrică.'));
                      return;
                    }
                    ref.read(biometricUnlockedProvider.notifier).unlock();
                  }
                  await ref.read(biometricEnabledProvider.notifier).set(v);
                },
              ),
            SwitchRow(
              title: tr('Ghidare vocală în teste'),
              subtitle: tr('telefonul citește instrucțiunile cu voce'),
              value: ref.watch(voiceGuideEnabledProvider),
              onChanged: (v) => ref.read(voiceGuideEnabledProvider.notifier).set(v),
            ),
            SwitchRow(
              title: tr('Vibrație pe telefon'),
              subtitle: tr('un puls scurt al telefonului confirmă apăsarea'),
              value: ref.watch(hapticsProvider),
              onChanged: (v) => ref.read(hapticsProvider.notifier).set(v),
            ),
            NavRow(
              icon: Symbols.emergency_rounded,
              title: tr('Contact de urgență (SOS)'),
              subtitle: sosContact == null
                  ? tr('neconfigurat · alertă automată la șoc brusc')
                  : [if (sosContact.name.isNotEmpty) sosContact.name, if (sosContact.phone.isNotEmpty) sosContact.phone].join(' · '),
              onTap: () => _editEmergencyContact(context, ref),
            ),
            NavRow(icon: Symbols.menu_book_rounded, title: tr(S.instructions), onTap: () => _open(context, const InstructionsScreen())),
            NavRow(
              icon: Symbols.info_rounded,
              title: tr(S.about),
              subtitle: tr(S.notMedicalDevice),
              onTap: () => _open(context, const AboutScreen()),
            ),
          ],
        ),
        const SizedBox(height: 22),
        const LogoutButton(),
      ],
    );
  }
}
