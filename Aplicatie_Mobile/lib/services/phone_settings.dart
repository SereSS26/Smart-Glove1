import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart' as handler;

enum Access {
  granted,

  /// Se poate cere (din nou).
  denied,

  /// Telefonul nu mai arată cererea: permisiunea se dă doar din setări.
  blocked,
}

/// Ce ține de telefon: permisiunea de Bluetooth, paginile din setările lui și lista de aplicații.
class PhoneSettings {
  const PhoneSettings();

  /// Partea nativă e în `MainActivity`; iOS nu permite deschiderea acestor pagini.
  static const _channel = MethodChannel('ro.manusa/system');

  static bool get _android => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Android 11 și mai vechi: căutarea prin Bluetooth cere permisiunea de localizare.
  Future<bool> get bluetoothNeedsLocation async => _android && (await DeviceInfoPlugin().androidInfo).version.sdkInt < 31;

  /// Pe iOS întrebarea o pune sistemul la prima folosire, iar refuzul apare ca `BleStatus.unauthorized`.
  Future<Access> bluetoothAccess({bool ask = false}) async {
    if (!_android) return Access.granted;
    final needed = await bluetoothNeedsLocation
        ? [handler.Permission.locationWhenInUse]
        : [handler.Permission.bluetoothScan, handler.Permission.bluetoothConnect];
    final states = ask ? (await needed.request()).values.toList() : [for (final p in needed) await p.status];
    if (states.every((s) => s.isGranted)) return Access.granted;
    return states.any((s) => s.isPermanentlyDenied) ? Access.blocked : Access.denied;
  }

  bool get canOpenBluetooth => _android;

  Future<void> openApp() => handler.openAppSettings();
  Future<void> openBluetooth() => _open('openBluetooth');
  Future<void> openLocation() => _open('openLocation');

  /// Android: fără poză a ecranului în lista de aplicații (pe iPhone o acoperă aplicația însăși).
  Future<void> hideInRecents(bool hidden) async {
    if (!_android) return;
    try {
      await _channel.invokeMethod<void>('hideInRecents', hidden);
    } catch (_) {
      // Partea nativă lipsește în teste.
    }
  }

  Future<void> _open(String page) async {
    try {
      await _channel.invokeMethod<void>(page);
    } on PlatformException {
      await openApp(); // Telefoane fără pagina respectivă.
    }
  }
}

final phoneSettingsProvider = Provider<PhoneSettings>((ref) => const PhoneSettings());
