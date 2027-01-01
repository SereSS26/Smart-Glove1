import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform, kDebugMode, kIsWeb;
import 'package:flutter/material.dart' show ThemeMode;
import 'package:shared_preferences/shared_preferences.dart';

/// De unde vin datele mănușii.
enum DataSource {
  /// Mănușă simulată, fără hardware (modul demonstrativ).
  demo('demo', 'Demo'),

  /// Numai pentru dezvoltare: mănușa legată prin USB la calculator, prin puntea tools/usb_bridge.py.
  usb('usb', 'USB'),

  /// Mănușa reală, prin Bluetooth Low Energy.
  ble('ble', 'Bluetooth');

  const DataSource(this.key, this.label);

  /// Numele sub care se salvează. Nu se schimbă, chiar dacă ordinea sau eticheta se schimbă.
  final String key;
  final String label;

  /// Sursele care se pot alege. USB apare doar la dezvoltare, pe Android; în browser rămâne Demo.
  static List<DataSource> get visible => kIsWeb ? const [demo] : [ble, demo, if (_usbDebugging) usb];

  static bool get _usbDebugging => kDebugMode && defaultTargetPlatform == TargetPlatform.android;

  /// Mănușa reală se poate lega doar din aplicația instalată (nu din browser).
  static bool get isRealGloveAvailable => !kIsWeb;

  /// Sursa pentru „Am mănușa”.
  static DataSource get realGlove => kIsWeb ? demo : ble;

  /// Până la versiunea 0.4 se salva poziția din listă. A patra era legătura prin rețea, scoasă între
  /// timp: cine o folosea are mănușa reală, deci trece pe Bluetooth.
  static const _oldPositions = [demo, usb, ble, ble];

  static DataSource restore({String? key, int? oldPosition, bool? oldDemoMode}) {
    final saved =
        values.where((s) => s.key == key).firstOrNull ??
        _oldPositions.asMap()[oldPosition] ??
        (key == null && oldPosition == null && (oldDemoMode ?? true) ? demo : realGlove);
    return visible.contains(saved) ? saved : realGlove;
  }
}

/// Setările păstrate pe telefon între porniri.
class AppSettings {
  const AppSettings({
    required this.source,
    required this.alertThreshold,
    required this.onboardingDone,
    this.themeMode = ThemeMode.light,
    this.lastDeviceId,
    this.lastDeviceName,
    this.lastCalibration,
  });

  final DataSource source;

  /// Indicele 0–100 peste care apare alerta.
  final int alertThreshold;
  final bool onboardingDone;

  /// Tema: deschisă, întunecată sau ca telefonul.
  final ThemeMode themeMode;
  final String? lastDeviceId;
  final String? lastDeviceName;
  final DateTime? lastCalibration;

  /// Datele sunt simulate: sesiunile se marchează și nu se amestecă cu cele reale.
  bool get demoMode => source == DataSource.demo;

  static const minThreshold = 20;
  static const maxThreshold = 95;
  static const thresholdStep = 5;

  AppSettings copyWith({
    DataSource? source,
    int? alertThreshold,
    bool? onboardingDone,
    ThemeMode? themeMode,
    String? lastDeviceId,
    String? lastDeviceName,
    DateTime? lastCalibration,
  }) => AppSettings(
    source: source ?? this.source,
    alertThreshold: alertThreshold ?? this.alertThreshold,
    onboardingDone: onboardingDone ?? this.onboardingDone,
    themeMode: themeMode ?? this.themeMode,
    lastDeviceId: lastDeviceId ?? this.lastDeviceId,
    lastDeviceName: lastDeviceName ?? this.lastDeviceName,
    lastCalibration: lastCalibration ?? this.lastCalibration,
  );
}

class SettingsStore {
  SettingsStore(this._prefs);

  final SharedPreferences _prefs;

  AppSettings load() {
    final cal = _prefs.getInt('lastCalibration');
    return AppSettings(
      source: DataSource.restore(
        key: _prefs.getString('source'),
        oldPosition: _prefs.getInt('dataSource'),
        oldDemoMode: _prefs.getBool('demoMode'),
      ),
      alertThreshold: (_prefs.getInt('alertThreshold') ?? 60).clamp(AppSettings.minThreshold, AppSettings.maxThreshold),
      onboardingDone: _prefs.getBool('onboardingDone') ?? false,
      // Până la versiunea 0.7 se salva singur „system”, fără să-l fi ales cineva; doar „dark” a fost sigur ales de om.
      themeMode:
          ThemeMode.values.asNameMap()[_prefs.getString('appearance')] ??
          (_prefs.getString('theme') == ThemeMode.dark.name ? ThemeMode.dark : ThemeMode.light),
      lastDeviceId: _prefs.getString('lastDeviceId'),
      lastDeviceName: _prefs.getString('lastDeviceName'),
      lastCalibration: cal == null ? null : DateTime.fromMillisecondsSinceEpoch(cal),
    );
  }

  /// Cheile versiunilor vechi: poziția din listă, tema, adresa din rețea a mănușii și a serverului vocal.
  static const _oldKeys = ['dataSource', 'demoMode', 'themeMode', 'theme', 'wifiHost', 'wifiName', 'voiceServerUrl'];

  Future<void> save(AppSettings s) async {
    await _prefs.setString('source', s.source.key);
    await _prefs.setInt('alertThreshold', s.alertThreshold);
    await _prefs.setBool('onboardingDone', s.onboardingDone);
    await _prefs.setString('appearance', s.themeMode.name);
    if (s.lastDeviceId != null) await _prefs.setString('lastDeviceId', s.lastDeviceId!);
    if (s.lastDeviceName != null) await _prefs.setString('lastDeviceName', s.lastDeviceName!);
    if (s.lastCalibration != null) await _prefs.setInt('lastCalibration', s.lastCalibration!.millisecondsSinceEpoch);
    for (final key in _oldKeys) {
      if (_prefs.containsKey(key)) await _prefs.remove(key);
    }
  }
}
