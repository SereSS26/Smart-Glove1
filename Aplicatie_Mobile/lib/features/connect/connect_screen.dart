import 'dart:async';
import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../l10n/messages.dart';
import '../../core/glove_source.dart';
import '../../core/strings.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/ble_glove.dart';
import '../../data/settings_store.dart';
import '../../state/providers.dart';
import '../../ui/ui.dart';
import 'source_picker.dart';
import 'wifi_panel.dart';

/// Căutarea și conectarea mănușii; tot aici se pornește modul demonstrativ.
/// [onContinue] e folosit la prima pornire, ca să treacă la calibrare.
class ConnectScreen extends ConsumerStatefulWidget {
  const ConnectScreen({super.key, this.onContinue});

  final VoidCallback? onContinue;

  @override
  ConsumerState<ConnectScreen> createState() => _ConnectScreenState();
}

class _ConnectScreenState extends ConsumerState<ConnectScreen> {
  final _found = <String, FoundGlove>{};
  StreamSubscription<FoundGlove>? _scan;
  StreamSubscription<BleStatus>? _statusSub;
  Timer? _scanTimer;
  BleStatus _status = BleStatus.unknown;
  bool _scanning = false;
  bool _permissionDenied = false;
  bool _asking = false;

  @override
  void initState() {
    super.initState();
    if (ref.read(settingsProvider).source == DataSource.ble) _startBle();
  }

  @override
  void dispose() {
    _scanTimer?.cancel();
    _scan?.cancel();
    _statusSub?.cancel();
    super.dispose();
  }

  Future<bool> _askPermissions() async {
    // Pe iOS, CoreBluetooth (flutter_reactive_ble) cere nativ permisiunea de Bluetooth și
    // raportează BleStatus.unauthorized dacă a fost refuzată (nu depinde de permission_handler sub SPM).
    if (!Platform.isAndroid) return true;
    // Android 12+ (SDK 31) are permisiuni de Bluetooth separate; locația se cere doar pe Android 11 și mai vechi.
    final sdk = (await DeviceInfoPlugin().androidInfo).version.sdkInt;
    final needed = sdk >= 31 ? [Permission.bluetoothScan, Permission.bluetoothConnect] : [Permission.locationWhenInUse];
    final results = await needed.request();
    return needed.every((p) => results[p]?.isGranted ?? false);
  }

  Future<void> _startBle() async {
    // Întâi permisiunile, apoi starea Bluetooth: altfel ecranul ar arăta „fără permisiune”
    // cât timp utilizatorul încă citește cererea.
    setState(() => _asking = true);
    final granted = await _askPermissions();
    if (!mounted) return;
    setState(() {
      _asking = false;
      _permissionDenied = !granted;
    });
    if (!granted) return;
    _statusSub ??= ref.read(scannerProvider).status.listen((s) {
      if (mounted) setState(() => _status = s);
      if (s == BleStatus.ready && !_scanning) _startScan();
    });
    if (_status == BleStatus.ready) _startScan();
  }

  void _startScan() {
    _scanTimer?.cancel();
    _scan?.cancel();
    setState(() {
      _found.clear();
      _scanning = true;
    });
    _scan = ref
        .read(scannerProvider)
        .scan()
        .listen(
          (g) {
            if (mounted) setState(() => _found[g.id] = g);
          },
          onError: (_) {
            if (mounted) setState(() => _scanning = false);
          },
        );
    // Scanarea consumă baterie; se oprește după 15 secunde.
    _scanTimer = Timer(const Duration(seconds: 15), () {
      _scan?.cancel();
      if (mounted) setState(() => _scanning = false);
    });
  }

  Future<void> _connect(FoundGlove g) async {
    _scanTimer?.cancel();
    _scan?.cancel();
    ref.read(settingsProvider.notifier).update((s) => s.copyWith(lastDeviceId: g.id, lastDeviceName: g.name));
    await ref.read(gloveSourceProvider).connect(g.id, name: g.name);
  }

  void _onSourceChanged(DataSource source) {
    if (source == DataSource.ble) {
      _startBle();
    } else {
      _scanTimer?.cancel();
      _scan?.cancel();
      setState(() => _scanning = false);
    }
  }

