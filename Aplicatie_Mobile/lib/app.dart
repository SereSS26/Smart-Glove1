import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart' show NotificationResponse;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'l10n/messages.dart';
import 'core/strings.dart';
import 'l10n/language_picker.dart';
import 'core/tests.dart';
import 'core/theme.dart';
import 'data/emergency_contact.dart';
import 'features/auth/biometric_lock_screen.dart';
import 'features/auth/login_screen.dart';
import 'features/auth/reset_password_screen.dart';
import 'features/doctor/doctor_settings_screen.dart';
import 'features/doctor/patients_screen.dart';
import 'features/doctor/reports_screen.dart';
import 'features/doctor/weekly_summary.dart';
import 'features/history/history_screen.dart';
import 'features/live/live_screen.dart';
import 'features/live/sos_dialog.dart';
import 'features/medications/import_text_screen.dart';
import 'features/medications/scan_screen.dart';
import 'features/onboarding/onboarding_screen.dart';
import 'features/reminders/reminders_screen.dart';
import 'features/settings/settings_screen.dart';
import 'features/tests/test_runner_screen.dart';
import 'services/biometric_auth.dart';
import 'services/feedback.dart';
import 'services/notification_service.dart';
import 'services/share_inbox.dart';
import 'state/providers.dart';
import 'state/clinic_providers.dart';
import 'state/reminder_providers.dart';
import 'state/sync_providers.dart';

final _messengerKey = GlobalKey<ScaffoldMessengerState>();
final _navigatorKey = GlobalKey<NavigatorState>();

class ManusaApp extends ConsumerStatefulWidget {
  const ManusaApp({super.key});

  @override
  ConsumerState<ManusaApp> createState() => _ManusaAppState();
}

class _ManusaAppState extends ConsumerState<ManusaApp> {
  static const _biometricGrace = Duration(seconds: 20);
  AppLifecycleListener? _lifecycle;
  DateTime? _backgroundedAt;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onPause: _markBackground,
      onHide: _markBackground,
      onResume: _checkRelockOnResume,
    );
  }

  void _markBackground() {
    _backgroundedAt ??= DateTime.now();
  }

  void _checkRelockOnResume() {
    final awaySince = _backgroundedAt;
    _backgroundedAt = null;
    if (awaySince == null) return;
    if (DateTime.now().difference(awaySince) < _biometricGrace) return;
    if (ref.read(authProvider) != null && ref.read(biometricEnabledProvider)) {
      ref.read(biometricUnlockedProvider.notifier).lock();
    }
  }

  @override
  void dispose() {
    _lifecycle?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Haptics.enabled = ref.watch(hapticsProvider);
    ref.listen<bool>(passwordRecoveryProvider, (prev, next) {
      if (next && prev != true) {
        _navigatorKey.currentState?.popUntil((r) => r.isFirst);
      }
    });
    final user = ref.watch(authProvider);
    final recovering = ref.watch(passwordRecoveryProvider);
    final locked = user != null && !recovering && ref.watch(biometricEnabledProvider) && !ref.watch(biometricUnlockedProvider);
    return MaterialApp(
      title: S.appTitle,
      navigatorKey: _navigatorKey,
      locale: UiMessages.localeFor(ref.watch(languageProvider)),
      supportedLocales: UiMessages.names.keys.map(UiMessages.localeFor),
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Brightness.light),
      themeMode: ThemeMode.light,
      themeAnimationDuration: Duration.zero,
      scaffoldMessengerKey: _messengerKey,
      builder: (context, child) {
        AppColors.use(Brightness.light);
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle.dark,
          child: Stack(
            fit: StackFit.expand,
            children: [
              child!,
              if (locked) const BiometricLockScreen(),
            ],
          ),
        );
      },
      home: const AuthGate(),
    );
  }
}

/// Alege ce se vede: autentificarea, prima pornire a pacientului sau aplicația rolului.
class AuthGate extends ConsumerWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(authProvider);
    final onboardingDone = ref.watch(settingsProvider.select((s) => s.onboardingDone));
    // Deschisă din linkul „Parolă nouă” din e-mail: întâi parola, apoi aplicația.
    if (ref.watch(passwordRecoveryProvider)) return const NewPasswordScreen();
    if (user == null) return const LoginScreen();
    if (user.isDoctor) return const DoctorShell();
    return onboardingDone ? const PatientShell() : const OnboardingScreen();
  }
}

/// Fila aleasă în aplicația pacientului (Live, Istoric, Remindere, Setări). Se poate schimba de oriunde.
class PatientTab extends Notifier<int> {
  @override
  int build() => 0;
  void go(int tab) => state = tab;
}

final patientTabProvider = NotifierProvider<PatientTab, int>(PatientTab.new);

