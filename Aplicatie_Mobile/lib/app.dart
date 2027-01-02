import 'dart:async';

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart' show NotificationResponse;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'l10n/messages.dart';
import 'core/fit_words.dart';
import 'core/responsive.dart';
import 'core/strings.dart';
import 'core/tap_pause.dart';
import 'l10n/language_picker.dart';
import 'core/tests.dart';
import 'core/theme.dart';
import 'core/glove_source.dart' show GloveIssue;
import 'data/emergency_contact.dart';
import 'data/safety_event.dart';
import 'auth/auth.dart' show UserRole;
import 'features/assistant/assistant_screen.dart';
import 'features/assistant/assistant_widgets.dart';
import 'features/auth/biometric_lock_screen.dart';
import 'features/auth/doctor_verification_screen.dart';
import 'features/auth/login_screen.dart';
import 'features/auth/reset_password_screen.dart';
import 'features/doctor/doctor_settings_screen.dart';
import 'features/doctor/patients_screen.dart';
import 'features/doctor/reports_screen.dart';
import 'features/doctor/weekly_summary.dart';
import 'features/browse/browse_screen.dart';
import 'features/history/history_screen.dart';
import 'features/medications/import_text_screen.dart';
import 'features/medications/scan_screen.dart';
import 'features/onboarding/onboarding_screen.dart';
import 'features/settings/sos_dialog.dart';
import 'features/summary/summary_data.dart';
import 'features/summary/summary_screen.dart';
import 'features/tests/test_runner_screen.dart';
import 'services/biometric_auth.dart';
import 'services/feedback.dart';
import 'services/notification_service.dart';
import 'services/phone_settings.dart';
import 'services/share_inbox.dart';
import 'state/providers.dart';
import 'state/clinic_providers.dart';
import 'state/reminder_providers.dart';
import 'state/sync_providers.dart';
import 'ui/app_side_menu.dart';
import 'ui/app_tab_bar.dart';
import 'ui/logo.dart';

final _messengerKey = GlobalKey<ScaffoldMessengerState>();
final _navigatorKey = GlobalKey<NavigatorState>();

class ManusaApp extends ConsumerStatefulWidget {
  const ManusaApp({super.key});

  @override
  ConsumerState<ManusaApp> createState() => _ManusaAppState();
}

class _ManusaAppState extends ConsumerState<ManusaApp> {
  /// O ieșire scurtă (un apel, o altă aplicație) nu cere deblocare din nou.
  static const _grace = Duration(seconds: 20);

  /// Medicul are pe ecran datele altor oameni: sesiunea lui se blochează și fără Face ID pornit.
  static const _doctorTimeout = Duration(minutes: 15);

