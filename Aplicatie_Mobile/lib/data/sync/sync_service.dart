import 'dart:convert';
import 'dart:math';

import 'package:sqflite/sqflite.dart';

import '../db/models.dart';
import 'remote_store.dart';

/// Ce a urcat o sincronizare.
class SyncReport {
  const SyncReport({
    this.medications = 0,
    this.intakes = 0,
    this.sessions = 0,
    this.minutes = 0,
    this.tests = 0,
    this.deletes = 0,
    this.medicationsHere = 0,
  });
  final int medications;
  final int intakes;
  final int sessions;
  final int minutes;
  final int tests;
  final int deletes;

  /// Câte medicamente s-au schimbat pe acest telefon, după lista din cont.
  final int medicationsHere;

  int get total => medications + intakes + sessions + tests + deletes;
}

/// Ține la fel datele contului [userId] de pe telefon și de pe server: medicamentele și dozele, sesiunile încheiate
/// (cu media pe minut a eșantioanelor), rezultatele testelor, stările și impacturile.
///
/// [push] urcă ce s-a schimbat aici. Fiecare rând are un `remote_id` generat pe telefon, deci o urcare reluată după o
/// eroare înlocuiește rândurile în loc să le dubleze. Un rând se marchează urcat (`dirty = 0`) doar dacă nu s-a schimbat
/// între timp. [pull] aduce ce lipsește: istoricul unui telefon nou, sau ce s-a făcut pe alt telefon. Ce s-a schimbat aici
/// și n-a urcat încă nu se înlocuiește niciodată.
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

  /// Pragul de alertă ține de cont, nu de telefon: o schimbare făcută aici ([here]) urcă, una făcută pe alt telefon vine
  /// aici. Întoarce pragul valabil.
  Future<int> syncThreshold(int here) async {
    final known = (await _state())['threshold'] as int?;
    final there = (await _remote.profile(userId))['threshold'] as int?;
    final changedHere = known != null && here != known;
    final value = there == null || changedHere ? here : there;
    if (value != there) await _remote.updateProfile(userId, {'threshold': value});
    if (value != known) await _saveState({'threshold': value});
    return value;
  }

  /// Urcă tot ce așteaptă. Ștergerile merg primele, ca o doză anulată și apoi reluată să nu fie ștearsă după upsert.
  Future<SyncReport> push() async {
    final deletes = await _pushDeletes();
    final (meds, medsHere) = await _syncMedications();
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
    return SyncReport(
      medications: meds,
      intakes: intakes,
      sessions: sessions,
      minutes: minutes,
      tests: tests,
      deletes: deletes,
      medicationsHere: medsHere,
    );
  }

  /// Aduce dozele, sesiunile, testele, stările și impacturile care nu sunt pe acest telefon: prima dată pe toate, apoi doar
  /// pe cele recente. Nu șterge nimic de aici. [stop] devine adevărat când omul a ieșit din cont. Întoarce câte a adus.
  Future<int> pull({bool Function()? stop}) async {
    final started = DateTime.now().millisecondsSinceEpoch;
    final last = (await _state())['pulled_at'] as int?;
    // Un telefon fără internet poate urca abia după câteva zile ce a înregistrat.
    final since = last == null ? null : DateTime.fromMillisecondsSinceEpoch(last).subtract(const Duration(days: 30));
    bool stopped() => stop?.call() ?? false;
    var added = 0;
    for (final part in [
      () => _pullIntakes(since, stopped),
      () => _pullSessions(since, stopped),
      () => _pullSimple('motor_states', since, stopped, (r) => {'kind': r['kind']}),
      () => _pullSimple('safety_events', since, stopped, (r) => {'outcome': r['outcome'], 'simulated': _flag(r['simulated'])}),
    ]) {
      added += await part();
      if (stopped()) return added;
    }
    await _saveState({'pulled_at': started});
    return added;
  }

  Future<Map<String, Object?>> _state() async =>
      (await _db.query('sync_state', where: 'user_id = ?', whereArgs: [userId])).firstOrNull ?? const {};

  Future<void> _saveState(Map<String, Object?> values) => _db.transaction((tx) async {
    final changed = await tx.update('sync_state', values, where: 'user_id = ?', whereArgs: [userId]);
    if (changed == 0) await tx.insert('sync_state', {'user_id': userId, ...values});
  });

  /// Lista de medicamente e aceeași pe toate telefoanele contului: întâi urcă schimbările de aici, apoi cele neschimbate iau
  /// forma de pe server. Unul care a fost în cont și nu mai e a fost șters de pe alt telefon: nu mai apare și nu mai sună
  /// nici aici, chiar dacă între timp i s-a bifat o doză. Întoarce câte au urcat și câte s-au schimbat aici.
  Future<(int, int)> _syncMedications() async {
    final there = {for (final r in await _remote.fetch('medications', userId: userId)) _hex(r['id']): r};
    final rows = [
      for (final r in await _db.rawQuery('SELECT rowid AS rid, * FROM medications WHERE user_id = ? AND dirty > 0', [userId]))
        if (r['uploaded'] == 0 || there.containsKey(r['remote_id'])) r,
    ];
    final sent = {for (final r in rows) r['remote_id']! as String: medicationRow(r)};
    await _upsert('medications', sent.values.toList(), 'id');
    await _markClean('medications', rows, uploaded: true);
    there.addAll(sent);
    final changedHere = await _db.transaction((tx) async {
      var changed = 0;
      for (final row in await tx.query('medications', where: 'user_id = ?', whereArgs: [userId])) {
        final server = there.remove(row['remote_id']);
        if (server == null ? row['uploaded'] == 0 : row['dirty'] != 0) continue;
        final values = server == null ? const {'active': 0} : _medicationHere(server);
        if (row['dirty'] == 0 && values.entries.every((e) => row[e.key] == e.value)) continue;
        await tx.update('medications', values, where: 'id = ?', whereArgs: [row['id']]);
        await tx.update('medications', {'dirty': 0}, where: 'id = ?', whereArgs: [row['id']]);
        changed++;
      }
      final deleted = await _deletedHere(tx, 'medications');
      for (final MapEntry(key: id, value: row) in there.entries) {
        if (deleted.contains((id, null))) continue;
        await tx.insert('medications', {..._medicationHere(row), 'user_id': userId, 'remote_id': id, 'uploaded': 1, 'dirty': 0});
        changed++;
      }
      return changed;
    });
    return (rows.length, changedHere);
  }

  Future<int> _pullIntakes(DateTime? since, bool Function() stopped) async {
    final rows = await _remote.fetch('intakes', userId: userId, since: since == null ? null : ('scheduled_at', since));
    if (rows.isEmpty || stopped()) return 0;
    return _db.transaction((tx) async {
      final meds = {
        for (final m in await tx.query('medications', columns: ['id', 'remote_id'], where: 'user_id = ?', whereArgs: [userId]))
          m['remote_id']: m['id']! as int,
      };
      final here = {
        for (final i in await tx.rawQuery('SELECT i.* FROM intakes i JOIN medications m ON m.id = i.med_id WHERE m.user_id = ?', [userId]))
          (i['med_id'], i['scheduled_at']): i,
      };
      final undone = await _deletedHere(tx, 'intakes');
      final batch = tx.batch();
      var added = 0;
      for (final r in rows) {
        final med = meds[_hex(r['med_id'])], at = _ms(r['scheduled_at']), taken = _ms(r['taken_at']);
        if (med == null || undone.contains((_hex(r['med_id']), at))) continue;
        final mine = here[(med, at)];
        if (mine != null && (mine['dirty'] != 0 || (mine['status'] == r['status'] && mine['taken_at'] == taken))) continue;
        batch.insert('intakes', {
          'med_id': med,
          'scheduled_at': at,
          'status': r['status'],
          'taken_at': taken,
          'dirty': 0,
        }, conflictAlgorithm: ConflictAlgorithm.replace);
        added++;
      }
      await batch.commit(noResult: true);
      return added;
    });
  }

  /// Pe ture, cele mai noi primele. O sesiune intră întreagă, cu mediile pe minut și testele ei, sau deloc.
  Future<int> _pullSessions(DateTime? since, bool Function() stopped) async {
    final rows = await _remote.fetch('sessions', userId: userId, since: since == null ? null : ('started_at', since));
    final known = {
      for (final s in await _db.query('sessions', columns: ['remote_id'], where: 'user_id = ?', whereArgs: [userId])) s['remote_id'],
      for (final (id, _) in await _deletedHere(_db, 'sessions')) id,
    };
    final missing = [
      for (final r in rows)
        if (r['ended_at'] != null && !known.contains(_hex(r['id']))) r,
    ]..sort((a, b) => _ms(b['started_at'])!.compareTo(_ms(a['started_at'])!));
    var added = 0;
    for (var i = 0; i < missing.length; i += _sessionsPerRound) {
      final round = missing.sublist(i, min(i + _sessionsPerRound, missing.length));
      final among = ('session_id', [for (final r in round) r['id']! as String]);
      final minutes = await _remote.fetch('minute_samples', userId: userId, among: among);
      final tests = await _remote.fetch('test_results', userId: userId, among: among);
      if (stopped()) return added;
      await _db.transaction((tx) async {
        final here = <Object?, (int id, int startedAt, Object? simulated)>{};
        for (final r in round) {
          final row = _sessionHere(r);
          final id = await tx.insert('sessions', {...row, 'user_id': userId, 'remote_id': _hex(r['id']), 'from_account': 1, 'dirty': 0});
          here[r['id']] = (id, row['started_at']! as int, r['simulated']);
        }
        final batch = tx.batch();
        for (final r in minutes) {
          final (id, startedAt, simulated) = here[r['session_id']]!;
          // Versiunile vechi urcau și ce trimitea mănușa simulată în timpul unui test adevărat, făcut cu telefonul.
          if (r['simulated'] != simulated) continue;
          batch.insert('samples', {
            'session_id': id,
            // Primul minut începe odată cu sesiunea.
            't': max(_ms(r['minute'])!, startedAt),
            for (final column in ['freq', 'rms', 'idx', 'state', 'f1', 'f2', 'f3', 'f4', 'f5']) column: r[column],
          });
        }
        for (final r in tests) {
          final (id, _, _) = here[r['session_id']]!;
          batch.insert('test_results', {...TestResultRecord.fromServer(r).toRow(id), 'remote_id': _hex(r['id']), 'dirty': 0});
        }
        await batch.commit(noResult: true);
      });
      added += round.length;
    }
    return added;
  }

  /// Tabelele cu un rând pe eveniment (stări ON / OFF, impacturi).
  Future<int> _pullSimple(
    String table,
    DateTime? since,
    bool Function() stopped,
    Map<String, Object?> Function(Map<String, Object?> row) values,
  ) async {
    final rows = await _remote.fetch(table, userId: userId, since: since == null ? null : ('recorded_at', since));
    if (rows.isEmpty || stopped()) return 0;
    return _db.transaction((tx) async {
      final known = {
        for (final r in await tx.query(table, columns: ['remote_id'], where: 'user_id = ?', whereArgs: [userId])) r['remote_id'],
      };
      final batch = tx.batch();
      var added = 0;
      for (final r in rows) {
        if (known.contains(_hex(r['id']))) continue;
        batch.insert(table, {'user_id': userId, 'at': _ms(r['recorded_at']), 'remote_id': _hex(r['id']), 'dirty': 0, ...values(r)});
        added++;
      }
      await batch.commit(noResult: true);
      return added;
    });
  }

  /// Ce s-a șters aici și încă nu s-a șters și pe server: nu se aduce înapoi.
  Future<Set<(Object?, Object?)>> _deletedHere(DatabaseExecutor db, String table) async => {
    for (final r in await db.query('sync_deletes', where: 'user_id = ? AND tbl = ?', whereArgs: [userId, table]))
      (r['remote_id'], r['extra']),
  };

  /// Dozele medicamentelor din cont. Ale unuia șters de pe alt telefon nu mai au unde ajunge; ale unuia adăugat chiar acum
  /// așteaptă să urce el.
  Future<int> _pushIntakes() async {
    final rows = await _db.rawQuery(
      'SELECT i.rowid AS rid, i.*, m.remote_id AS med_remote, m.active AS med_active FROM intakes i JOIN medications m ON m.id = i.med_id '
      'WHERE m.user_id = ? AND m.uploaded = 1 AND i.dirty > 0',
      [userId],
    );
    final sent = rows.where((r) => r['med_active'] == 1).toList();
    await _upsert('intakes', [
      for (final r in sent)
        {
          'med_id': uuidOf(r['med_remote']),
          'user_id': userId,
          'scheduled_at': _ts(r['scheduled_at']),
          'status': r['status'],
          'taken_at': _ts(r['taken_at']),
        },
    ], 'med_id,scheduled_at');
    await _markClean('intakes', rows);
    return sent.length;
  }

  /// O tură de cel mult [_sessionsPerRound] sesiuni, cu mediile lor pe minut. La una adusă din cont, mediile sunt deja pe
  /// server; de aici urcă doar ce s-a schimbat (nota).
  Future<(int, int, int)> _pushSessions(int afterRowid) async {
    final rows = await _db.rawQuery(
      'SELECT rowid AS rid, * FROM sessions WHERE user_id = ? AND ended_at IS NOT NULL AND dirty > 0 AND rowid > ? ORDER BY rowid LIMIT ?',
      [userId, afterRowid, _sessionsPerRound],
    );
    if (rows.isEmpty) return (0, 0, afterRowid);
    await _upsert('sessions', [for (final r in rows) sessionRow(r, userId)], 'id');
    final minutes = <Map<String, Object?>>[];
    for (final r in rows.where((r) => r['from_account'] == 0)) {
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
  Future<void> _markClean(String table, List<Map<String, Object?>> rows, {bool uploaded = false}) async {
    final batch = _db.batch();
    for (final r in rows) {
      final values = {'dirty': 0, if (uploaded) 'uploaded': 1};
      batch.update(table, values, where: 'rowid = ? AND dirty = ?', whereArgs: [r['rid'], r['dirty']]);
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

/// Invers: uuid-ul serverului → id-ul din telefon.
String _hex(Object? uuid) => (uuid! as String).replaceAll('-', '');

/// Milisecunde → dată ISO în UTC, cum o vrea serverul.
String? _ts(Object? ms) => ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms as int, isUtc: true).toIso8601String();

int? _ms(Object? iso) => iso == null ? null : DateTime.parse(iso as String).millisecondsSinceEpoch;

int _flag(Object? value) => value == true ? 1 : 0;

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

/// Rândul de pe server → coloanele de pe telefon (inversul lui [medicationRow]).
Map<String, Object?> _medicationHere(Map<String, Object?> r) => {
  for (final column in ['name', 'strength', 'form', 'dose', 'stock', 'pack_size', 'warn_days', 'color', 'shape', 'note']) column: r[column],
  'times': jsonEncode(r['times']),
  'active': _flag(r['active']),
  'created_at': _ms(r['created_at']),
};

/// Inversul lui [sessionRow].
Map<String, Object?> _sessionHere(Map<String, Object?> r) => {
  for (final column in ['activity', 'kind', 'note', 'avg_freq', 'avg_index', 'max_index', 'alert_count']) column: r[column],
  'started_at': _ms(r['started_at']),
  'ended_at': _ms(r['ended_at']),
  'simulated': _flag(r['simulated']),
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