abstract final class Tabs {
  static const live = 0;
  static const history = 1;
  static const reminders = 2;
  static const settings = 3;
}

/// Aplicația pacientului: cele 4 file, bara de jos și mesajul de alertă.
class PatientShell extends ConsumerStatefulWidget {
  const PatientShell({super.key});

  @override
  ConsumerState<PatientShell> createState() => _PatientShellState();
}

class _PatientShellState extends ConsumerState<PatientShell> {
  final _visitedTabs = <int>{Tabs.live};
  StreamSubscription<int>? _alerts;
  StreamSubscription<NotificationResponse>? _notes;
  StreamSubscription<SharedItem>? _shared;
  AppLifecycleListener? _lifecycle;
  bool _sosOpen = false;
  DateTime? _lastSosAt;

  @override
  void initState() {
    super.initState();
    // Sincronizarea cu serverul: pornește acum și la fiecare revenire în aplicație.
    ref.read(syncProvider);
    _lifecycle = AppLifecycleListener(onResume: () => ref.read(syncProvider.notifier).syncNow());
    // Pornește urmărirea alertelor cât timp aplicația e deschisă.
    _alerts = ref.read(alertServiceProvider).alerts.listen(_showAlert);
    final service = ref.read(notificationsProvider);
    _notes = service.responses.listen(_onNote);
    final inbox = ref.read(shareInboxProvider);
    _shared = inbox.items.listen(_onShared);
    unawaited(_openPendingShares(inbox));
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!service.ready || !mounted) return;
      // Reminderele se reprogramează la fiecare pornire (ex. după o actualizare a aplicației).
      await ref.read(remindersActionsProvider).reschedule();
      final launch = await service.launchResponse();
      if (launch != null && mounted) _onNote(launch);
    });
  }

  @override
  void dispose() {
    _alerts?.cancel();
    _notes?.cancel();
    _shared?.cancel();
    _lifecycle?.dispose();
    super.dispose();
  }

  Future<void> _openPendingShares(ShareInbox inbox) async {
    while (mounted) {
      final item = await inbox.take();
      if (item == null || !mounted) return;
      await _onShared(item);
    }
  }

  /// O rețetă trimisă din altă aplicație: textul merge la import, poza la scanare.
  Future<void> _onShared(SharedItem item) async {
    if (!mounted) return;
    final inbox = ref.read(shareInboxProvider);
    ref.read(patientTabProvider.notifier).go(Tabs.reminders);
    final screen = item.imagePath != null ? ScanScreen(imagePath: item.imagePath) : ImportTextScreen(initial: item.text!.trim());
    try {
      await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));
    } finally {
      if (item.imagePath case final path?) {
        try {
          await inbox.releaseImage(path);
        } catch (_) {
          // Canalul nativ de partajare nu există pe toate platformele.
        }
      }
    }
  }

  /// O apăsare pe o notificare: butoanele de doză se execută, restul deschid locul potrivit.
  Future<void> _onNote(NotificationResponse r) async {
    final tap = NoteTap.parse(r);
    final tabs = ref.read(patientTabProvider.notifier);
    switch (tap) {
      case DoseTap(action: final a?) when a.isNotEmpty:
        await handleDoseAction(tap, ref.read(medicationRepositoryProvider), ref.read(notificationsProvider));
        ref.read(remindersActionsProvider).refresh();
        if (a == NoteAction.taken) showMessage(tr('Am notat doza.'));
      case DoseTap() || OpenReminders():
        tabs.go(Tabs.reminders);
      case TestTap():
        tabs.go(Tabs.live);
        if (mounted) {
          Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const TestRunnerScreen(tests: TestKind.assessment)));
        }
      case null:
        break;
    }
  }

  void _showAlert(int index) {
    final fg = AppColors.isDark ? AppPalette.dark.onAccent : Colors.white;
    _messengerKey.currentState
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          backgroundColor: AppColors.recording,
          duration: const Duration(seconds: 6),
          content: Row(
            children: [
              Icon(Symbols.warning_rounded, color: fg),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  tr('{0}: indice {1}', [tr(S.alertTitle), index]),
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: fg),
                ),
              ),
            ],
          ),
        ),
      );
  }

  Future<void> _handleImpactDetected() async {
    if (_sosOpen || !mounted) return;
    final now = DateTime.now();
    if (_lastSosAt != null && now.difference(_lastSosAt!) < const Duration(seconds: 60)) return;
    _sosOpen = true;
    _lastSosAt = now;
    try {
      await showSosCheckDialog(
        context,
        contact: ref.read(emergencyContactProvider),
        patientName: ref.read(authProvider)?.name,
      );
    } finally {
      _sosOpen = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    ref.listen<bool>(liveProvider.select((l) => !l.stale && (l.packet?.impactDetected ?? false)), (prev, next) {
      if (next && prev != true) unawaited(_handleImpactDetected());
    });
    ref.listen(languageProvider, (_, _) {
      if (ref.read(notificationsProvider).ready) {
        unawaited(ref.read(remindersActionsProvider).reschedule());
      }
    });
    ref.watch(alertServiceProvider);
    final tab = ref.watch(patientTabProvider);
    _visitedTabs.add(tab);
    final textScale = MediaQuery.textScalerOf(context).scale(15) / 15;
    final largeText = textScale > 1.3;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        // IndexedStack păstrează starea fiecărei file când treci de la una la alta.
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: IndexedStack(
              index: tab,
              children: [
                TickerMode(
                  enabled: tab == Tabs.live,
                  child: LiveScreen(active: tab == Tabs.live),
                ),
                _visitedTabs.contains(Tabs.history) ? const HistoryScreen() : const SizedBox.shrink(),
                _visitedTabs.contains(Tabs.reminders) ? const RemindersScreen() : const SizedBox.shrink(),
                _visitedTabs.contains(Tabs.settings) ? const SettingsScreen() : const SizedBox.shrink(),
              ],
            ),
          ),
        ),
      ),
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(
          color: AppColors.surface,
          border: Border(top: BorderSide(color: AppColors.divider)),
        ),
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: NavigationBar(
              height: 80 + 64 * (textScale - 1).clamp(0, 1.5),
              selectedIndex: tab,
              onDestinationSelected: (i) => ref.read(patientTabProvider.notifier).go(i),
              destinations: [
                NavigationDestination(
                  icon: Icon(Symbols.ecg_heart_rounded),
                  selectedIcon: Icon(Symbols.ecg_heart_rounded, fill: 1),
                  label: tr(S.tabLive),
                ),
                NavigationDestination(
                  icon: Icon(Symbols.bar_chart_rounded),
                  selectedIcon: Icon(Symbols.bar_chart_rounded, fill: 1),
                  label: tr(S.tabHistory),
                ),
                NavigationDestination(
                  icon: Icon(Symbols.notifications_rounded),
                  selectedIcon: Icon(Symbols.notifications_rounded, fill: 1),
                  label: largeText ? tr('Doze') : tr(S.tabReminders),
                  tooltip: tr(S.tabReminders),
                ),
                NavigationDestination(
                  icon: Icon(Symbols.tune_rounded),
                  selectedIcon: Icon(Symbols.tune_rounded, fill: 1),
                  label: tr(S.tabSettings),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Aplicația medicului: Pacienți, Rapoarte, Setări.
class DoctorShell extends ConsumerStatefulWidget {
  const DoctorShell({super.key});

  @override
  ConsumerState<DoctorShell> createState() => _DoctorShellState();
}

class _DoctorShellState extends ConsumerState<DoctorShell> {
  int _tab = 0;
  final _visitedTabs = <int>{0};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) syncWeeklySummary(ref);
    });
  }

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    ref.listen(languageProvider, (_, _) {
      ref.invalidate(patientSummariesProvider);
      ref.invalidate(patientDetailProvider);
      unawaited(syncWeeklySummary(ref));
    });
    _visitedTabs.add(_tab);
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: IndexedStack(
          index: _tab,
          children: [
            const PatientsScreen(),
            _visitedTabs.contains(1) ? const ReportsScreen() : const SizedBox.shrink(),
            _visitedTabs.contains(2) ? const DoctorSettingsScreen() : const SizedBox.shrink(),
          ],
        ),
      ),
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(
          color: AppColors.surface,
          border: Border(top: BorderSide(color: AppColors.divider)),
        ),
        child: NavigationBar(
          selectedIndex: _tab,
          onDestinationSelected: (i) => setState(() => _tab = i),
          destinations: [
            NavigationDestination(
              icon: Icon(Symbols.group_rounded),
              selectedIcon: Icon(Symbols.group_rounded, fill: 1),
              label: tr(S.tabPatients),
            ),
            NavigationDestination(
              icon: Icon(Symbols.description_rounded),
              selectedIcon: Icon(Symbols.description_rounded, fill: 1),
              label: tr(S.tabReports),
            ),
            NavigationDestination(
              icon: Icon(Symbols.tune_rounded),
              selectedIcon: Icon(Symbols.tune_rounded, fill: 1),
              label: tr(S.tabSettings),
            ),
          ],
        ),
      ),
    );
  }
}

/// Arată mesaje scurte de oriunde din aplicație (ex. „Moment marcat”).
void showMessage(String text, {String? actionLabel, VoidCallback? onAction}) {
  _messengerKey.currentState
    ?..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(text),
        duration: Duration(seconds: actionLabel == null ? 4 : 5),
        action: actionLabel == null ? null : SnackBarAction(label: actionLabel, onPressed: onAction ?? () {}),
      ),
    );
}
