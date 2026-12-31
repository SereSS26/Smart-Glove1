import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:local_auth/local_auth.dart';

import '../l10n/messages.dart';
import '../state/providers.dart';

/// Serviciu de deblocare biometrică (Face ID / Touch ID pe iOS, amprentă pe Android).
class BiometricAuthService {
  BiometricAuthService([LocalAuthentication? auth]) : _auth = auth ?? LocalAuthentication();

  final LocalAuthentication _auth;

  Future<bool> isSupported() async {
    if (kIsWeb) return false;
    try {
      final supported = await _auth.isDeviceSupported();
      final canCheck = await _auth.canCheckBiometrics;
      if (!supported && !canCheck) return false;
      final available = await _auth.getAvailableBiometrics();
      return available.isNotEmpty || supported;
    } catch (_) {
      return false;
    }
  }

  Future<bool> authenticate({String? reason}) async {
    if (kIsWeb) return true;
    try {
      return await _auth.authenticate(
        localizedReason: reason ?? tr('Confirmă identitatea cu Face ID sau amprentă pentru a intra în cont.'),
        options: const AuthenticationOptions(stickyAuth: true, biometricOnly: false),
      );
    } catch (_) {
      return false;
    }
  }
}

final biometricServiceProvider = Provider<BiometricAuthService>((ref) => BiometricAuthService());

/// Adevărat dacă dispozitivul suportă deblocare biometrică (Face ID / amprentă).
final biometricSupportedProvider = FutureProvider<bool>((ref) => ref.watch(biometricServiceProvider).isSupported());

/// Preferința utilizatorului: cere Face ID / amprentă la redeschiderea aplicației (separat pe cont).
class BiometricEnabledNotifier extends Notifier<bool> {
  static const _legacyKey = 'auth.biometricLock';

  String _keyFor(String userId) => userId.isEmpty ? _legacyKey : 'auth.biometricLock:$userId';

  @override
  bool build() {
    final prefs = ref.watch(prefsProvider);
    final userId = ref.watch(authProvider.select((u) => u?.id ?? ''));
    return prefs.getBool(_keyFor(userId)) ?? false;
  }

  Future<void> set(bool enabled) async {
    final userId = ref.read(authProvider)?.id ?? '';
    state = enabled;
    await ref.read(prefsProvider).setBool(_keyFor(userId), enabled);
  }
}

final biometricEnabledProvider = NotifierProvider<BiometricEnabledNotifier, bool>(BiometricEnabledNotifier.new);

/// Stare de sesiune curentă: devine true după autentificarea cu parolă sau după deblocarea biometrică.
class BiometricUnlockedNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  void unlock() {
    state = true;
    ref.read(sessionTimedOutProvider.notifier).clear();
  }

  void lock() => state = false;
}

/// Sesiunea medicului a stat prea mult în fundal: cere deblocarea telefonului înainte de a arăta ceva.
class SessionTimedOut extends Notifier<bool> {
  @override
  bool build() => false;

  void expire() => state = true;
  void clear() => state = false;
}

final sessionTimedOutProvider = NotifierProvider<SessionTimedOut, bool>(SessionTimedOut.new);

final biometricUnlockedProvider = NotifierProvider<BiometricUnlockedNotifier, bool>(BiometricUnlockedNotifier.new);
