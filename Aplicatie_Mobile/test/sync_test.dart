import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:manusa_app/core/contract.dart';
import 'package:manusa_app/core/tests.dart';
import 'package:manusa_app/data/db/app_database.dart';
import 'package:manusa_app/data/db/models.dart';
import 'package:manusa_app/data/medication_repository.dart';
import 'package:manusa_app/data/medications.dart';
import 'package:manusa_app/data/motor_state.dart';
import 'package:manusa_app/data/safety_event.dart';
import 'package:manusa_app/data/sync/remote_store.dart';
import 'package:manusa_app/data/sync/sync_service.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Serverul, în memorie: rândurile sunt ținute după cheie, ca un upsert real.
class FakeRemoteStore implements RemoteStore {
  final tables = <String, Map<String, Map<String, Object?>>>{};
  final deletes = <(String, Map<String, Object>)>[];
  final profile = <String, Object?>{};
  int upserts = 0;

  /// Rulează în timpul unui upsert (ex. o schimbare făcută de utilizator chiar atunci).
  Future<void> Function(String table)? during;
  String? failOn;

  @override
  Future<void> upsert(String table, List<Map<String, Object?>> rows, {required String onConflict}) async {
    if (failOn == table) throw const SocketException('fără internet');
    upserts++;
    await during?.call(table);
    final keys = onConflict.split(',');
    final t = tables.putIfAbsent(table, () => {});
    for (final r in rows) {
      t[keys.map((k) => r[k]).join('|')] = r;
    }
  }

  @override
  Future<void> delete(String table, Map<String, Object> match) async => deletes.add((table, match));

  @override
  Future<void> updateProfile(String userId, Map<String, Object?> values) async => profile.addAll(values);

  List<Map<String, Object?>> rows(String table) => (tables[table] ?? {}).values.toList();
}

