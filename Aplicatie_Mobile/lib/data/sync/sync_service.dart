import 'dart:convert';
import 'dart:math';

import 'package:sqflite/sqflite.dart';

import 'remote_store.dart';

/// Ce a urcat o sincronizare.
class SyncReport {
  const SyncReport({this.medications = 0, this.intakes = 0, this.sessions = 0, this.minutes = 0, this.tests = 0, this.deletes = 0});
  final int medications;
  final int intakes;
  final int sessions;
  final int minutes;
  final int tests;
  final int deletes;

  int get total => medications + intakes + sessions + tests + deletes;
}

/// Urcă pe server datele contului [userId] din baza de pe telefon: medicamentele și dozele,
/// sesiunile încheiate (cu media pe minut a eșantioanelor), rezultatele testelor și ștergerile.
///
/// Fiecare rând are un `remote_id` generat pe telefon, deci o urcare reluată după o eroare
/// înlocuiește rândurile în loc să le dubleze. Un rând se marchează urcat (`dirty = 0`) doar
/// dacă nu s-a schimbat între timp.
class SyncService {
  SyncService(this._db, this._remote, {required this.userId});

  final Database _db;
  final RemoteStore _remote;
  final String userId;

  static const _batch = 500;
  static const _sessionsPerRound = 50;

  /// Câte lucruri așteaptă să urce.
  Future<int> pending() async {
    Future<int> count(String sql) async => Sqflite.firstIntValue(await _db.rawQuery(sql, [userId])) ?? 0;
    return await count('SELECT COUNT(*) FROM medications WHERE user_id = ? AND dirty > 0') +
        await count('SELECT COUNT(*) FROM intakes i JOIN medications m ON m.id = i.med_id WHERE m.user_id = ? AND i.dirty > 0') +
        await count('SELECT COUNT(*) FROM sessions WHERE user_id = ? AND ended_at IS NOT NULL AND dirty > 0') +
        await count(
          'SELECT COUNT(*) FROM test_results r JOIN sessions s ON s.id = r.session_id '
          'WHERE s.user_id = ? AND s.ended_at IS NOT NULL AND r.dirty > 0',
        ) +
        await count('SELECT COUNT(*) FROM motor_states WHERE user_id = ? AND dirty > 0') +
        await count('SELECT COUNT(*) FROM safety_events WHERE user_id = ? AND dirty > 0') +
        await count('SELECT COUNT(*) FROM sync_deletes WHERE user_id = ?');
  }

  /// Urcă tot ce așteaptă. Ștergerile merg primele, ca o doză anulată și apoi reluată să nu fie ștearsă după upsert.
  Future<SyncReport> push({int? threshold}) async {
    if (threshold != null) await _remote.updateProfile(userId, {'threshold': threshold});
    final deletes = await _pushDeletes();
    final meds = await _pushMedications();
    final intakes = await _pushIntakes();
    var sessions = 0;
    var minutes = 0;
    // Pe ture, după rowid: o sesiune schimbată chiar acum urcă la sincronizarea următoare, nu în buclă.
    var after = 0;
    while (true) {
      final (s, m, last) = await _pushSessions(after);
      if (s == 0) break;
      sessions += s;
      minutes += m;
      after = last;
    }
    final tests = await _pushTests();
    await _pushSimple('motor_states', (r) => {'kind': r['kind']});
    await _pushSimple('safety_events', (r) => {'outcome': r['outcome'], 'simulated': r['simulated'] == 1});
    return SyncReport(medications: meds, intakes: intakes, sessions: sessions, minutes: minutes, tests: tests, deletes: deletes);
  }

  Future<int> _pushMedications() async {
    final rows = await _db.rawQuery('SELECT rowid AS rid, * FROM medications WHERE user_id = ? AND dirty > 0', [userId]);
    await _upsert('medications', [for (final r in rows) medicationRow(r)], 'id');
    await _markClean('medications', rows);
    return rows.length;
  }

