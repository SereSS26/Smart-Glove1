/// Legătura cu serverul (Supabase). Adresa și cheia publică vin din `config/supabase.json`:
///   flutter run --dart-define-from-file=config/supabase.json
/// Fără ele (de ex. în `flutter test`), aplicația merge ca înainte: conturile demo scrise în cod și clinica demo.
abstract final class Backend {
  static const url = String.fromEnvironment('SUPABASE_URL');
  static const publishableKey = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');

  static bool get enabled => url.isNotEmpty && publishableKey.isNotEmpty;
}
