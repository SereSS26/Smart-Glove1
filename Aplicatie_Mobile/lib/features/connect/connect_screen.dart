import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_reactive_ble/flutter_reactive_ble.dart' show BleStatus;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../l10n/messages.dart';
import '../../core/fit_words.dart';
import '../../core/glove_source.dart';
import '../../core/strings.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/ble_glove.dart';
import '../../data/settings_store.dart';
import '../../services/phone_settings.dart';
import '../../state/providers.dart';
import '../../ui/ui.dart';
import '../calibrate/calibrate_screen.dart';
import 'source_picker.dart';

/// Legarea mănușii: starea de acum, ce e de făcut dacă nu merge și pașii pentru prima legare.
/// [onContinue] e folosit la prima pornire, ca să treacă la calibrare.
class ConnectScreen extends ConsumerStatefulWidget {
  const ConnectScreen({super.key, this.onContinue});

  final VoidCallback? onContinue;

  @override
  ConsumerState<ConnectScreen> createState() => _ConnectScreenState();
}

class _ConnectScreenState extends ConsumerState<ConnectScreen> {
  static const _scanTime = Duration(seconds: 15);

  final _found = <String, FoundGlove>{};
  StreamSubscription<FoundGlove>? _scan;
  StreamSubscription<BleStatus>? _statusSub;
  AppLifecycleListener? _lifecycle;
  Timer? _scanTimer;

  Access? _access;
  bool _needsLocation = false;
  BleStatus _status = BleStatus.unknown;
  bool _scanning = false;

  /// Omul a cerut căutarea: pornește imediat ce Bluetooth-ul e gata.
  bool _wantScan = false;
  bool _searched = false;

  PhoneSettings get _phone => ref.read(phoneSettingsProvider);
  bool get _isBle => ref.read(settingsProvider).source == DataSource.ble;

  @override
  void initState() {
    super.initState();
    // La întoarcerea din setările telefonului, permisiunea se verifică din nou fără altă întrebare.
    _lifecycle = AppLifecycleListener(onResume: _checkAccess);
    _checkAccess();
  }

  @override
  void dispose() {
    _lifecycle?.dispose();
    _scanTimer?.cancel();
    _scan?.cancel();
    _statusSub?.cancel();
    super.dispose();
  }

  Future<void> _checkAccess() async {
    if (!_isBle) return;
    final access = await _phone.bluetoothAccess();
    final needsLocation = await _phone.bluetoothNeedsLocation;
    if (!mounted) return;
    setState(() {
      _access = access;
      _needsLocation = needsLocation;
    });
    // Înainte de prima legare nu se cere nimic până când omul nu apasă „Caută mănușa”.
    if (access == Access.granted && (_wantScan || ref.read(settingsProvider).lastDeviceId != null)) _watchStatus();
  }

  Future<void> _search() async {
    setState(() => _wantScan = true);
    if (_access != Access.granted) {
      final access = await _phone.bluetoothAccess(ask: true);
      if (!mounted) return;
      setState(() => _access = access);
      if (access != Access.granted) return;
    }
    _watchStatus();
    if (_status == BleStatus.ready) _startScan();
  }

  void _watchStatus() {
    _statusSub ??= ref.read(scannerProvider).status.listen((status) {
      if (!mounted) return;
      setState(() => _status = status);
      if (status == BleStatus.ready) {
        if (_wantScan && !_scanning) _startScan();
      } else {
        _stopScan();
      }
    }, onError: (_) {});
  }

  void _startScan() {
    _wantScan = false;
    _stopScan();
    setState(() {
      _found.clear();
      _scanning = true;
      _searched = true;
    });
    _scan = ref.read(scannerProvider).scan().listen((g) {
      if (mounted) setState(() => _found[g.id] = g);
    }, onError: (_) => _stopScan());
    // Căutarea consumă baterie, deci se oprește singură.
    _scanTimer = Timer(_scanTime, _stopScan);
  }

  void _stopScan() {
    _scanTimer?.cancel();
    _scan?.cancel();
    _scan = null;
    if (mounted && _scanning) setState(() => _scanning = false);
  }

