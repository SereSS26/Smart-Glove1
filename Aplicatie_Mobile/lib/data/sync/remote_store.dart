import 'package:supabase_flutter/supabase_flutter.dart' as sb;

/// Unde urcă sincronizarea. Pe telefon: [SupabaseRemoteStore]; în teste: o variantă în memorie.
abstract class RemoteStore {
  /// Adaugă sau înlocuiește rândurile (după cheia [onConflict], ex. `id` sau `med_id,scheduled_at`).
  Future<void> upsert(String table, List<Map<String, Object?>> rows, {required String onConflict});

  /// Șterge rândurile care au toate valorile din [match].
  Future<void> delete(String table, Map<String, Object> match);

  /// Schimbă câmpuri din profilul contului (ex. pragul de alertă, pe care îl vede medicul).
  Future<void> updateProfile(String userId, Map<String, Object?> values);
}

class SupabaseRemoteStore implements RemoteStore {
  SupabaseRemoteStore(this._client);

  final sb.SupabaseClient _client;

  @override
  Future<void> upsert(String table, List<Map<String, Object?>> rows, {required String onConflict}) async {
    if (rows.isEmpty) return;
    await _client.from(table).upsert(rows, onConflict: onConflict);
  }

  @override
  Future<void> delete(String table, Map<String, Object> match) => _client.from(table).delete().match(match);

  @override
  Future<void> updateProfile(String userId, Map<String, Object?> values) => _client.from('profiles').update(values).eq('id', userId);
}
