import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kDebugMode;

import '../services/voice/voice_api.dart' show voiceServerUri;

/// Legătura cu serverul (Supabase). Adresa și cheia publică sunt scrise aici, ca aplicația să meargă
/// cu serverul și când e pornită simplu, cu Run din Android Studio. Cheia publică (publishable) e făcută
/// să stea în aplicație: datele sunt protejate de regulile din bază (RLS).
///
/// Se pot schimba la pornire: `--dart-define-from-file=config/supabase.json`.
/// Fără server (doar modul demonstrativ): `--dart-define=SUPABASE_OFF=true`.
/// În `flutter test` serverul e mereu oprit, ca testele să nu depindă de internet.
abstract final class Backend {
  static const url = String.fromEnvironment('SUPABASE_URL', defaultValue: 'https://lalswqwzhxarjlcxkgpo.supabase.co');
  static const publishableKey = String.fromEnvironment(
    'SUPABASE_PUBLISHABLE_KEY',
    defaultValue: 'sb_publishable_8zwHb9GLedyv3tfGXLry1g_ZDRGk-i_',
  );
  static const _off = bool.fromEnvironment('SUPABASE_OFF');

  /// Serverul de analiză vocală, din aceeași configurare. Fără adresă, analiza se face doar pe telefon.
  /// Nu se pune aici o adresă implicită: ar trimite vocea unui server care nu e al aplicației.
  static final Uri? voiceServer = voiceServerUri(const String.fromEnvironment('VOICE_SERVER_URL'), debug: kDebugMode);

  static final bool enabled = !_off && url.isNotEmpty && publishableKey.isNotEmpty && !_inTests;

  static bool get _inTests {
    try {
      return Platform.environment.containsKey('FLUTTER_TEST');
    } catch (_) {
      return false;
    }
  }
}
