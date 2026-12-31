import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../core/contract.dart';
import '../core/glove_source.dart';
import '../core/live_packet.dart';

/// Mănușa legată prin USB la calculator. Numai pentru dezvoltare: apare doar în versiunile de depanare,
/// pe Android (vezi `DataSource.visible`). Pacienții folosesc Bluetooth.
///
/// Puntea `tools/usb_bridge.py` citește portul serial și ascultă pe calculator la 127.0.0.1:8765, iar
/// `adb reverse` duce portul pe telefon sau pe emulator. Nimic nu trece prin rețea.
///
/// Protocol (text, câte o linie): mănușa → aplicație `P <28 cifre hex>` = pachetul Live;
/// aplicație → mănușă `C <cod> <valoare>`.
class UsbGlove extends GloveSource {
  UsbGlove({this.port = 8765});

  final int port;

  static const _retryDelay = Duration(seconds: 2);

  Socket? _socket;
  StreamSubscription<String>? _lines;
  Timer? _retry;
  bool _wanted = false;

  @override
  String? get deviceName => 'USB';

  @override
  bool get isSimulated => false;

  @override
  Future<void> connect(String deviceId, {String? name}) => retry();

  @override
  Future<void> retry() async {
    _wanted = true;
    await _open();
  }

  Future<void> _open() async {
    if (isDisposed || !_wanted) return;
    _retry?.cancel();
    setLink(const GloveLink(GloveConnection.connecting));
    try {
      final socket = await Socket.connect(InternetAddress.loopbackIPv4, port, timeout: const Duration(seconds: 3));
      if (isDisposed || !_wanted) {
        socket.destroy();
        return;
      }
      _socket = socket;
      setLink(const GloveLink(GloveConnection.connected));
      _lines = utf8.decoder
          .bind(socket)
          .transform(const LineSplitter())
          .listen(_onLine, onDone: _onClosed, onError: (_) => _onClosed(), cancelOnError: true);
    } on Object {
      _scheduleRetry();
    }
  }

  void _onLine(String line) {
    if (!line.startsWith('P ')) return;
    final hex = line.substring(2).trim();
    if (hex.length != GloveContract.livePacketLength * 2) return;
    try {
      addPacket(LivePacket.decode([for (var i = 0; i < hex.length; i += 2) int.parse(hex.substring(i, i + 2), radix: 16)]));
    } on FormatException {
      // Un pachet stricat se ignoră; ecranul arată „Fără date” dacă nu mai vin pachete bune.
    }
  }

  void _onClosed() {
    _socket?.destroy();
    _socket = null;
    _scheduleRetry();
  }

  /// Puntea poate fi repornită oricând; dezvoltatorul nu trebuie să atingă telefonul.
  void _scheduleRetry() {
    if (isDisposed || !_wanted) return;
    setLink(const GloveLink(GloveConnection.connecting));
    _retry?.cancel();
    _retry = Timer(_retryDelay, _open);
  }

  @override
  Future<void> disconnect() async {
    _wanted = false;
    _retry?.cancel();
    await _lines?.cancel();
    _socket?.destroy();
    _socket = null;
    setLink(const GloveLink(GloveConnection.disconnected));
  }

  @override
  Future<bool> send(ControlCommand command, [int value = 0]) async {
    final socket = _socket;
    if (socket == null) return false;
    try {
      socket.write('C ${command.code} ${value.clamp(0, 255)}\n');
      await socket.flush();
      return true;
    } catch (_) {
      return false; // Legătura a căzut între timp; se redeschide singură.
    }
  }

  @override
  void dispose() {
    _wanted = false;
    _retry?.cancel();
    _lines?.cancel();
    _socket?.destroy();
    super.dispose();
  }
}