  final _tapPause = TapPause();
  AppLifecycleListener? _lifecycle;
  DateTime? _awaySince;
  bool _covered = false;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      // La ieșire, telefonul face o poză a ecranului pentru lista de aplicații.
      onInactive: () => setState(() => _covered = true),
      onHide: () => _awaySince ??= DateTime.now(),
      onResume: _onResume,
    );
  }

  Future<void> _onResume() async {
    setState(() => _covered = false);
    final since = _awaySince;
    _awaySince = null;
    final user = ref.read(authProvider);
    if (since == null || user == null) return;
    final away = DateTime.now().difference(since);
    final lock = ref.read(biometricUnlockedProvider.notifier);
    if (ref.read(biometricEnabledProvider)) {
      if (away >= _grace) lock.lock();
    } else if (user.isDoctor && !user.isDemo && away >= _doctorTimeout && await ref.read(biometricServiceProvider).isSupported()) {
      ref.read(sessionTimedOutProvider.notifier).expire();
    }
  }

  @override
  void dispose() {
    _tapPause.dispose();
    _lifecycle?.dispose();
    super.dispose();
  }

  /// Culorile vin din [AppColors], deci la schimbarea temei se redesenează tot ce e pe ecran.
  void _applyTheme(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    if (AppColors.isDark == (brightness == Brightness.dark)) return;
    AppColors.use(brightness);
    void redraw(Element element) {
      element.markNeedsBuild();
      element.visitChildren(redraw);
    }

    (context as Element).visitChildren(redraw);
  }

  @override
  Widget build(BuildContext context) {
    Haptics.enabled = ref.watch(hapticsProvider);
    ref.listen<bool>(passwordRecoveryProvider, (prev, next) {
      if (next && prev != true) {
        _navigatorKey.currentState?.popUntil((r) => r.isFirst);
      }
    });
    // Ieșirea din cont, din orice ecran, închide și ecranele deschise deasupra.
    ref.listen(authProvider.select((user) => user?.id), (prev, next) {
      if (prev != null && prev != next) _navigatorKey.currentState?.popUntil((r) => r.isFirst);
    });
    final user = ref.watch(authProvider);
    final recovering = ref.watch(passwordRecoveryProvider);
    final lockOn = user != null && ref.watch(biometricEnabledProvider);
    final locked = user != null && !recovering && (lockOn && !ref.watch(biometricUnlockedProvider) || ref.watch(sessionTimedOutProvider));
    unawaited(ref.read(phoneSettingsProvider).hideInRecents(lockOn));
    final mode = ref.watch(settingsProvider.select((s) => s.themeMode));
    final dark = switch (mode) {
      ThemeMode.dark => true,
      ThemeMode.light => false,
      ThemeMode.system => MediaQuery.platformBrightnessOf(context) == Brightness.dark,
    };
    return MaterialApp(
      title: S.appTitle,
      navigatorKey: _navigatorKey,
      navigatorObservers: [_tapPause],
      locale: UiMessages.localeFor(ref.watch(languageProvider)),
      supportedLocales: UiMessages.names.keys.map(UiMessages.localeFor),
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      debugShowCheckedModeBanner: false,
      // Culoarea barei browserului și a cardului din lista de aplicații: fondul paginii, ca marginile să nu se vadă.
      color: dark ? AppPalette.dark.background : AppPalette.light.background,
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      themeMode: mode,
      themeAnimationDuration: Duration.zero,
      scrollBehavior: const _PhoneScroll(),
      scaffoldMessengerKey: _messengerKey,
      builder: (context, child) {
        _applyTheme(context);
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: AppColors.isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
          child: Stack(
            fit: StackFit.expand,
            children: [
              // Sub ecranul de blocare nu se citește nimic, nici cu cititorul de ecran.
              ExcludeSemantics(
                excluding: locked,
                child: TapPauseArea(pause: _tapPause, child: child!),
              ),
              if (locked) const BiometricLockScreen(),
              if (_covered && lockOn) const _PrivacyCover(),
            ],
          ),
        );
      },
      home: const AuthGate(),
    );
  }
}

/// Derularea de pe iPhone, peste tot: pagina sare puțin la capete, iar linia subțire din dreapta se vede doar cât se mișcă.
class _PhoneScroll extends MaterialScrollBehavior {
  const _PhoneScroll();

  /// Și cu mouse-ul se trage de pagină, ca pe telefon.
  @override
  Set<PointerDeviceKind> get dragDevices => PointerDeviceKind.values.toSet();

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) => const BouncingScrollPhysics();

  @override
  Widget buildOverscrollIndicator(BuildContext context, Widget child, ScrollableDetails details) => child;

  @override
  Widget buildScrollbar(BuildContext context, Widget child, ScrollableDetails details) =>
      axisDirectionToAxis(details.direction) == Axis.vertical
      ? RawScrollbar(
          controller: details.controller,
          interactive: false,
          thickness: 3,
          radius: const Radius.circular(2),
          mainAxisMargin: 4,
          crossAxisMargin: 3,
          thumbColor: AppColors.text.withValues(alpha: 0.35),
          timeToFade: const Duration(milliseconds: 900),
          child: child,
        )
      : child;
}

/// Acoperă datele în lista de aplicații deschise, când blocarea e pornită.
class _PrivacyCover extends StatelessWidget {
  const _PrivacyCover();

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: AppColors.background,
    child: const Center(child: AppMark(size: 92)),
  );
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
    return switch (user.role) {
      UserRole.doctor => const DoctorShell(),
      UserRole.pendingDoctor => const DoctorVerificationScreen(),
      UserRole.patient => onboardingDone ? const PatientShell() : const OnboardingScreen(),
    };
  }
}

