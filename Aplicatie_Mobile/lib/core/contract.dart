import '../l10n/messages.dart';

/// Contractul v1 dintre mănușă și aplicație: Bluetooth LE, iar la dezvoltare și USB.
/// Orice schimbare aici trebuie făcută la fel și în firmware.
abstract final class GloveContract {
  static const version = 1;

  static const serviceUuid = '4d414e55-0001-4a5f-9c1d-0a1b2c3d4e5f';
  static const liveUuid = '4d414e55-0002-4a5f-9c1d-0a1b2c3d4e5f';
  static const controlUuid = '4d414e55-0003-4a5f-9c1d-0a1b2c3d4e5f';

  /// Numele cu care se anunță mănușa prin Bluetooth (ex. „Manusa-A1F3”).
  static const namePrefix = 'Manusa';

  static const livePacketLength = 14;
  static const packetsPerSecond = 10;

  /// Octet de îndoire = 255: senzor necalibrat sau slot rezervat.
  static const fingerNotCalibrated = 255;

  /// Octet de baterie = 255: mănușa e alimentată prin USB.
  static const batteryUsb = 255;

  /// Senzorii montați, în ordine: deget mare (GPIO32), arătător (GPIO33).
  static const fingerCount = 2;

  /// Contractul păstrează cele cinci poziții v1; ultimele trei sunt 255.
  static const wireFingerSlots = 5;
}

/// Comenzile scrise de telefon în caracteristica Control: [comandă, valoare].
enum ControlCommand {
  calibrateOpen(1),
  calibrateFist(2),
  calibrateGyro(3),
  startSession(4),
  stopSession(5),
  alertThreshold(6);

  const ControlCommand(this.code);
  final int code;
}

/// Starea mâinii, octetul 11 din pachetul Live.
enum HandState {
  rest(0, 'repaus'),
  posture(1, 'postură'),
  action(2, 'acțiune');

  const HandState(this.code, this._label);
  final int code;
  final String _label;
  String get label => tr(_label);

  static HandState fromCode(int code) =>
      HandState.values.firstWhere((s) => s.code == code, orElse: () => throw FormatException('Stare necunoscută: $code'));
}

/// Biții din octetul 13. Flex calibrat înseamnă ambii senzori calibrați.
abstract final class GloveFlags {
  static const flexCalibrated = 1 << 0;
  static const gyroCalibrated = 1 << 1;
  static const sessionActive = 1 << 2;
  static const buttonPressed = 1 << 3;
  static const impactDetected = 1 << 3;
}