  String? _problem() {
    if (_asking) return null;
    if (_permissionDenied) return tr(S.bluetoothNoPermission);
    return switch (_status) {
      BleStatus.unsupported => tr(S.bluetoothUnsupported),
      BleStatus.poweredOff => tr(S.bluetoothOff),
      BleStatus.unauthorized => tr(S.bluetoothNoPermission),
      _ => null,
    };
  }

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    final kind = ref.watch(settingsProvider.select((s) => s.source));
    final source = ref.watch(gloveSourceProvider);
    final connection = ref.watch(connectionProvider).value ?? GloveConnection.disconnected;
    final problem = kind == DataSource.ble ? _problem() : null;

    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(AppSizes.pagePadding, 16, AppSizes.pagePadding, 20),
          children: [
            BackHeader(title: tr(S.connectTitle), onBack: widget.onContinue == null ? null : () => Navigator.of(context).maybePop()),
            const SizedBox(height: 14),
            AppCard(child: SourcePicker(onChanged: _onSourceChanged)),
            const SizedBox(height: 14),
            if (connection == GloveConnection.connected || (kind != DataSource.usb && kind != DataSource.wifi)) ...[
              if (connection != GloveConnection.disconnected) ...[
                _CurrentGlove(name: source.deviceName ?? '', connection: connection, simulated: source.isSimulated),
                const SizedBox(height: 14),
              ],
            ],
            if (kind == DataSource.usb) ...[
              _UsbHelp(connected: connection == GloveConnection.connected),
              const SizedBox(height: 14),
              if (connection == GloveConnection.connected) ...[const WifiSetupCard(), const SizedBox(height: 14)],
            ],
            if (kind == DataSource.wifi) ...[const WifiPanel(), const SizedBox(height: 14)],
            if (kind == DataSource.ble) ...[
              _StatusBox(
                ok: problem == null,
                text: problem ?? (_asking ? tr(S.checkingBluetooth) : (_scanning ? tr(S.searching) : tr(S.bluetoothOn))),
              ),
              const SizedBox(height: 14),
              SectionLabel(tr(S.foundGloves)),
              const SizedBox(height: 10),
              if (_found.isEmpty)
                Text(tr(S.noGloves), style: TextStyle(fontSize: 18, color: AppColors.textMuted))
              else
                for (final g in _found.values) ...[_FoundTile(glove: g, onConnect: () => _connect(g)), const SizedBox(height: 10)],
              const SizedBox(height: 4),
              OutlineBigButton(
                icon: Symbols.refresh_rounded,
                title: tr(S.searchAgain),
                centered: true,
                onPressed: problem == null && !_scanning ? _startScan : null,
              ),
              const SizedBox(height: 10),
              Text(tr(S.keepClose), style: TextStyle(fontSize: 17, color: AppColors.textMuted)),
              const SizedBox(height: 18),
            ],
            if (widget.onContinue != null) ...[
              const SizedBox(height: 20),
              GradientButton(label: tr(S.continueLabel), onPressed: connection == GloveConnection.connected ? widget.onContinue : null),
            ],
          ],
        ),
      ),
    );
  }
}

class _CurrentGlove extends StatelessWidget {
  const _CurrentGlove({required this.name, required this.connection, required this.simulated});

  final String name;
  final GloveConnection connection;
  final bool simulated;

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    final connected = connection == GloveConnection.connected;
    return AppCard(
      child: Row(
        children: [
          Icon(
            connected ? Symbols.check_circle_rounded : Symbols.sync_rounded,
            fill: 1,
            color: connected ? AppColors.connected : AppColors.amber,
            size: 30,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                Text(
                  connected ? (simulated ? tr('conectată · date simulate') : tr('conectată')) : tr(S.gloveConnecting),
                  style: TextStyle(fontSize: 16, color: AppColors.textMuted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusBox extends StatelessWidget {
  const _StatusBox({required this.ok, required this.text});

  final bool ok;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minHeight: 64),
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      decoration: BoxDecoration(
        color: ok ? AppColors.accentSoft : AppColors.warningBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: ok ? AppColors.accentSoft : AppColors.warningBorder),
      ),
      child: Row(
        children: [
          Icon(
            ok ? Symbols.bluetooth_rounded : Symbols.bluetooth_disabled_rounded,
            color: ok ? AppColors.accentDark : AppColors.warningFg,
            size: 26,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Text(
              text,
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: ok ? AppColors.accentDark : AppColors.warningFg),
            ),
          ),
        ],
      ),
    );
  }
}

class _FoundTile extends StatelessWidget {
  const _FoundTile({required this.glove, required this.onConnect});

  final FoundGlove glove;
  final VoidCallback onConnect;

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    final bars = glove.rssi > -60 ? 3 : (glove.rssi > -75 ? 2 : 1);
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(glove.name, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800)),
              ),
              Semantics(
                label: tr('Semnal: {0} din 3', [bars]),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    for (var i = 1; i <= 3; i++)
                      Container(
                        width: 8,
                        height: 8.0 + i * 8,
                        margin: const EdgeInsets.only(left: 4),
                        decoration: BoxDecoration(
                          color: i <= bars ? AppColors.accent : AppColors.track,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          GradientButton(label: tr(S.connect), onPressed: onConnect),
        ],
      ),
    );
  }
}

/// Pașii pentru mănușa legată prin USB la calculator, cu starea legăturii.
class _UsbHelp extends StatelessWidget {
  const _UsbHelp({required this.connected});

  final bool connected;

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                connected ? Symbols.usb_rounded : Symbols.sync_rounded,
                color: connected ? AppColors.connected : AppColors.amber,
                size: 28,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  connected ? tr(S.usbConnected) : tr(S.usbWaiting),
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
          if (!connected) ...[
            const SizedBox(height: 12),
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
        ],
      ),
    );
  }
}