  Future<int> _pushIntakes() async {
    final rows = await _db.rawQuery(
      'SELECT i.rowid AS rid, i.*, m.remote_id AS med_remote FROM intakes i JOIN medications m ON m.id = i.med_id '
      'WHERE m.user_id = ? AND i.dirty > 0',
      [userId],
    );
    await _upsert('intakes', [
      for (final r in rows)
        {
          'med_id': uuidOf(r['med_remote']),
          'user_id': userId,
          'scheduled_at': _ts(r['scheduled_at']),
          'status': r['status'],
          'taken_at': _ts(r['taken_at']),
        },
    ], 'med_id,scheduled_at');
    await _markClean('intakes', rows);
    return rows.length;
  }

  /// O tură de cel mult [_sessionsPerRound] sesiuni, cu mediile lor pe minut.
  Future<(int, int, int)> _pushSessions(int afterRowid) async {
    final rows = await _db.rawQuery(
      'SELECT rowid AS rid, * FROM sessions WHERE user_id = ? AND ended_at IS NOT NULL AND dirty > 0 AND rowid > ? ORDER BY rowid LIMIT ?',
      [userId, afterRowid, _sessionsPerRound],
    );
    if (rows.isEmpty) return (0, 0, afterRowid);
    await _upsert('sessions', [for (final r in rows) sessionRow(r, userId)], 'id');
    final minutes = <Map<String, Object?>>[];
    for (final r in rows) {
      minutes.addAll(
        await minuteRows(_db, r['id']! as int, sessionRemoteId: r['remote_id']! as String, userId: userId, simulated: r['simulated'] == 1),
      );
    }
    await _upsert('minute_samples', minutes, 'session_id,minute');
    await _markClean('sessions', rows);
    return (rows.length, minutes.length, rows.last['rid']! as int);
  }

  Future<int> _pushTests() async {
    final rows = await _db.rawQuery(
      'SELECT r.rowid AS rid, r.*, s.remote_id AS session_remote, s.simulated AS simulated FROM test_results r '
      'JOIN sessions s ON s.id = r.session_id WHERE s.user_id = ? AND s.ended_at IS NOT NULL AND r.dirty > 0',
      [userId],
    );
    await _upsert('test_results', [
      for (final r in rows)
        {
          'id': uuidOf(r['remote_id']),
          'session_id': uuidOf(r['session_remote']),
          'user_id': userId,
          'test': r['test'],
          'started_at': _ts(r['started_at']),
          'ended_at': _ts(r['ended_at']),
          'value': r['value'],
          'metrics': jsonDecode(r['metrics']! as String),
          'trace': jsonDecode(r['trace']! as String),
          'simulated': r['simulated'] == 1,
        },
    ], 'id');
    await _markClean('test_results', rows);
    return rows.length;
  }

  /// Tabelele cu un rând pe eveniment (stări ON / OFF, impacturi).
  Future<void> _pushSimple(String table, Map<String, Object?> Function(Map<String, Object?> row) values) async {
    final rows = await _db.rawQuery('SELECT rowid AS rid, * FROM $table WHERE user_id = ? AND dirty > 0', [userId]);
    await _upsert(table, [
      for (final r in rows) {'id': uuidOf(r['remote_id']), 'user_id': userId, 'recorded_at': _ts(r['at']), ...values(r)},
    ], 'id');
    await _markClean(table, rows);
  }

  Future<int> _pushDeletes() async {
    final rows = await _db.rawQuery('SELECT rowid AS rid, * FROM sync_deletes WHERE user_id = ?', [userId]);
    for (final r in rows) {
      final id = uuidOf(r['remote_id'])!;
      switch (r['tbl']) {
        case 'intakes':
          await _remote.delete('intakes', {'med_id': id, 'scheduled_at': _ts(r['extra'])!});
        case final String table:
          await _remote.delete(table, {'id': id});
      }
      await _db.delete('sync_deletes', where: 'rowid = ?', whereArgs: [r['rid']]);
    }
    return rows.length;
  }

  Future<void> _upsert(String table, List<Map<String, Object?>> rows, String onConflict) async {
    for (var i = 0; i < rows.length; i += _batch) {
      await _remote.upsert(table, rows.sublist(i, min(i + _batch, rows.length)), onConflict: onConflict);
    }
  }

