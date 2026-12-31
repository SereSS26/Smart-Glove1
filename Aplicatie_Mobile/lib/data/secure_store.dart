import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show GotrueAsyncStorage, LocalStorage;

import '../state/providers.dart';

/// Locul pentru datele care spun cine e omul: sesiunea, profilul, contactul de urgență.
/// Pe telefon sunt criptate (Keychain, respectiv Android Keystore). Valorile se citesc o singură
/// dată, la pornire, ca ecranele să nu aștepte.
class SecureStore {
  SecureStore._(this._values, this._write);

  final Map<String, String> _values;
  final Future<void> Function(String key, String? value) _write;

  /// Browserul nu are un loc criptat, iar testele nu au telefon: acolo rămân preferințele.
  factory SecureStore.plain(SharedPreferences prefs) => SecureStore._({
    for (final key in prefs.getKeys())
      if (prefs.get(key) case final String value) key: value,
  }, (key, value) async => value == null ? prefs.remove(key) : prefs.setString(key, value));

  static const _ready = 'secure.ready';

  /// Mută aici valorile păstrate necriptat de versiunile vechi. Dacă telefonul nu mai poate decripta
  /// ce era salvat (de exemplu după o restaurare), se pornește de la zero: omul intră din nou în cont.
  static Future<SecureStore> open(SharedPreferences prefs, {FlutterSecureStorage storage = _storage}) async {
    Future<void> write(String key, String? value) async {
      try {
        value == null ? await storage.delete(key: key) : await storage.write(key: key, value: value);
      } catch (_) {
        // Rămâne în memorie până la închiderea aplicației, dar niciodată necriptat pe telefon.
      }
    }

    var values = <String, String>{};
    try {
      // Pe iPhone, Keychain supraviețuiește dezinstalării: la prima pornire se golește.
      if (prefs.getBool(_ready) != true) await storage.deleteAll();
      values = {...await storage.readAll()};
    } catch (_) {
      try {
        await storage.deleteAll();
      } catch (_) {
        // Fără loc criptat: aplicația merge, dar cere parola la fiecare pornire.
      }
    }
    for (final key in prefs.getKeys().where(_isSensitive).toList()) {
      if (prefs.get(key) case final String value) {
        values[key] = value;
        await write(key, value);
      }
      await prefs.remove(key);
    }
    await prefs.setBool(_ready, true);
    return SecureStore._(values, write);
  }

  static bool _isSensitive(String key) =>
      key == 'auth.profile' || key.startsWith('emergencyContact') || (key.startsWith('sb-') && key.contains('-auth-token'));

  static const _storage = FlutterSecureStorage(
    iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock_this_device, synchronizable: false),
  );

  String? read(String key) => _values[key];

  Future<void> write(String key, String? value) {
    value == null ? _values.remove(key) : _values[key] = value;
    return _write(key, value);
  }

  /// Șterge tot ce ține de un cont.
  Future<void> removeWhere(bool Function(String key) test) async {
    for (final key in _values.keys.where(test).toList()) {
      await write(key, null);
    }
  }
}

final secureStoreProvider = Provider<SecureStore>((ref) => SecureStore.plain(ref.watch(prefsProvider)));

/// Sesiunea Supabase (tokenurile), păstrată criptat.
class SecureSessionStorage extends LocalStorage {
  const SecureSessionStorage(this._store, this._key);

  final SecureStore _store;
  final String _key;

  @override
  Future<void> initialize() async {}

  @override
  Future<bool> hasAccessToken() async => _store.read(_key) != null;

  @override
  Future<String?> accessToken() async => _store.read(_key);

  @override
  Future<void> removePersistedSession() => _store.write(_key, null);

  @override
  Future<void> persistSession(String persistSessionString) => _store.write(_key, persistSessionString);
}

/// Codul temporar al linkului din e-mail (PKCE), păstrat criptat.
class SecurePkceStorage extends GotrueAsyncStorage {
  const SecurePkceStorage(this._store);

  final SecureStore _store;

  @override
  Future<String?> getItem({required String key}) async => _store.read(key);

  @override
  Future<void> removeItem({required String key}) => _store.write(key, null);

  @override
  Future<void> setItem({required String key, required String value}) => _store.write(key, value);
}
