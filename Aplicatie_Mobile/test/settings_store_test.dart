import 'package:flutter/material.dart' show ThemeMode;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:manusa_app/data/secure_store.dart';
import 'package:manusa_app/data/settings_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<SharedPreferences> prefsWith(Map<String, Object> values) {
    SharedPreferences.setMockInitialValues(values);
    return SharedPreferences.getInstance();
  }

  group('sursa datelor după actualizare', () {
    test('pozițiile salvate de versiunile vechi duc la aceeași sursă; Wi-Fi trece pe Bluetooth', () async {
      for (final (position, expected) in [(0, DataSource.demo), (1, DataSource.usb), (2, DataSource.ble), (3, DataSource.ble)]) {
        final prefs = await prefsWith({'dataSource': position, 'wifiHost': '192.168.1.37', 'wifiName': 'Manusa-A1F3'});
        expect(SettingsStore(prefs).load().source, expected, reason: 'poziția $position');
      }
    });

    test('o valoare necunoscută nu oprește aplicația: rămâne mănușa reală', () async {
      expect(SettingsStore(await prefsWith({'dataSource': 9})).load().source, DataSource.ble);
      expect(SettingsStore(await prefsWith({'dataSource': -1})).load().source, DataSource.ble);
      expect(SettingsStore(await prefsWith({'source': 'altceva'})).load().source, DataSource.ble);
    });

    test('prima versiune salva doar „mod demonstrativ”', () async {
      expect(SettingsStore(await prefsWith({'demoMode': false})).load().source, DataSource.ble);
      expect(SettingsStore(await prefsWith({'demoMode': true})).load().source, DataSource.demo);
      expect(SettingsStore(await prefsWith({})).load().source, DataSource.demo);
    });

    test('la prima salvare rămâne numele sursei, iar cheile vechi dispar', () async {
      final prefs = await prefsWith({
        'dataSource': 3,
        'demoMode': false,
        'wifiHost': '192.168.1.37',
        'voiceServerUrl': 'http://x',
        'themeMode': 2,
      });
      final store = SettingsStore(prefs);
      final settings = store.load();
      // Tema veche (număr) nu fusese aleasă de om.
      expect(settings.themeMode, ThemeMode.light);
      await store.save(settings.copyWith(themeMode: ThemeMode.dark));
      expect(prefs.getString('source'), 'ble');
      expect(prefs.getString('appearance'), 'dark');
      for (final key in ['dataSource', 'demoMode', 'wifiHost', 'wifiName', 'voiceServerUrl', 'themeMode']) {
        expect(prefs.containsKey(key), isFalse, reason: key);
      }
      expect(store.load().source, DataSource.ble);
      expect(store.load().themeMode, ThemeMode.dark);
    });

    test('pragul ieșit din limite revine în ele', () async {
      expect(SettingsStore(await prefsWith({'alertThreshold': 500})).load().alertThreshold, AppSettings.maxThreshold);
      expect(SettingsStore(await prefsWith({'alertThreshold': -3})).load().alertThreshold, AppSettings.minThreshold);
    });
  });

  group('tema', () {
    test('prima pornire e pe tema deschisă, și pe un telefon întunecat', () async {
      expect(SettingsStore(await prefsWith({})).load().themeMode, ThemeMode.light);
    });

    test('„system” salvat singur de versiunile vechi devine deschisă; „dark” a fost ales de om și rămâne', () async {
      for (final (old, expected) in [('system', ThemeMode.light), ('light', ThemeMode.light), ('dark', ThemeMode.dark)]) {
        final prefs = await prefsWith({'theme': old});
        final store = SettingsStore(prefs);
        expect(store.load().themeMode, expected, reason: old);
        await store.save(store.load());
        expect(prefs.containsKey('theme'), isFalse);
        expect(store.load().themeMode, expected, reason: '$old, după salvare');
      }
    });

    test('„Sistem” ales acum din Setări rămâne ales', () async {
      final store = SettingsStore(await prefsWith({}));
      await store.save(store.load().copyWith(themeMode: ThemeMode.system));
      expect(store.load().themeMode, ThemeMode.system);
    });
  });

  group('păstrarea criptată', () {
    const storage = FlutterSecureStorage();
    const session = 'sb-proiect-auth-token';

    test('sesiunea, profilul și contactul de urgență ies din preferințe', () async {
      FlutterSecureStorage.setMockInitialValues({});
      final prefs = await prefsWith({
        session: '{"access_token":"secret"}',
        'auth.profile': '{"id":"u1"}',
        'emergencyContact:u1': '{"phone":"0700"}',
        'alertThreshold': 55,
        'auth.remember': true,
      });
      final store = await SecureStore.open(prefs);
      expect(store.read(session), contains('secret'));
      expect(prefs.getKeys(), unorderedEquals(['alertThreshold', 'auth.remember', 'secure.ready']));
      expect((await storage.readAll()).keys, unorderedEquals([session, 'auth.profile', 'emergencyContact:u1']));

      // La pornirea următoare se citesc din locul criptat.
      expect((await SecureStore.open(prefs)).read('auth.profile'), '{"id":"u1"}');
    });

    test('pe iPhone, ce a rămas după dezinstalare nu deschide contul vechi', () async {
      FlutterSecureStorage.setMockInitialValues({session: 'sesiunea veche'});
      final store = await SecureStore.open(await prefsWith({}));
      expect(store.read(session), isNull);
      expect(await storage.readAll(), isEmpty);
    });

    test('ștergerea contului scoate doar cheile lui', () async {
      FlutterSecureStorage.setMockInitialValues({});
      final store = await SecureStore.open(await prefsWith({}));
      await store.write('emergencyContact:u1', 'a');
      await store.write('emergencyContact:u2', 'b');
      await store.removeWhere((key) => key.contains('u1'));
      expect(store.read('emergencyContact:u1'), isNull);
      expect(await storage.readAll(), {'emergencyContact:u2': 'b'});
    });

    test('sesiunea Supabase trece prin același loc', () async {
      FlutterSecureStorage.setMockInitialValues({});
      final store = await SecureStore.open(await prefsWith({}));
      final local = SecureSessionStorage(store, session);
      expect(await local.hasAccessToken(), isFalse);
      await local.persistSession('{"access_token":"x"}');
      expect(await local.accessToken(), '{"access_token":"x"}');
      expect(await storage.read(key: session), isNotNull);
      await local.removePersistedSession();
      expect(await storage.readAll(), isEmpty);
    });
  });
}
