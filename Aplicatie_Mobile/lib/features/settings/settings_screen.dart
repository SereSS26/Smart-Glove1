import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../l10n/messages.dart';
import '../../app.dart';
import '../../core/contract.dart';
import '../../core/format.dart';
import '../../core/glove_source.dart';
import '../../core/strings.dart';
import '../../l10n/language_picker.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/demo_seed.dart';
import '../../data/settings_store.dart';
import '../../services/feedback.dart';
import '../../services/voice_api.dart';
import '../../state/providers.dart';
import '../../state/reminder_providers.dart';
import '../../state/sync_providers.dart';
import '../../ui/gallery_screen.dart';
import '../../ui/ui.dart';
import '../calibrate/calibrate_screen.dart';
import '../connect/connect_screen.dart';
import '../connect/source_picker.dart';
import 'account_widgets.dart';
import 'info_screens.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  void _open(BuildContext context, Widget screen) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));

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
    Widget label(String text) => Padding(padding: const EdgeInsets.fromLTRB(4, 18, 4, 8), child: SectionLabel(text));

    return ListView(
      padding: const EdgeInsets.fromLTRB(AppSizes.pagePadding, 14, AppSizes.pagePadding, 24),
      children: [
        Text(tr(S.settingsTitle), style: Theme.of(context).textTheme.headlineMedium),
        const SizedBox(height: 12),
        const LanguagePicker(),
        if (user != null) ...[const SizedBox(height: 12), ProfileCard(user: user)],
        if (ref.watch(syncProvider.select((s) => s.enabled))) ...[const SizedBox(height: 12), const SyncRow()],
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
            const Padding(padding: EdgeInsets.fromLTRB(16, 14, 16, 16), child: SourcePicker()),
          ],
        ),
        label(tr(S.alertsSection)),
        SettingsGroup(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 10, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(tr(S.alertThreshold), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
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
        label(tr(S.appSection)),
        SettingsGroup(
          children: [
            SwitchRow(
              title: tr('Vibrație pe telefon'),
              subtitle: tr('un puls scurt al telefonului confirmă apăsarea'),
              value: ref.watch(hapticsProvider),
              onChanged: (v) => ref.read(hapticsProvider.notifier).set(v),
            ),
            SwitchRow(
              title: tr('Ghidare vocală în teste'),
              subtitle: tr('telefonul citește instrucțiunile cu voce'),
              value: ref.watch(voiceGuideEnabledProvider),
              onChanged: (v) => ref.read(voiceGuideEnabledProvider.notifier).set(v),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(tr(S.theme), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 10),
                  AppSegmented<ThemeMode>(
                    options: [
                      Choice(ThemeMode.system, tr(S.themeSystem)),
                      Choice(ThemeMode.light, tr(S.themeLight)),
                      Choice(ThemeMode.dark, tr(S.themeDark)),
                    ],
                    selected: settings.themeMode,
                    onChanged: (v) => notifier.update((s) => s.copyWith(themeMode: v)),
                  ),
                ],
              ),
            ),
            if (settings.demoMode)
              NavRow(
                title: tr(S.addDemoData),
                icon: Symbols.add_chart_rounded,
                onTap: () async {
                  showMessage(tr('Pregătesc 3 luni de date demo…'));
                  await addDemoMonths(ref.read(databaseProvider), threshold: settings.alertThreshold);
                  ref.invalidate(historyProvider);
                  showMessage(tr(S.demoDataAdded));
                },
              ),
            NavRow(
              icon: Symbols.graphic_eq_rounded,
              title: tr('Server analiză vocală (AI)'),
              subtitle: settings.voiceServerUrl,
              onTap: () => _editVoiceServer(context, settings.voiceServerUrl, (u) => notifier.update((s) => s.copyWith(voiceServerUrl: u))),
            ),
            NavRow(icon: Symbols.menu_book_rounded, title: tr(S.instructions), onTap: () => _open(context, const InstructionsScreen())),
            NavRow(
              icon: Symbols.info_rounded,
              title: tr(S.about),
              subtitle: tr(S.notMedicalDevice),
              onTap: () => _open(context, const AboutScreen()),
            ),
            if (kDebugMode)
              NavRow(
                icon: Symbols.widgets_rounded,
                title: tr(S.gallery),
                subtitle: tr(S.galleryHint),
                onTap: () => _open(context, const GalleryScreen()),
              ),
          ],
        ),
        const SizedBox(height: 20),
        const LogoutButton(),
      ],
    );
  }

  Future<void> _editVoiceServer(BuildContext context, String current, ValueChanged<String> onSave) async {
    final controller = TextEditingController(text: current);
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(tr('Server analiză vocală (AI)')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tr(
                'Adresă FastAPI (ex. http://127.0.0.1:8000 prin adb reverse, http://10.0.2.2:8000 pe emulator sau IP-ul PC-ului în Wi-Fi):',
              ),
              style: TextStyle(fontSize: 14),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: controller,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(border: OutlineInputBorder(), hintText: 'http://127.0.0.1:8000'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () async {
              final ok = await const VoiceApiClient().checkHealth(controller.text);
              showMessage(ok ? tr('Serverul vocal este activ!') : tr('Nu mă pot conecta la server.'));
            },
            child: Text(tr('Testează')),
          ),
          TextButton(onPressed: () => Navigator.pop(c), child: Text(tr(S.cancel))),
          FilledButton(
            onPressed: () {
              final v = controller.text.trim();
              if (v.isNotEmpty) onSave(v);
              Navigator.pop(c);
            },
            child: Text(tr('Salvează')),
          ),
        ],
      ),
    );
    controller.dispose();
  }
}
