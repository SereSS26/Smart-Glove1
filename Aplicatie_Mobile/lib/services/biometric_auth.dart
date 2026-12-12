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

/// Preferința utilizatorului: cere Face ID / amprentă la redeschiderea aplicației.
class BiometricEnabledNotifier extends Notifier<bool> {
  static const _key = 'auth.biometricLock';

  @override
  bool build() => ref.watch(prefsProvider).getBool(_key) ?? false;

  Future<void> set(bool enabled) async {
    state = enabled;
    await ref.read(prefsProvider).setBool(_key, enabled);
  }
}

final biometricEnabledProvider = NotifierProvider<BiometricEnabledNotifier, bool>(BiometricEnabledNotifier.new);

/// Stare de sesiune curentă: devine true după autentificarea cu parolă sau după deblocarea biometrică.
class BiometricUnlockedNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  void unlock() => state = true;
  void lock() => state = false;
}

final biometricUnlockedProvider = NotifierProvider<BiometricUnlockedNotifier, bool>(BiometricUnlockedNotifier.new);
