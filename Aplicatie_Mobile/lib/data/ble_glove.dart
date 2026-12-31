import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;
import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';

import '../core/contract.dart';
import '../core/glove_source.dart';
import '../core/live_packet.dart';

/// Mănușa reală, prin Bluetooth Low Energy.
///
/// Mănușa trimite date numai după ce telefonul e asociat cu ea. La prima legare, telefonul întreabă
/// o singură dată; până la răspuns legătura există, dar nu vin pachete ([GloveIssue.waitingForPairing]).
///
/// Un pachet are 14 octeți, deci încape în MTU-ul minim garantat de standard (20 de octeți utili).
/// De aceea nu se negociază alt MTU și nu există un pas care să poată eșua pe telefoane vechi.
class BleGlove extends GloveSource {
  BleGlove(this._ble, {Random? random}) : _random = random ?? Random();

  final FlutterReactiveBle _ble;
  final Random _random;

  static final _service = Uuid.parse(GloveContract.serviceUuid);
  static final _live = Uuid.parse(GloveContract.liveUuid);
  static final _control = Uuid.parse(GloveContract.controlUuid);

  /// Pauzele dintre încercări cresc, apoi încercările se opresc: după circa două minute ecranul spune
  /// că mănușa nu e găsită, în loc să arate la nesfârșit „Se conectează…”.
  static const retryDelays = [
    Duration(seconds: 1),
    Duration(seconds: 2),
    Duration(seconds: 4),
    Duration(seconds: 8),
    Duration(seconds: 15),
    Duration(seconds: 15),
    Duration(seconds: 15),
  ];
  static final maxAttempts = retryDelays.length + 1;
  static const connectTimeout = Duration(seconds: 10);

  /// Fără niciun pachet atât timp după legare: telefonul probabil așteaptă acordul pentru asociere.
  static const firstPacketWait = Duration(seconds: 4);

  /// Pachetele s-au oprit, dar telefonul crede că legătura există: se reia de la zero.
  static const silenceLimit = Duration(seconds: 8);
  static const _signalEvery = Duration(seconds: 4);
  static const _writeTimeout = Duration(seconds: 6);

  StreamSubscription<ConnectionStateUpdate>? _connectSub;
  StreamSubscription<List<int>>? _liveSub;
  StreamSubscription<BleStatus>? _statusSub;
  Timer? _retryTimer;
  Timer? _silence;
  Timer? _signalTimer;
  Future<void> _writes = Future.value();

  String? _deviceId;
  String? _name;
  bool _wanted = false;
  int _failures = 0;

  /// Legături închise fără niciun pachet, una după alta: semnul unei asocieri refuzate sau pierdute.
  int _silentLinks = 0;
  bool _gotPacket = false;

  @override
  String? get deviceName => _name ?? _deviceId;

  @override
  bool get isSimulated => false;

  @override
  Future<void> connect(String deviceId, {String? name}) async {
    if (deviceId != _deviceId) _name = null;
    _deviceId = deviceId;
    _name = name ?? _name;
    _wanted = true;
    // Bluetooth-ul oprit nu e o încercare eșuată: se așteaptă pornirea lui, apoi se reia singur.
    _statusSub ??= _ble.statusStream.listen(_onStatus, onError: (_) {});
    await retry();
  }

  @override
  Future<void> retry() async {
    if (isDisposed || _deviceId == null) return;
    _wanted = true;
    _failures = 0;
    _silentLinks = 0;
    await _close();
    _open();
  }

  static GloveIssue? issueOf(BleStatus status) => switch (status) {
    BleStatus.poweredOff => GloveIssue.bluetoothOff,
    BleStatus.unauthorized => GloveIssue.noPermission,
    BleStatus.locationServicesDisabled => GloveIssue.locationOff,
    BleStatus.unsupported => GloveIssue.unsupported,
    BleStatus.unknown || BleStatus.ready => null,
  };

  Future<void> _onStatus(BleStatus status) async {
    if (!_wanted || isDisposed) return;
    final issue = issueOf(status);
    if (issue != null) {
      await _close();
      setLink(GloveLink(GloveConnection.disconnected, issue: issue));
    } else if (status == BleStatus.ready && _isRadioIssue(link.issue)) {
      await retry();
    }
  }

  static bool _isRadioIssue(GloveIssue? issue) =>
      issue == GloveIssue.bluetoothOff || issue == GloveIssue.noPermission || issue == GloveIssue.locationOff;

  void _open() {
    if (isDisposed || !_wanted) return;
    _gotPacket = false;
    setLink(GloveLink(GloveConnection.connecting, attempt: _failures + 1));
    _connectSub = _ble
        .connectToDevice(
          id: _deviceId!,
          servicesWithCharacteristicsToDiscover: {
            _service: [_live, _control],
          },
          connectionTimeout: connectTimeout,
        )
        .listen(_onUpdate, onError: (_) => _onLost());
  }

  void _onUpdate(ConnectionStateUpdate update) {
    if (update.deviceId != _deviceId) return;
    switch (update.connectionState) {
      case DeviceConnectionState.connected:
        setLink(const GloveLink(GloveConnection.connected));
        _subscribe();
      case DeviceConnectionState.disconnected:
        _onLost();
      case DeviceConnectionState.connecting:
      case DeviceConnectionState.disconnecting:
        break;
    }
  }

  QualifiedCharacteristic _at(Uuid characteristic) =>
      QualifiedCharacteristic(serviceId: _service, characteristicId: characteristic, deviceId: _deviceId!);

