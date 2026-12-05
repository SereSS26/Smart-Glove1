import 'auth_live_readonly_test.dart' as checks;

/// Compatibilitate pentru vechea comandă de verificare RLS:
/// flutter test tool/rls_check_test.dart \
///   --dart-define-from-file=config/supabase.json --reporter expanded
///
/// Verifică autentificarea, legăturile medic–pacient, istoricul și izolarea
/// citirilor. Clientul blochează orice scriere clinică: verificarea nu încearcă
/// ștergeri sau modificări de rol pe baza reală. Drepturile de scriere sunt
/// definite în supabase/migrations și trebuie testate într-o bază izolată.
void main() => checks.main();