  Future<void> _connect(FoundGlove g) async {
    _stopScan();
    setState(() {
      _searched = false;
      _found.clear();
    });
    ref.read(settingsProvider.notifier).update((s) => s.copyWith(lastDeviceId: g.id, lastDeviceName: g.name));
    await ref.read(gloveSourceProvider).connect(g.id, name: g.name);
  }

  void _onSourceChanged(DataSource source) {
    _stopScan();
    if (source == DataSource.ble) _checkAccess();
  }

  /// Problema de rezolvat înainte de orice legare, dacă există una.
  GloveIssue? _phoneIssue(GloveLink link) {
    if (_access == Access.denied && (_wantScan || link.issue == GloveIssue.noPermission)) return GloveIssue.noPermission;
    if (_access == Access.blocked) return GloveIssue.noPermission;
    return _statusSub == null ? null : BleGlove.issueOf(_status);
  }

  _Status _bleStatus(GloveLink link, {required bool receiving, required String? lastName}) {
    final glove = ref.read(gloveSourceProvider);
    final issue = _phoneIssue(link) ?? link.issue;
    final retry = lastName == null ? _Action(tr('Caută mănușa'), _search) : _Action(tr('Încearcă din nou'), glove.retry);
    return switch (issue) {
      GloveIssue.noPermission => _Status(
        icon: Symbols.bluetooth_disabled_rounded,
        tone: _Tone.problem,
        title: tr('Aplicația are nevoie de Bluetooth'),
        body: [
          if (_needsLocation)
            tr(
              'Pe această versiune de Android, căutarea prin Bluetooth cere permisiunea de localizare. Aplicația nu citește și nu salvează locația ta.',
            )
          else
            tr('Fără această permisiune nu poate găsi mănușa.'),
          if (_access == Access.blocked) tr('Ai refuzat permisiunea, deci telefonul nu mai întreabă. O poți da din setările aplicației.'),
        ].join(' '),
        action: _access == Access.denied ? _Action(tr('Permite accesul'), _search) : _Action(tr('Deschide setările'), _phone.openApp),
      ),
      GloveIssue.bluetoothOff => _Status(
        icon: Symbols.bluetooth_disabled_rounded,
        tone: _Tone.problem,
        title: tr('Bluetooth-ul telefonului e oprit'),
        body: tr('Pornește-l din setările telefonului. După aceea, aplicația se leagă singură de mănușă.'),
        action: _phone.canOpenBluetooth ? _Action(tr('Deschide setările'), _phone.openBluetooth) : null,
      ),
      GloveIssue.locationOff => _Status(
        icon: Symbols.location_off_rounded,
        tone: _Tone.problem,
        title: tr('Localizarea telefonului e oprită'),
        body: tr(
          'Pe această versiune de Android, telefonul caută dispozitive Bluetooth doar cu localizarea pornită. Aplicația nu citește locația ta.',
        ),
        action: _Action(tr('Deschide setările'), _phone.openLocation),
      ),
      GloveIssue.unsupported => _Status(
        icon: Symbols.bluetooth_disabled_rounded,
        tone: _Tone.problem,
        title: tr('Telefonul nu are Bluetooth Low Energy'),
        body: tr('Poți folosi aplicația cu date simulate: alege „Demo” mai jos.'),
      ),
      GloveIssue.waitingForPairing => _Status(
        icon: Symbols.phonelink_ring_rounded,
        tone: _Tone.waiting,
        title: tr('Acceptă asocierea pe telefon'),
        body: tr(
          'Telefonul întreabă o singură dată dacă se asociază cu mănușa. Dacă nu apare nicio întrebare, oprește mănușa, pornește-o din nou și apasă „Încearcă din nou”.',
        ),
        action: retry,
      ),
      GloveIssue.pairingFailed => _Status(
        icon: Symbols.link_off_rounded,
        tone: _Tone.problem,
        title: tr('Asocierea nu a reușit'),
        body: tr(
          '1. În setările Bluetooth ale telefonului, alege mănușa și apasă „Uită dispozitivul”.\n2. Oprește mănușa și pornește-o din nou.\n3. Revino aici și apasă „Încearcă din nou”.',
        ),
        action: retry,
        second: _phone.canOpenBluetooth ? _Action(tr('Deschide setările Bluetooth'), _phone.openBluetooth) : null,
      ),
      GloveIssue.notFound => _Status(
        icon: Symbols.bluetooth_searching_rounded,
        tone: _Tone.problem,
        title: tr('Mănușa nu răspunde'),
        body: tr('Verifică dacă e pornită, la cel mult 2 metri de telefon și dacă nu e legată de alt telefon.'),
        action: lastName == null ? retry : _Action(tr('Reconectează {0}', [lastName]), glove.retry),
      ),
      null => switch (link.connection) {
        GloveConnection.connected when receiving => _Status(
          icon: Symbols.check_circle_rounded,
          tone: _Tone.good,
          title: tr('Mănușa e conectată'),
          name: lastName,
          signal: link.signal,
        ),
        GloveConnection.connected => _Status(
          icon: Symbols.sync_rounded,
          tone: _Tone.waiting,
          title: tr('Aproape gata'),
          body: tr('Aștept primele date de la mănușă.'),
          name: lastName,
          busy: true,
        ),
        GloveConnection.connecting => _Status(
          icon: Symbols.sync_rounded,
          tone: _Tone.waiting,
          title: tr(S.gloveConnecting),
          body: link.attempt == null || link.attempt == 1
              ? tr(S.keepClose)
              : '${tr('Încercarea {0} din {1}.', [link.attempt, BleGlove.maxAttempts])} ${tr(S.keepClose)}',
          name: lastName,
          busy: true,
        ),
        GloveConnection.disconnected when _scanning => _Status(
          icon: Symbols.bluetooth_searching_rounded,
          tone: _Tone.neutral,
          title: tr('Caut mănușa…'),
          body: tr('Alege-o mai jos când apare. Ține-o aproape de telefon.'),
          busy: true,
        ),
        GloveConnection.disconnected => _Status(
          icon: Symbols.back_hand_rounded,
          tone: _Tone.neutral,
          title: lastName == null ? tr('Nicio mănușă legată încă') : tr('Mănușa nu e conectată'),
          body: lastName == null ? tr('Prima legare durează cam un minut. Pașii sunt mai jos.') : null,
          action: lastName == null ? retry : _Action(tr('Reconectează {0}', [lastName]), glove.retry),
        ),
      },
    };
  }

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    final settings = ref.watch(settingsProvider);
    final glove = ref.watch(gloveSourceProvider);
    final link = ref.watch(gloveLinkProvider).value ?? glove.link;
    final (receiving, calibrated) = ref.watch(
      liveProvider.select((live) => (!live.stale, (live.packet?.flexCalibrated ?? false) && (live.packet?.gyroCalibrated ?? false))),
    );
    final ble = settings.source == DataSource.ble;
    final connected = link.connection == GloveConnection.connected && receiving;
    final lastName = settings.lastDeviceId == null ? null : (settings.lastDeviceName ?? settings.lastDeviceId);
    final status = ble ? _bleStatus(link, receiving: receiving, lastName: lastName) : _otherStatus(link, glove);
    final canSearch = ble && _phoneIssue(link) == null && !(status.action?.onPressed == _search);

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(AppSizes.pagePadding, 16, AppSizes.pagePadding, 20),
              children: [
                BackHeader(title: tr(S.connectTitle)),
                const SizedBox(height: 16),
                _StatusCard(
                  status: status,
                  footer: [
                    if (connected && !glove.isSimulated) _Calibration(done: calibrated, inOnboarding: widget.onContinue != null),
                    if (connected && ble)
                      TextButton(
                        onPressed: glove.disconnect,
                        style: TextButton.styleFrom(minimumSize: const Size.fromHeight(AppSizes.touchTarget)),
                        child: Text(tr('Deconectează mănușa')),
                      ),
                  ],
                ),
                if (widget.onContinue != null) ...[
                  const SizedBox(height: 16),
                  GradientButton(
                    label: tr(S.continueLabel),
                    icon: Symbols.arrow_forward_rounded,
                    onPressed: connected ? widget.onContinue : null,
                  ),
                ],
                if (ble) ...[
                  if (_found.isNotEmpty || (_searched && !_scanning)) ...[
                    const SizedBox(height: 22),
                    _Results(gloves: _found.values.toList(), scanning: _scanning, onConnect: _connect),
                  ],
                  if (canSearch && !_scanning) ...[
                    const SizedBox(height: 14),
                    OutlineBigButton(
                      icon: Symbols.bluetooth_searching_rounded,
                      title: _searched ? tr(S.searchAgain) : tr('Caută altă mănușă'),
                      centered: true,
                      onPressed: _search,
                    ),
                  ],
                  if (!connected) ...[const SizedBox(height: 22), const _PairingGuide()],
                ],
                if (settings.source == DataSource.usb && !connected) ...[const SizedBox(height: 16), const _UsbHelp()],
                const SizedBox(height: 22),
                AppCard(child: SourcePicker(onChanged: _onSourceChanged)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  _Status _otherStatus(GloveLink link, GloveSource glove) {
    final connected = link.connection == GloveConnection.connected;
    return _Status(
      icon: connected ? Symbols.check_circle_rounded : Symbols.sync_rounded,
      tone: connected ? _Tone.good : _Tone.waiting,
      title: glove.deviceName ?? '',
      body: connected
          ? (glove.isSimulated ? tr('Date simulate: poți încerca toată aplicația fără mănușă.') : tr(S.usbConnected))
          : (glove.isSimulated ? tr(S.gloveConnecting) : tr(S.usbWaiting)),
      busy: !connected,
    );
  }
}

enum _Tone { good, waiting, problem, neutral }

class _Action {
  const _Action(this.label, this.onPressed);
  final String label;
  final VoidCallback onPressed;
}

class _Status {
  const _Status({
    required this.icon,
    required this.tone,
    required this.title,
    this.body,
    this.name,
    this.signal,
    this.busy = false,
    this.action,
    this.second,
  });

  final IconData icon;
  final _Tone tone;
  final String title;
  final String? body;
  final String? name;
  final int? signal;
  final bool busy;
  final _Action? action;
  final _Action? second;
}

/// Cardul de sus: ce se întâmplă acum cu mănușa și, dacă e cazul, butonul care rezolvă problema.
class _StatusCard extends StatelessWidget {
  const _StatusCard({required this.status, required this.footer});

  final _Status status;
  final List<Widget> footer;

  @override
  Widget build(BuildContext context) {
    final (fg, bg) = switch (status.tone) {
      _Tone.good => (AppColors.okFg, AppColors.okBg),
      _Tone.waiting => (AppColors.warningFg, AppColors.warningBg),
      _Tone.problem => (AppColors.badFg, AppColors.badBg),
      _Tone.neutral => (AppColors.accentDark, AppColors.accentSoft),
    };
    final action = status.action, second = status.second;
    return AppCard(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            liveRegion: true,
            container: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      width: 56,
                      height: 56,
                      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(18)),
                      child: status.busy
                          ? Padding(
                              padding: const EdgeInsets.all(15),
                              child: CircularProgressIndicator(strokeWidth: 3.2, color: fg),
                            )
                          : Icon(status.icon, color: fg, size: 32, fill: status.tone == _Tone.good ? 1 : 0),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          FitWords.text(status.title, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, height: 1.2)),
                          if (status.name case final name?) ...[
                            const SizedBox(height: 2),
                            FitWords.text(name, style: TextStyle(fontSize: 17, color: AppColors.textMuted)),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
                if (status.signal case final signal?) ...[const SizedBox(height: 14), _Signal(rssi: signal)],
                if (status.body case final body?) ...[
                  const SizedBox(height: 14),
                  FitWords.text(body, style: const TextStyle(fontSize: 18, height: 1.4)),
                ],
              ],
            ),
          ),
          if (action != null) ...[const SizedBox(height: 16), GradientButton(label: action.label, onPressed: action.onPressed)],
          if (second != null) ...[
            const SizedBox(height: 10),
            OutlineBigButton(icon: Symbols.settings_rounded, title: second.label, centered: true, onPressed: second.onPressed),
          ],
          for (final item in footer) ...[const SizedBox(height: 10), item],
        ],
      ),
    );
  }
}