  /// Marchează urcat doar ce nu s-a schimbat între timp (dirty are aceeași valoare ca la citire).
  Future<void> _markClean(String table, List<Map<String, Object?>> rows) async {
    final batch = _db.batch();
    for (final r in rows) {
      batch.rawUpdate('UPDATE $table SET dirty = 0 WHERE rowid = ? AND dirty = ?', [r['rid'], r['dirty']]);
    }
    await batch.commit(noResult: true);
  }
}

/// Id-ul din telefon (32 de cifre hexa) → uuid cu cratime, ca pe server.
String? uuidOf(Object? hex) {
  if (hex == null) return null;
  final h = (hex as String).replaceAll('-', '');
  if (h.length != 32) return hex;
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}

/// Milisecunde → dată ISO în UTC, cum o vrea serverul.
String? _ts(Object? ms) => ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms as int, isUtc: true).toIso8601String();

Map<String, Object?> medicationRow(Map<String, Object?> r) => {
  'id': uuidOf(r['remote_id']),
  'user_id': r['user_id'],
  'name': r['name'],
  'strength': r['strength'],
  'form': r['form'],
  'dose': r['dose'],
  'times': jsonDecode(r['times']! as String),
  'stock': r['stock'],
  'pack_size': r['pack_size'],
  'warn_days': r['warn_days'],
  'color': r['color'],
  'shape': r['shape'],
  'note': r['note'],
  'active': r['active'] == 1,
  'created_at': _ts(r['created_at']),
};

Map<String, Object?> sessionRow(Map<String, Object?> r, String userId) => {
  'id': uuidOf(r['remote_id']),
  'user_id': userId,
  'started_at': _ts(r['started_at']),
  'ended_at': _ts(r['ended_at']),
  'activity': r['activity'],
  'kind': r['kind'],
  'note': r['note'],
  'avg_freq': r['avg_freq'],
  'avg_index': r['avg_index'],
  'max_index': r['max_index'],
  'alert_count': r['alert_count'],
  'simulated': r['simulated'] == 1,
};

/// Media pe minut a eșantioanelor unei sesiuni: frecvența doar pe secundele cu tremor,
/// indicele mediu și maxim, activitatea cea mai des întâlnită și degetele.
Future<List<Map<String, Object?>>> minuteRows(
  DatabaseExecutor db,
  int sessionId, {
  required String sessionRemoteId,
  required String userId,
  required bool simulated,
}) async {
  final rows = await db.rawQuery(
    '''SELECT (t / 60000) * 60000 AS minute,
              COALESCE(AVG(CASE WHEN freq > 0 THEN freq END), 0) AS freq,
              AVG(rms) AS rms, ROUND(AVG(idx)) AS idx, MAX(idx) AS idx_max,
              ROUND(AVG(f1)) AS f1, ROUND(AVG(f2)) AS f2, ROUND(AVG(f3)) AS f3, ROUND(AVG(f4)) AS f4, ROUND(AVG(f5)) AS f5
       FROM samples WHERE session_id = ? GROUP BY t / 60000 ORDER BY minute''',
    [sessionId],
  );
  final states = await db.rawQuery(
    'SELECT (t / 60000) * 60000 AS minute, state, COUNT(*) AS n FROM samples WHERE session_id = ? GROUP BY t / 60000, state',
    [sessionId],
  );
  final topState = <int, (int, int)>{};
  for (final s in states) {
    final m = s['minute']! as int;
    final n = s['n']! as int;
    if (n > (topState[m]?.$2 ?? -1)) topState[m] = (s['state']! as int, n);
  }
  int? whole(Object? v) => v == null ? null : (v as num).round();
  return [
    for (final r in rows)
      {
        'session_id': uuidOf(sessionRemoteId),
        'user_id': userId,
        'minute': _ts(r['minute']),
        'freq': (r['freq']! as num).toDouble(),
        'rms': (r['rms']! as num).toDouble(),
        'idx': whole(r['idx']),
        'idx_max': whole(r['idx_max']),
        'state': topState[r['minute']! as int]?.$1 ?? 0,
        'f1': whole(r['f1']),
        'f2': whole(r['f2']),
        'f3': whole(r['f3']),
        'f4': whole(r['f4']),
        'f5': whole(r['f5']),
        'simulated': simulated,
      },
  ];
}