void main() {
  late AppDatabase db;
  late FakeRemoteStore remote;
  late SyncService sync;
  const me = 'aaaaaaaa-0000-0000-0000-00000000000a';

  setUpAll(sqfliteFfiInit);
  setUp(() async {
    db = await AppDatabase.open(inMemoryDatabasePath, factory: databaseFactoryFfi);
    db.userId = me;
    remote = FakeRemoteStore();
    sync = SyncService(db.raw, remote, userId: me);
  });
  tearDown(() => db.close());

  final t0 = DateTime(2026, 11, 20, 9);

  /// O sesiune încheiată, cu 90 de eșantioane (1:30 min): primul minut indice 20, apoi 60.
  Future<int> recordSession({String? userId}) async {
    final id = await db.startSession(at: t0, activity: HandState.rest, simulated: false, userId: userId);
    await db.addSamples(id, [
      for (var i = 0; i < 90; i++)
        SampleRecord(
          at: t0.add(Duration(seconds: i)),
          frequency: i < 60 ? 0 : 5,
          rms: 1,
          index: i < 60 ? 20 : 60,
          state: i < 70 ? HandState.rest : HandState.posture,
          fingers: const [10, 20, 30, 40, null],
        ),
    ]);
    await db.finishSession(id, at: t0.add(const Duration(seconds: 90)));
    return id;
  }

  test('urcă sesiunile încheiate, cu media pe minut, testele, medicamentele, dozele, stările și impacturile', () async {
    final s = await recordSession();
    await db.startSession(at: t0, activity: HandState.rest, simulated: false); // neterminată: nu urcă
    await db.addTestResult(
      s,
      TestResultRecord(
        test: 'tapping',
        startedAt: t0,
        endedAt: t0.add(const Duration(seconds: 15)),
        value: 3.2,
        metrics: const {'taps': 48},
      ),
    );
    final repo = MedicationRepository(db.raw, userId: me);
    final med = await repo.save(Medication(name: 'Madopar', times: const ['08:00'], createdAt: t0));
    await repo.markTaken(med.id!, DateTime(2026, 11, 20, 8));
    await db.addMotorState(MotorStateEntry(at: t0, kind: MotorStateKind.off));
    final impactId = await db.addSafetyEvent(SafetyEvent(at: t0, outcome: SafetyOutcome.noAnswer), simulated: false);

    expect(await sync.pending(), 6);
    final report = await sync.push(threshold: 55);
    expect((report.sessions, report.minutes, report.tests, report.medications, report.intakes), (1, 2, 1, 1, 1));
    expect(remote.profile['threshold'], 55);

    final session = remote.rows('sessions').single;
    expect(session['id'], matches(RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$')));
    expect(session['user_id'], me);
    expect(session['started_at'], t0.toUtc().toIso8601String());

    final minutes = remote.rows('minute_samples')..sort((a, b) => (a['minute']! as String).compareTo(b['minute']! as String));
    expect(minutes.map((m) => m['idx']), [20, 60]);
    expect(minutes.map((m) => m['freq']), [0, 5]); // frecvența doar pe secundele cu tremor
    expect(minutes.last['state'], HandState.posture.code); // 10 s de repaus, 20 s postural → postural
    expect(minutes.last['idx_max'], 60);
    expect(minutes.first['f1'], 10);
    expect(minutes.first['f5'], isNull);
    expect(minutes.every((m) => m['session_id'] == session['id']), isTrue);

    expect(remote.rows('test_results').single['session_id'], session['id']);
    expect(remote.rows('test_results').single['metrics'], {'taps': 48});
    expect(remote.rows('medications').single['times'], ['08:00']);
    expect(remote.rows('intakes').single['med_id'], remote.rows('medications').single['id']);

    final state = remote.rows('motor_states').single;
    expect((state['user_id'], state['recorded_at'], state['kind']), (me, t0.toUtc().toIso8601String(), 'off'));
    final impact = remote.rows('safety_events').single;
    expect((impact['user_id'], impact['outcome'], impact['simulated']), (me, 'no_answer', false));
    expect(await sync.pending(), 0);

    // Omul a răspuns după ce impactul a urcat: se corectează același rând.
    await db.answerSafetyEvent(impactId, SafetyOutcome.ok);
    await sync.push();
    expect(remote.rows('safety_events').single, {...impact, 'outcome': 'ok'});
  });

  test('a doua sincronizare nu mai trimite nimic; o schimbare urcă același rând, fără dubluri', () async {
    final s = await recordSession();
    await sync.push();
    final calls = remote.upserts;
    await sync.push();
    expect(remote.upserts, calls);

    await db.setNote(s, 'după cafea');
    expect(await sync.pending(), 1);
    await sync.push();
    expect(remote.rows('sessions'), hasLength(1));
    expect(remote.rows('sessions').single['note'], 'după cafea');
  });

  test('o schimbare făcută chiar în timpul urcării nu se pierde', () async {
    final s = await recordSession();
    remote.during = (table) async {
      if (table == 'sessions') await db.setNote(s, 'scrisă în timpul urcării');
    };
    await sync.push();
    expect(await sync.pending(), 1);
    remote.during = null;
    await sync.push();
    expect(remote.rows('sessions').single['note'], 'scrisă în timpul urcării');
  });

  test('ștergerile ajung pe server: sesiunea, medicamentul și doza anulată', () async {
    final s = await recordSession();
    final repo = MedicationRepository(db.raw, userId: me);
    final med = await repo.save(Medication(name: 'Madopar', createdAt: t0));
    final at = DateTime(2026, 11, 20, 8);
    await repo.markTaken(med.id!, at);
    await sync.push();
    final sessionId = remote.rows('sessions').single['id']!;
    final medId = remote.rows('medications').single['id']!;

    await repo.undo(med.id!, at);
    await db.deleteSession(s);
    await repo.delete(med.id!);
    final report = await sync.push();
    expect(report.deletes, 3);
    expect(
      remote.deletes.map((d) => '${d.$1} ${d.$2}'),
      unorderedEquals([
        'sessions {id: $sessionId}',
        'medications {id: $medId}',
        'intakes {med_id: $medId, scheduled_at: ${at.toUtc().toIso8601String()}}',
      ]),
    );
    expect(await sync.pending(), 0);
  });

  test('datele altui cont de pe telefon nu urcă și nu se văd', () async {
    const other = AppDatabase.localPatient;
    final s = await recordSession(userId: other);
    await db.addTestResult(s, TestResultRecord(test: 'voice', startedAt: t0, endedAt: t0, value: 20));
    final med = await MedicationRepository(db.raw, userId: other).save(Medication(name: 'Madopar', userId: other, createdAt: t0));
    await MedicationRepository(db.raw, userId: other).markTaken(med.id!, DateTime(2026, 11, 20, 8));
    await db.addMotorState(
      MotorStateEntry(at: t0, kind: MotorStateKind.on),
      userId: other,
    );
    db.userId = other;
    await db.addSafetyEvent(SafetyEvent(at: t0, outcome: SafetyOutcome.ok), simulated: false);
    db.userId = me;

    expect(await sync.pending(), 0);
    expect((await sync.push(threshold: 60)).total, 0);
    expect(remote.tables.values.expand((rows) => rows.values), isEmpty);

    final to = t0.add(const Duration(days: 1));
    expect(await db.sessions(simulated: false), isEmpty);
    expect(await db.samplesBetween(t0, to, simulated: false), isEmpty);
    expect(await db.resultsOf('voice', simulated: false), isEmpty);
    expect(await db.motorStates(), isEmpty);
    expect(await db.safetyEvents(simulated: false), isEmpty);
    expect(await MedicationRepository(db.raw, userId: me).medications(activeOnly: false), isEmpty);
  });

  test('ștergerea contului golește doar datele lui și nu lasă nimic de urcat', () async {
    const other = 'bbbbbbbb-0000-0000-0000-00000000000b';
    await recordSession();
    await recordSession(userId: other);
    final med = await MedicationRepository(db.raw, userId: me).save(Medication(name: 'Madopar', userId: me, createdAt: t0));
    await MedicationRepository(db.raw, userId: me).markTaken(med.id!, DateTime(2026, 11, 20, 8));
    await db.addMotorState(MotorStateEntry(at: t0, kind: MotorStateKind.on));

    await db.deleteUserData(me);
    expect(await sync.pending(), 0);
    for (final table in ['sessions', 'medications', 'motor_states', 'safety_events', 'sync_deletes']) {
      expect(
        await db.raw.query(table, where: 'user_id = ?', whereArgs: [me]),
        isEmpty,
        reason: table,
      );
    }
    expect(await db.raw.query('intakes'), isEmpty);
    expect(await db.sessions(simulated: false, userId: other), hasLength(1));
    expect(await db.raw.query('samples'), hasLength(90));
  });

  test('fără internet: ce a urcat rămâne urcat, restul așteaptă', () async {
    await recordSession();
    await MedicationRepository(db.raw, userId: me).save(Medication(name: 'Madopar', createdAt: t0));
    remote.failOn = 'sessions';
    await expectLater(sync.push(), throwsA(isA<SocketException>()));
    expect(remote.rows('medications'), hasLength(1));
    expect(await sync.pending(), 1);
    remote.failOn = null;
    await sync.push();
    expect(await sync.pending(), 0);
  });

  test('baza unei versiuni vechi se actualizează fără pierderi, iar datele ei nu trec în contul nou', () async {
    final dir = await Directory.systemTemp.createTemp('manusa_v2');
    final path = p.join(dir.path, 'v2.db');
    final old = await databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 2,
        onCreate: (d, _) async {
          await d.execute('''CREATE TABLE sessions (id INTEGER PRIMARY KEY AUTOINCREMENT, started_at INTEGER NOT NULL, ended_at INTEGER,
            activity INTEGER NOT NULL, note TEXT NOT NULL DEFAULT '', avg_freq REAL, avg_index INTEGER NOT NULL DEFAULT 0,
            max_index INTEGER NOT NULL DEFAULT 0, alert_count INTEGER NOT NULL DEFAULT 0, simulated INTEGER NOT NULL,
            user_id TEXT NOT NULL DEFAULT 'p-ion', kind TEXT NOT NULL DEFAULT 'free')''');
          await d.execute(
            '''CREATE TABLE samples (session_id INTEGER NOT NULL REFERENCES sessions(id) ON DELETE CASCADE, t INTEGER NOT NULL,
            freq REAL NOT NULL, rms REAL NOT NULL, idx INTEGER NOT NULL, state INTEGER NOT NULL,
            f1 INTEGER, f2 INTEGER, f3 INTEGER, f4 INTEGER, f5 INTEGER)''',
          );
          await d.execute('''CREATE TABLE events (session_id INTEGER NOT NULL REFERENCES sessions(id) ON DELETE CASCADE, t INTEGER NOT NULL,
            kind TEXT NOT NULL, text TEXT NOT NULL DEFAULT '')''');
          await d.execute('''CREATE TABLE test_results (session_id INTEGER NOT NULL REFERENCES sessions(id) ON DELETE CASCADE,
            test TEXT NOT NULL, started_at INTEGER NOT NULL, ended_at INTEGER NOT NULL, value REAL NOT NULL,
            metrics TEXT NOT NULL DEFAULT '{}', trace TEXT NOT NULL DEFAULT '[]')''');
          await d.execute('''CREATE TABLE medications (id INTEGER PRIMARY KEY AUTOINCREMENT, user_id TEXT NOT NULL, name TEXT NOT NULL,
            strength TEXT NOT NULL DEFAULT '', form TEXT NOT NULL DEFAULT 'comprimat', dose REAL NOT NULL DEFAULT 1,
            times TEXT NOT NULL DEFAULT '[]', stock REAL NOT NULL DEFAULT 0, pack_size INTEGER NOT NULL DEFAULT 30,
            warn_days INTEGER NOT NULL DEFAULT 5, color INTEGER NOT NULL, shape TEXT NOT NULL DEFAULT 'round',
            note TEXT NOT NULL DEFAULT '', active INTEGER NOT NULL DEFAULT 1, created_at INTEGER NOT NULL)''');
          await d.execute('''CREATE TABLE intakes (med_id INTEGER NOT NULL REFERENCES medications(id) ON DELETE CASCADE,
            scheduled_at INTEGER NOT NULL, status TEXT NOT NULL, taken_at INTEGER, PRIMARY KEY (med_id, scheduled_at))''');
          await d.execute(
            'CREATE TABLE stock_events (med_id INTEGER NOT NULL, t INTEGER NOT NULL, delta REAL NOT NULL, reason TEXT NOT NULL)',
          );
          await d.execute('''CREATE TABLE reminders (id INTEGER PRIMARY KEY AUTOINCREMENT, user_id TEXT NOT NULL, kind TEXT NOT NULL,
            title TEXT NOT NULL, time TEXT NOT NULL, days TEXT NOT NULL DEFAULT '[1,2,3,4,5,6,7]', enabled INTEGER NOT NULL DEFAULT 1)''');
        },
      ),
    );
    final ms = t0.millisecondsSinceEpoch;
    await old.insert('sessions', {'started_at': ms, 'ended_at': ms + 60000, 'activity': 0, 'simulated': 0});
    await old.insert('medications', {'user_id': 'p-ion', 'name': 'Madopar', 'color': 0, 'created_at': ms});
    await old.insert('intakes', {'med_id': 1, 'scheduled_at': ms, 'status': 'taken', 'taken_at': ms});
    // Un cont adevărat fără mănușă: spirala desenată pe telefon era marcată greșit ca simulată.
    for (final test in ['spiral', 'tapping_glove']) {
      final id = await old.insert('sessions', {
        'started_at': ms,
        'ended_at': ms + 15000,
        'activity': 2,
        'simulated': 1,
        'user_id': 'u-vechi',
        'kind': 'test',
      });
      await old.insert('test_results', {'session_id': id, 'test': test, 'started_at': ms, 'ended_at': ms + 15000, 'value': 30});
    }
    await old.close();

    final updated = await AppDatabase.open(path, factory: databaseFactoryFfi);
    final row = (await updated.raw.query('sessions', where: "user_id = 'p-ion'")).single;
    expect(row['remote_id'], matches(RegExp(r'^[0-9a-f]{32}$')));
    expect(row['dirty'], greaterThan(0));
    expect(await updated.sessions(simulated: false), hasLength(1)); // modul demonstrativ le vede în continuare

    final phoneTest = (await updated.sessions(simulated: false, userId: 'u-vechi')).single;
    expect((phoneTest.test, phoneTest.simulated), (TestKind.spiral, false));
    expect((await updated.sessions(simulated: true, userId: 'u-vechi')).map((s) => s.simulated), unorderedEquals([true, false]));

    // Un cont adevărat deschis pe același telefon pornește gol.
    updated.userId = me;
    expect(await updated.sessions(simulated: false), isEmpty);
    expect(await MedicationRepository(updated.raw, userId: me).medications(), isEmpty);
    expect(await SyncService(updated.raw, remote, userId: me).pending(), 0);

    await updated.addMotorState(MotorStateEntry(at: t0, kind: MotorStateKind.on));
    expect(await updated.motorStates(), hasLength(1));
    await updated.close();
    await dir.delete(recursive: true);
  });
}