  void _subscribe() {
    _liveSub?.cancel();
    _liveSub = _ble.subscribeToCharacteristic(_at(_live)).listen(_onBytes, onError: (_) => _onLost());
    _silence?.cancel();
    _silence = Timer(firstPacketWait, () {
      if (!_gotPacket) setLink(const GloveLink(GloveConnection.connected, issue: GloveIssue.waitingForPairing));
      // De aici mănușa închide singură legătura dacă telefonul nu acceptă asocierea.
    });
  }

  void _onBytes(List<int> bytes) {
    final LivePacket packet;
    try {
      packet = LivePacket.decode(bytes);
    } on FormatException {
      return; // Un pachet stricat se ignoră; dacă nu mai vin altele bune, legătura se reia.
    }
    if (!_gotPacket) {
      _gotPacket = true;
      _failures = 0;
      _silentLinks = 0;
      setLink(const GloveLink(GloveConnection.connected));
      _readSignal();
      _signalTimer = Timer.periodic(_signalEvery, (_) => _readSignal());
    }
    _silence?.cancel();
    _silence = Timer(silenceLimit, _onLost);
    addPacket(packet);
  }

  Future<void> _readSignal() async {
    try {
      final rssi = await _ble.readRssi(_deviceId!);
      if (_gotPacket && link.connection == GloveConnection.connected) setLink(GloveLink(GloveConnection.connected, signal: rssi));
    } catch (_) {
      // Fără putere de semnal; datele vin oricum.
    }
  }

  Future<void> _onLost() async {
    if (isDisposed || !_wanted) return;
    final wasConnected = link.connection == GloveConnection.connected;
    if (wasConnected && !_gotPacket) _silentLinks++;
    await _close();
    if (isDisposed || !_wanted) return;

    if (_silentLinks >= 2) {
      // Pe Android, lista veche de servicii ținută minte după o actualizare a mănușii arată la fel.
      await _forgetServices();
      _stop(GloveIssue.pairingFailed);
    } else if (_failures >= retryDelays.length) {
      _stop(GloveIssue.notFound);
    } else {
      final wait = retryDelays[_failures++];
      setLink(GloveLink(GloveConnection.connecting, attempt: _failures + 1));
      // Puțină variație, ca două telefoane să nu încerce mereu în același moment.
      _retryTimer = Timer(wait + Duration(milliseconds: _random.nextInt(400)), _open);
    }
  }

  void _stop(GloveIssue issue) {
    _wanted = false;
    setLink(GloveLink(GloveConnection.disconnected, issue: issue));
  }

  Future<void> _forgetServices() async {
    if (defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _ble.clearGattCache(_deviceId!);
    } catch (_) {
      // Nu toate telefoanele permit asta; reconectarea manuală rămâne posibilă.
    }
  }

  Future<void> _close() async {
    _retryTimer?.cancel();
    _silence?.cancel();
    _signalTimer?.cancel();
    final live = _liveSub, connection = _connectSub;
    _liveSub = null;
    _connectSub = null;
    await live?.cancel();
    await connection?.cancel(); // Închide legătura la nivel de Bluetooth.
  }

  @override
  Future<void> disconnect() async {
    _wanted = false;
    await _close();
    setLink(const GloveLink(GloveConnection.disconnected));
  }

  @override
  Future<bool> send(ControlCommand command, [int value = 0]) {
    // Android acceptă o singură operație odată; comenzile se trimit pe rând.
    final result = _writes.then((_) => _write([command.code, value.clamp(0, 255)]));
    _writes = result.then((_) {});
    return result;
  }

  Future<bool> _write(List<int> bytes) async {
    for (var attempt = 0; attempt < 2; attempt++) {
      if (isDisposed || link.connection != GloveConnection.connected) return false;
      try {
        await _ble.writeCharacteristicWithResponse(_at(_control), value: bytes).timeout(_writeTimeout);
        return true;
      } catch (_) {
        // O scriere poate cădea chiar când se schimbă parametrii legăturii: se mai încearcă o dată.
        await Future<void>.delayed(const Duration(milliseconds: 300));
      }
    }
    return false;
  }

  @override
  void dispose() {
    _wanted = false;
    _statusSub?.cancel();
    unawaited(_close());
    super.dispose();
  }
}

/// Un dispozitiv găsit la scanare.
class FoundGlove {
  const FoundGlove({required this.id, required this.name, required this.rssi});
  final String id;
  final String name;
  final int rssi;
}

/// Câte linii de semnal se arată (1–3) pentru o putere în dBm.
int signalBars(int rssi) => rssi > -65 ? 3 : (rssi > -80 ? 2 : 1);

/// Scanarea după mănuși din apropiere.
class GloveScanner {
  GloveScanner(this._ble);

  final FlutterReactiveBle _ble;

  /// Dispozitivele care se anunță cu serviciul mănușii sau cu numele „Manusa…”.
  Stream<FoundGlove> scan() {
    final service = Uuid.parse(GloveContract.serviceUuid);
    return _ble
        .scanForDevices(withServices: const [], scanMode: ScanMode.lowLatency)
        .where((d) => d.serviceUuids.contains(service) || d.name.startsWith(GloveContract.namePrefix))
        .map((d) => FoundGlove(id: d.id, name: d.name.isEmpty ? d.id : d.name, rssi: d.rssi));
  }

  Stream<BleStatus> get status => _ble.statusStream;
}
