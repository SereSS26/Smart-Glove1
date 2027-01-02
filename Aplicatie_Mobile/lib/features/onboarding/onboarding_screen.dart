import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../app.dart' show showMessage;
import '../../core/strings.dart';
import '../../core/fit_words.dart';
import '../../core/tap_pause.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/emergency_contact.dart';
import '../../data/medications.dart';
import '../../data/settings_store.dart';
import '../../l10n/messages.dart';
import '../../state/providers.dart';
import '../../state/reminder_providers.dart';
import '../../state/sync_providers.dart';
import '../../ui/ui.dart';
import '../calibrate/calibrate_screen.dart';
import '../connect/connect_screen.dart';
import '../medications/scan_screen.dart';
import '../reminders/medication_form.dart';
import '../reminders/reminder_edit_screen.dart';
import '../settings/account_widgets.dart';
import '../settings/care_code_screen.dart';
import '../settings/emergency_contact_screen.dart';
import '../tests/test_widgets.dart';

/// Prima pornire a pacientului: ce face aplicația, mănușa, medicamentele, contactul de urgență și codul
/// pentru medic. După primul pas, orice se poate lăsa pe mai târziu; toate se găsesc și în aplicație.
class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  static const _steps = 5;
  int _step = 0;

  @override
  void initState() {
    super.initState();
    // Cine intră pe un telefon nou își găsește medicamentele din cont la pasul 3 și nu le mai adaugă o dată.
    ref.read(syncProvider);
  }

  void _next() => _step < _steps - 1 ? setState(() => _step++) : _finish();
  void _back() => setState(() => _step--);

  void _finish() => ref.read(settingsProvider.notifier).update((s) => s.copyWith(onboardingDone: true));

  Future<T?> _open<T>(Widget screen) => Navigator.of(context).push(MaterialPageRoute<T>(builder: (_) => screen));

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    final (title, content) = switch (_step) {
      0 => (null, _welcome()),
      1 => (tr('Mănușa ta'), _glove()),
      2 => (tr('Medicamente și remindere'), _reminders()),
      3 => (tr('Contact de urgență'), _emergencyContact()),
      _ => (tr('Codul pentru medic'), _careCode()),
    };
    return PopScope<Object?>(
      canPop: _step == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Scaffold(
        body: SafeArea(
          bottom: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: AnimatedSwitcher(
                duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 220),
                child: ListView(
                  key: ValueKey(_step),
                  keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: EdgeInsets.fromLTRB(AppSizes.pagePadding, 16, AppSizes.pagePadding, 24 + MediaQuery.paddingOf(context).bottom),
                  children: [
                    if (title != null) ...[
                      BackHeader(title: title, subtitle: tr('Pasul {0} din {1}', [_step + 1, _steps]), onBack: _back),
                      const SizedBox(height: 14),
                    ],
                    StepBar(count: _steps, current: _step, progress: 1),
                    const SizedBox(height: 20),
                    ...content,
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _later() => TextButton(
    style: TextButton.styleFrom(minimumSize: const Size.fromHeight(AppSizes.touchTarget)),
    onPressed: steady(context, _next),
    child: Text(tr('Mai târziu'), style: const TextStyle(fontSize: 18)),
  );

  Widget _text(String text) => Text(text, style: TextStyle(fontSize: 18, height: 1.4, color: AppColors.textMuted));

  List<Widget> _welcome() => [
    const Center(child: AppMark(size: 92)),
    const SizedBox(height: 18),
    FitWords.text(tr(S.welcomeTitle), textAlign: TextAlign.center, style: Theme.of(context).textTheme.headlineMedium),
    const SizedBox(height: 10),
    Text(tr(S.welcomeBody), textAlign: TextAlign.center, style: const TextStyle(fontSize: 19, height: 1.4)),
    const SizedBox(height: 20),
    Container(
      padding: const EdgeInsets.all(20),
      decoration: ShapeDecoration(color: AppColors.warningBg, shape: smooth(AppSizes.radius)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Symbols.info_rounded, color: AppColors.warningFg),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  tr(S.disclaimerTitle),
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: AppColors.warningFg),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          FitWords.text(tr(S.disclaimerBody), style: TextStyle(fontSize: 18, height: 1.4, color: AppColors.warningFg)),
        ],
      ),
    ),
    const SizedBox(height: 12),
    Text(tr(S.dataPolicy), style: TextStyle(fontSize: 17, height: 1.4, color: AppColors.textMuted)),
    const SizedBox(height: 24),
    GradientButton(label: tr('Începem'), icon: Symbols.arrow_forward_rounded, onPressed: _next),
    const SizedBox(height: 6),
    TextButton(
      style: TextButton.styleFrom(minimumSize: const Size.fromHeight(AppSizes.touchTarget)),
      onPressed: () => confirmLogout(context, ref),
      child: Text(tr(S.logout), style: const TextStyle(fontSize: 18)),
    ),
  ];

  void _use(DataSource source) => ref.read(settingsProvider.notifier).update((s) => s.copyWith(source: source));

  Future<void> _connect() async {
    _use(DataSource.realGlove);
    final ready = await _open<bool>(
      Builder(
        builder: (c) => ConnectScreen(
          onContinue: () =>
              Navigator.of(c)
                  .pushReplacement<bool, bool>(MaterialPageRoute(builder: (c) => CalibrateScreen(onDone: () => Navigator.of(c).pop(true)))),
        ),
      ),
    );
    if (ready == true && mounted) _next();
  }

  List<Widget> _glove() {
    final real = DataSource.isRealGloveAvailable;
    final connected = ref.watch(liveProvider.select((live) => !live.stale)) && !ref.watch(gloveSourceProvider).isSimulated;
    return [
      _text(
        real
            ? tr('Pune mănușa, pornește-o și ține-o aproape de telefon. Se leagă prin Bluetooth, apoi o calibrăm împreună.')
            : tr('În browser aplicația merge cu date simulate. Mănușa se conectează din aplicația instalată pe telefon.'),
      ),
      const SizedBox(height: 22),
      if (connected) ...[
        _Done(tr('Mănușa e conectată.')),
        const SizedBox(height: 14),
        GradientButton(label: tr(S.continueLabel), icon: Symbols.arrow_forward_rounded, onPressed: _next),
      ] else if (real) ...[
        GradientButton(label: tr(S.haveGlove), icon: Symbols.bluetooth_rounded, onPressed: _connect),
        const SizedBox(height: 10),
        OutlineBigButton(
          icon: Symbols.auto_awesome_rounded,
          title: tr(S.tryDemo),
          subtitle: tr('Treci la mănușă oricând, din Setări.'),
          onPressed: () {
            _use(DataSource.demo);
            _next();
          },
        ),
        const SizedBox(height: 6),
        TextButton(
          style: TextButton.styleFrom(minimumSize: const Size.fromHeight(AppSizes.touchTarget)),
          onPressed: steady(context, () {
            _use(DataSource.realGlove);
            _next();
          }),
          child: Text(tr('Mai târziu'), style: const TextStyle(fontSize: 18)),
        ),
      ] else
        GradientButton(label: tr(S.continueLabel), icon: Symbols.arrow_forward_rounded, onPressed: _next),
    ];
  }

  List<Widget> _reminders() {
    final data = ref.watch(remindersDataProvider).value;
    final added = [
      for (final m in data?.meds ?? const <Medication>[]) '${m.title} · ${m.times.join(', ')}',
      for (final r in data?.reminders ?? const <ReminderItem>[]) '${r.title} · ${r.time}',
    ];
    return [
      _text(tr('Te anunțăm la ora fiecărei doze și când e timpul pentru testul zilnic. Orele le alegi tu, după rețetă.')),
      const SizedBox(height: 18),
      SettingsGroup(
        children: [
          NavRow(
            icon: Symbols.medication_rounded,
            title: tr('Adaugă un medicament'),
            onTap: () => _open<void>(const MedicationEditScreen()),
          ),
          NavRow(
            icon: Symbols.document_scanner_rounded,
            title: tr('Scanează rețeta'),
            subtitle: tr('cu camera sau o fotografie'),
            onTap: () => _open<void>(const ScanScreen()),
          ),
          NavRow(
            icon: Symbols.monitor_heart_rounded,
            title: tr('Reminder pentru testul zilnic'),
            subtitle: tr('cam 3 minute'),
            onTap: () => _open<void>(const ReminderEditScreen(kind: ReminderKind.test)),
          ),
        ],
      ),
      const SizedBox(height: 18),
      for (final line in added) ...[_Done(line), const SizedBox(height: 10)],
      if (added.isEmpty) _later() else GradientButton(label: tr(S.continueLabel), icon: Symbols.arrow_forward_rounded, onPressed: _next),
    ];
  }

  List<Widget> _emergencyContact() => [
    const EmergencyContactHint(),
    EmergencyContactForm(
      initial: ref.watch(emergencyContactProvider),
      saveLabel: tr('Salvează și continuă'),
      onSave: (contact) async {
        await ref.read(emergencyContactProvider.notifier).set(contact);
        if (mounted) _next();
      },
    ),
    const SizedBox(height: 6),
    _later(),
  ];

  List<Widget> _careCode() {
    final code = ref.watch(authProvider.select((user) => user?.code));
    return [
      _text(
        tr(
          'Dă acest cod medicului tău și îți va vedea evoluția: tremorul, testele și dozele. Fără cod nu vede nimeni nimic, iar accesul îl oprești oricând din Setări.',
        ),
      ),
      const SizedBox(height: 18),
      if (code == null)
        AppCard(child: Text(tr('Codul apare în Setări când telefonul are internet.'), style: const TextStyle(fontSize: 18, height: 1.4)))
      else ...[
        CareCodeCard(code: code),
        const SizedBox(height: 10),
        OutlineBigButton(
          icon: Symbols.content_copy_rounded,
          title: tr('Copiază codul'),
          centered: true,
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: code));
            showMessage(tr('Cod copiat: {0}', [code]));
          },
        ),
      ],
      const SizedBox(height: 18),
      GradientButton(label: tr('Gata, deschide aplicația'), icon: Symbols.check_rounded, onPressed: _finish),
    ];
  }
}

/// Un lucru deja pus la punct.
class _Done extends StatelessWidget {
  const _Done(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: ShapeDecoration(color: AppColors.okBg, shape: smooth(16)),
    child: Row(
      children: [
        Icon(Symbols.check_circle_rounded, color: AppColors.okFg, fill: 1),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            text,
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: AppColors.okFg),
          ),
        ),
      ],
    ),
  );
}