/// Puterea semnalului: liniuțe și cuvinte.
class _Signal extends StatelessWidget {
  const _Signal({required this.rssi});

  final int rssi;

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    final bars = signalBars(rssi);
    return MergeSemantics(
      child: Row(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var i = 1; i <= 3; i++)
                Container(
                  width: 8,
                  height: 8.0 + i * 6,
                  margin: const EdgeInsetsDirectional.only(end: 4),
                  decoration: BoxDecoration(color: i <= bars ? AppColors.accent : AppColors.track, borderRadius: BorderRadius.circular(2)),
                ),
            ],
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(switch (bars) {
              3 => tr('Semnal bun'),
              2 => tr('Semnal mediu'),
              _ => tr('Semnal slab: apropie telefonul de mănușă'),
            }, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }
}

/// Confirmă calibrarea sau trimite la ea. La prima pornire urmează oricum, deci se arată doar dacă e făcută.
class _Calibration extends StatelessWidget {
  const _Calibration({required this.done, required this.inOnboarding});

  final bool done;
  final bool inOnboarding;

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    if (done) {
      return Row(
        children: [
          Icon(Symbols.check_circle_rounded, fill: 1, size: 24, color: AppColors.okFg),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              tr('Calibrată: senzorii sunt pregătiți.'),
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: AppColors.okFg),
            ),
          ),
        ],
      );
    }
    if (inOnboarding) return const SizedBox.shrink();
    return GradientButton(
      label: tr(S.calibrateNow),
      icon: Symbols.back_hand_rounded,
      onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const CalibrateScreen())),
    );
  }
}