/// Fila aleasă în aplicația pacientului (Rezumat, Istoric, Explorează). Se poate schimba de oriunde.
class PatientTab extends Notifier<int> {
  @override
  int build() {
    ref.watch(authProvider.select((user) => user?.id)); // Alt cont începe de la Rezumat.
    return Tabs.summary;
  }

  void go(int tab) => state = tab;
}

final patientTabProvider = NotifierProvider<PatientTab, int>(PatientTab.new);

abstract final class Tabs {
  static const summary = 0;
  static const history = 1;
  static const browse = 2;
}

/// Aplicația pacientului: cele 3 file, bara de jos și mesajul de alertă.
class PatientShell extends ConsumerStatefulWidget {
  const PatientShell({super.key});

  @override
  ConsumerState<PatientShell> createState() => _PatientShellState();
}

class _PatientShellState extends ConsumerState<PatientShell> {
  final _visitedTabs = <int>{Tabs.summary};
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
    _lifecycle = AppLifecycleListener(onResume: _onResume);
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

  void _onResume() {
    ref.read(syncProvider.notifier).syncNow();
    ref.read(remindersActionsProvider).refresh();
    unawaited(ref.read(remindersActionsProvider).reschedule());
    // Omul s-a întors în aplicație: poate și mănușa e din nou lângă telefon.
    final glove = ref.read(gloveSourceProvider);
    if (glove.link.issue == GloveIssue.notFound) unawaited(glove.retry());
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
    void summary(SummaryTopic topic) {
      ref.read(summaryTopicProvider.notifier).open(topic);
      ref.read(patientTabProvider.notifier).go(Tabs.summary);
    }

    switch (tap) {
      case DoseTap(action: final a?) when a.isNotEmpty:
        await handleDoseAction(tap, ref.read(medicationRepositoryProvider), ref.read(notificationsProvider));
        ref.read(remindersActionsProvider).refresh();
        if (a == NoteAction.taken) showMessage(tr('Am notat doza.'));
      case DoseTap() || OpenReminders():
        summary(SummaryTopic.doses);
      case TestTap():
        summary(SummaryTopic.overview);
        if (mounted) {
          Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const TestRunnerScreen(tests: TestKind.assessment)));
        }
      case null:
        break;
    }
  }

  void _showAlert(int index) {
    _messengerKey.currentState
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          backgroundColor: AppColors.danger,
          shape: smooth(26),
          width: _snackWidth(),
          duration: const Duration(seconds: 6),
          content: Row(
            children: [
              const Icon(Symbols.warning_rounded, color: AppColors.onDanger),
              const SizedBox(width: 10),
              Expanded(
                child: FitWords.text(
                  tr('{0}: indice {1}', [tr(S.alertTitle), index]),
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: AppColors.onDanger),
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
    final db = ref.read(databaseProvider), sync = ref.read(syncProvider.notifier);
    // Se notează din prima „fără răspuns”: așa rămâne dacă nu atinge nimeni ecranul sau se închide telefonul.
    final saved = db
        .addSafetyEvent(
          SafetyEvent(at: now, outcome: SafetyOutcome.noAnswer),
          simulated: ref.read(settingsProvider).demoMode,
        )
        .then<int?>((id) => id, onError: (_) => null);
    sync.schedule();
    try {
      final outcome = await showSosCheckDialog(
        context,
        contact: ref.read(emergencyContactProvider),
        patientName: ref.read(authProvider)?.name,
      );
      final id = await saved;
      if (id == null || outcome == SafetyOutcome.noAnswer) return;
      await db.answerSafetyEvent(id, outcome);
      if (mounted) sync.schedule();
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
    return _AppShell(
      selected: tab,
      onSelected: (i) {
        // Apăsată încă o dată, fila Rezumat se întoarce la pagina cu toate.
        if (i == tab && i == Tabs.summary) ref.read(summaryTopicProvider.notifier).open(SummaryTopic.overview);
        ref.read(patientTabProvider.notifier).go(i);
      },
      onAssistant: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const AssistantScreen(listen: true))),
      tabs: [
        AppTab(Symbols.back_hand_rounded, tr(S.tabSummary)),
        AppTab(Symbols.bar_chart_rounded, tr(S.tabHistory)),
        AppTab(Symbols.grid_view_rounded, tr(S.tabBrowse)),
      ],
      pages: [
        TickerMode(
          enabled: tab == Tabs.summary,
          child: SummaryScreen(active: tab == Tabs.summary),
        ),
        _visitedTabs.contains(Tabs.history) ? const HistoryScreen() : const SizedBox.shrink(),
        _visitedTabs.contains(Tabs.browse) ? const BrowseScreen() : const SizedBox.shrink(),
      ],
    );
  }
}

/// Cadrul comun: filele stau jos pe telefon și în lateral pe tabletă sau pe telefonul ținut culcat.
class _AppShell extends StatelessWidget {
  const _AppShell({required this.tabs, required this.pages, required this.selected, required this.onSelected, this.onAssistant});

  final List<AppTab> tabs;
  final List<Widget> pages;
  final int selected;
  final ValueChanged<int> onSelected;

  /// Deschide asistentul; numai pacientul îl are.
  final VoidCallback? onAssistant;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final side = AppBreakpoints.hasSideMenu(size), wide = AppBreakpoints.hasWideMenu(size);
    final ltr = Directionality.of(context) == TextDirection.ltr;
    final assistant = onAssistant;
    return Scaffold(
      // Conținutul trece pe sub bara de file, care plutește; paginile lasă jos loc cât ea.
      extendBody: true,
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (side)
            AppSideMenu(
              tabs: tabs,
              selected: selected,
              onSelected: onSelected,
              wide: wide,
              action: assistant == null
                  ? null
                  : AssistantButton(onTap: assistant, shape: wide ? AssistantButtonShape.short : AssistantButtonShape.narrow),
            ),
          Expanded(
            // La rotirea tabletei, paginile rămân aceleași: nu se pierde nici derularea, nici ce era ales.
            key: const ValueKey('pagini'),
            // Context nou: marginea de jos, cât bara de file, vine de la Scaffold.
            child: Builder(
              builder: (context) => MediaQuery.removePadding(
                context: context,
                removeLeft: side && ltr,
                removeRight: side && !ltr,
                // IndexedStack păstrează starea fiecărei file când treci de la una la alta. Fiecare filă primește tot
                // ecranul: altfel prima ar sta la mijloc până se deschide altă filă.
                child: IndexedStack(sizing: StackFit.expand, index: selected, children: pages),
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: side
          ? null
          : AppTabBar(
              selected: selected,
              onSelected: onSelected,
              tabs: tabs,
              action: assistant == null
                  ? null
                  : ({required round}) =>
                        AssistantButton(onTap: assistant, shape: round ? AssistantButtonShape.round : AssistantButtonShape.long),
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
    return _AppShell(
      selected: _tab,
      onSelected: (i) => setState(() => _tab = i),
      tabs: [
        AppTab(Symbols.group_rounded, tr(S.tabPatients)),
        AppTab(Symbols.description_rounded, tr(S.tabReports)),
        AppTab(Symbols.settings_rounded, tr(S.tabSettings)),
      ],
      pages: [
        const PatientsScreen(),
        _visitedTabs.contains(1) ? const ReportsScreen() : const SizedBox.shrink(),
        _visitedTabs.contains(2) ? const DoctorSettingsScreen() : const SizedBox.shrink(),
      ],
    );
  }
}

/// Pe un ecran lat, mesajele stau la mijloc, nu de la o margine la alta.
double? _snackWidth() {
  final context = _messengerKey.currentContext;
  return context != null && MediaQuery.sizeOf(context).width >= AppBreakpoints.compact ? 560 : null;
}

/// Arată mesaje scurte de oriunde din aplicație (ex. „Moment marcat”).
void showMessage(String text, {String? actionLabel, VoidCallback? onAction}) {
  _messengerKey.currentState
    ?..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: FitWords.text(text),
        width: _snackWidth(),
        duration: Duration(seconds: actionLabel == null ? 4 : 5),
        action: actionLabel == null ? null : SnackBarAction(label: actionLabel, onPressed: onAction ?? () {}),
      ),
    );
}
