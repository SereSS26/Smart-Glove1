import 'dart:io' show Platform;

/// Legătura cu serverul (Supabase). Adresa și cheia publică sunt scrise aici, ca aplicația să meargă
/// cu serverul și când e pornită simplu, cu Run din Android Studio. Cheia publică (publishable) e făcută
/// să stea în aplicație: datele sunt protejate de regulile din bază (RLS).
///
/// Se pot schimba la pornire: `--dart-define-from-file=config/supabase.json`.
/// Fără server (conturile demo scrise în cod): `--dart-define=SUPABASE_OFF=true`.
/// În `flutter test` serverul e mereu oprit, ca testele să nu depindă de internet.
abstract final class Backend {
  static const url = String.fromEnvironment('SUPABASE_URL', defaultValue: 'https://lalswqwzhxarjlcxkgpo.supabase.co');
  static const publishableKey = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY', defaultValue: 'sb_publishable_8zwHb9GLedyv3tfGXLry1g_ZDRGk-i_');
  static const _off = bool.fromEnvironment('SUPABASE_OFF');
  static const demoMode = bool.fromEnvironment('DEMO_MODE');

  /// Adresa HTTPS a serverului AI vocal în cloud (ex. Render/Railway), setată la build:
  /// `--dart-define=VOICE_SERVER_URL=https://smart-glove-voice-ai.onrender.com`
  static const voiceServerUrl = String.fromEnvironment('VOICE_SERVER_URL');

  /// Cheie API opțională pentru serverul AI vocal (`X-API-Key`), setată la build:
  /// `--dart-define=VOICE_API_KEY=...`
  static const voiceApiKey = String.fromEnvironment('VOICE_API_KEY');
  static bool get hasCloudVoiceServer => voiceServerUrl.startsWith('https://');

  static final bool enabled = !_off && url.isNotEmpty && publishableKey.isNotEmpty && !_inTests;

  /// Butoanele demo de pe autentificare apar doar fără server real sau când sunt cerute explicit cu `DEMO_MODE=true`.
  static bool get showDemoAccounts => !enabled || demoMode;

  static bool get _inTests {
    try {
      return Platform.environment.containsKey('FLUTTER_TEST');
    } catch (_) {
      return false;
    }
  }
}