class _Results extends StatelessWidget {
  const _Results({required this.gloves, required this.scanning, required this.onConnect});

  final List<FoundGlove> gloves;
  final bool scanning;
  final ValueChanged<FoundGlove> onConnect;

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionLabel(tr(S.foundGloves)),
        const SizedBox(height: 10),
        if (gloves.isEmpty && !scanning)
          Text(
            tr('Nu am găsit nicio mănușă. Verifică dacă e pornită și aproape de telefon, apoi caută din nou.'),
            style: const TextStyle(fontSize: 18, height: 1.4),
          ),
        for (final g in gloves) ...[
          // Merge apăsat oriunde pe cartonaș, nu doar pe buton.
          GestureDetector(
            excludeFromSemantics: true,
            onTap: () => onConnect(g),
            child: AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  FitWords.text(g.name, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 8),
                  _Signal(rssi: g.rssi),
                  const SizedBox(height: 14),
                  GradientButton(label: tr(S.connect), onPressed: () => onConnect(g)),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
        ],
      ],
    );
  }
}

/// Prima legare, pas cu pas, cu text mare.
class _PairingGuide extends StatelessWidget {
  const _PairingGuide();

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    final steps = [
      (
        Symbols.power_settings_new_rounded,
        tr('Pornește mănușa'),
        tr('Ține-o lângă telefon. Un telefon nou se poate lega doar în primele 3 minute după pornire.'),
      ),
      (Symbols.bluetooth_searching_rounded, tr('Caută mănușa'), tr('Alege din listă numele care începe cu „Manusa”.')),
      (Symbols.handshake_rounded, tr('Acceptă asocierea'), tr('Telefonul întreabă o singură dată. De data viitoare se leagă singur.')),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionLabel(tr('Prima legare, în 3 pași')),
        const SizedBox(height: 10),
        AppCard(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
          child: Column(
            children: [
              for (final (i, (icon, title, body)) in steps.indexed) ...[
                if (i > 0) Divider(height: 1, thickness: 1, color: AppColors.divider),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(color: AppColors.accentSoft, borderRadius: BorderRadius.circular(15)),
                        child: Icon(icon, color: AppColors.accentDark, size: 27),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            FitWords.text('${i + 1}. $title', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                            const SizedBox(height: 4),
                            FitWords.text(body, style: const TextStyle(fontSize: 18, height: 1.35)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// Numai pentru dezvoltare: pașii pentru mănușa legată prin USB la calculator.
class _UsbHelp extends StatelessWidget {
  const _UsbHelp();

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < S.usbSteps.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text('${i + 1}. ${tr(S.usbSteps[i])}', style: const TextStyle(fontSize: 17)),
            ),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.surfaceRaised,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.border),
            ),
            child: SelectableText(S.usbCommand, style: const TextStyle(fontFamily: 'monospace', fontSize: 14)),
          ),
        ],
      ),
    );
  }
}
