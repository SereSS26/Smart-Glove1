import 'package:supabase_flutter/supabase_flutter.dart' as sb;

/// Datele contului de pe server: aici urcă sincronizarea și de aici aduce ce lipsește pe telefon.
/// Pe telefon: [SupabaseRemoteStore]; în teste: o variantă în memorie.
abstract class RemoteStore {
  /// Adaugă sau înlocuiește rândurile (după cheia [onConflict], ex. `id` sau `med_id,scheduled_at`).
  Future<void> upsert(String table, List<Map<String, Object?>> rows, {required String onConflict});

  /// Șterge rândurile care au toate valorile din [match].
  Future<void> delete(String table, Map<String, Object> match);

  /// Toate rândurile contului [userId]. [since]: numai cele de atunci încoace; [among]: numai cele cu o valoare din listă.
  Future<List<Map<String, Object?>>> fetch(
    String table, {
    required String userId,
    (String column, DateTime at)? since,
    (String column, List<String> values)? among,
  });

  /// Profilul contului (ex. pragul de alertă, pe care îl vede medicul).
  Future<Map<String, Object?>> profile(String userId);

  Future<void> updateProfile(String userId, Map<String, Object?> values);
}

class SupabaseRemoteStore implements RemoteStore {
  SupabaseRemoteStore(this._client);

  final sb.SupabaseClient _client;

  /// Cheile tabelelor fără `id`: rândurile se citesc în ordinea lor, ca paginile să nu se suprapună.
  static const _keys = {
    'minute_samples': ['session_id', 'minute'],
    'intakes': ['med_id', 'scheduled_at'],
  };

  /// PostgREST dă cel mult 1.000 de rânduri la o cerere.
  static const _page = 1000;

  @override
  Future<void> upsert(String table, List<Map<String, Object?>> rows, {required String onConflict}) async {
    if (rows.isEmpty) return;
    await _client.from(table).upsert(rows, onConflict: onConflict);
  }

  @override
  Future<void> delete(String table, Map<String, Object> match) => _client.from(table).delete().match(match);

  @override
  Future<List<Map<String, Object?>>> fetch(
    String table, {
    required String userId,
    (String column, DateTime at)? since,
    (String column, List<String> values)? among,
  }) async {
    final out = <Map<String, Object?>>[];
    for (;;) {
      var rows = _client.from(table).select().eq('user_id', userId);
      if (since case (final column, final at)) rows = rows.gte(column, at.toUtc().toIso8601String());
      if (among case (final column, final values)) rows = rows.inFilter(column, values);
      sb.PostgrestTransformBuilder<sb.PostgrestList> sorted = rows;
      for (final key in _keys[table] ?? const ['id']) {
        sorted = sorted.order(key, ascending: true);
      }
      final page = await sorted.range(out.length, out.length + _page - 1);
      out.addAll(page);
      if (page.length < _page) return out;
    }
  }

  @override
  Future<Map<String, Object?>> profile(String userId) => _client.from('profiles').select('threshold').eq('id', userId).single();

  @override
  Future<void> updateProfile(String userId, Map<String, Object?> values) => _client.from('profiles').update(values).eq('id', userId);
}
