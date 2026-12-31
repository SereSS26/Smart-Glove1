import 'package:sqflite/sqflite.dart';

import '../../core/contract.dart';
import '../../core/tests.dart';
import '../doctor_question.dart';
import '../motor_state.dart';
import '../safety_event.dart';
import 'models.dart';

/// Baza de date de pe telefon: baza principală a aplicației. Cu serverul pornit, sesiunile,
/// testele și medicamentele urcă de aici în contul pacientului (vezi `data/sync/`).
class AppDatabase {
  AppDatabase._(this._db);

  final Database _db;

  static const _version = 5;

  /// Pacientul modului demonstrativ. Datele lui nu trec niciodată într-un cont adevărat.
  static const localPatient = 'p-ion';

  /// Testele făcute cu telefonul sunt măsurători adevărate și cât timp mănușa e simulată, așa că apar și lângă datele ei.
  static final _phoneTests = "(${TestKind.phoneIds.map((id) => "'$id'").join(', ')})";

  /// Contul autentificat: sesiunile noi îi aparțin, iar listele arată doar datele lui.
  String userId = localPatient;

  /// [path] poate fi `inMemoryDatabasePath`, pentru teste.
  static Future<AppDatabase> open(String path, {DatabaseFactory? factory}) async {
    final f = factory ?? databaseFactory;
    final db = await f.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: _version,
        onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
        onUpgrade: (db, from, to) async {
          if (from < 2) await _upgradeTo2(db);
          if (from < 3) await _upgradeTo3(db);
          if (from < 4) await _upgradeTo4(db);
          if (from < 5) await _upgradeTo5(db);
        },
        onCreate: (db, _) async {
          await db.execute('''
            CREATE TABLE sessions (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              started_at INTEGER NOT NULL,
              ended_at INTEGER,
              activity INTEGER NOT NULL,
              note TEXT NOT NULL DEFAULT '',
              avg_freq REAL,
              avg_index INTEGER NOT NULL DEFAULT 0,
              max_index INTEGER NOT NULL DEFAULT 0,
              alert_count INTEGER NOT NULL DEFAULT 0,
              simulated INTEGER NOT NULL
            )''');
          await db.execute('''
            CREATE TABLE samples (
              session_id INTEGER NOT NULL REFERENCES sessions(id) ON DELETE CASCADE,
              t INTEGER NOT NULL,
              freq REAL NOT NULL, rms REAL NOT NULL, idx INTEGER NOT NULL, state INTEGER NOT NULL,
              f1 INTEGER, f2 INTEGER, f3 INTEGER, f4 INTEGER, f5 INTEGER
            )''');
          await db.execute('''
            CREATE TABLE events (
              session_id INTEGER NOT NULL REFERENCES sessions(id) ON DELETE CASCADE,
              t INTEGER NOT NULL,
              kind TEXT NOT NULL,
              text TEXT NOT NULL DEFAULT ''
            )''');
          await db.execute('CREATE INDEX samples_session ON samples(session_id, t)');
          await db.execute('CREATE INDEX events_session ON events(session_id, t)');
          await _upgradeTo2(db);
          await _upgradeTo3(db);
          await _upgradeTo4(db);
          await _upgradeTo5(db);
        },
      ),
    );
    return AppDatabase._(db);
  }

  /// Versiunea 2: al cui e fiecare sesiune, felul ei (liberă / evaluare / test), rezultatele testelor,
  /// medicamentele, dozele, stocul și reminderele.
  static Future<void> _upgradeTo2(Database db) async {
    await db.execute("ALTER TABLE sessions ADD COLUMN user_id TEXT NOT NULL DEFAULT '$localPatient'");
    await db.execute("ALTER TABLE sessions ADD COLUMN kind TEXT NOT NULL DEFAULT 'free'");
    await db.execute('''
      CREATE TABLE test_results (
        session_id INTEGER NOT NULL REFERENCES sessions(id) ON DELETE CASCADE,
        test TEXT NOT NULL,
        started_at INTEGER NOT NULL,
        ended_at INTEGER NOT NULL,
        value REAL NOT NULL,
        metrics TEXT NOT NULL DEFAULT '{}',
        trace TEXT NOT NULL DEFAULT '[]'
      )''');
    await db.execute('CREATE INDEX test_results_session ON test_results(session_id)');
    await db.execute('''
      CREATE TABLE medications (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        user_id TEXT NOT NULL,
        name TEXT NOT NULL,
        strength TEXT NOT NULL DEFAULT '',
        form TEXT NOT NULL DEFAULT 'comprimat',
        dose REAL NOT NULL DEFAULT 1,
        times TEXT NOT NULL DEFAULT '[]',
        stock REAL NOT NULL DEFAULT 0,
        pack_size INTEGER NOT NULL DEFAULT 30,
        warn_days INTEGER NOT NULL DEFAULT 5,
        color INTEGER NOT NULL,
        shape TEXT NOT NULL DEFAULT 'round',
        note TEXT NOT NULL DEFAULT '',
        active INTEGER NOT NULL DEFAULT 1,
        created_at INTEGER NOT NULL
      )''');
    await db.execute('''
      CREATE TABLE intakes (
        med_id INTEGER NOT NULL REFERENCES medications(id) ON DELETE CASCADE,
        scheduled_at INTEGER NOT NULL,
        status TEXT NOT NULL,
        taken_at INTEGER,
        PRIMARY KEY (med_id, scheduled_at)
      )''');
    await db.execute('''
      CREATE TABLE stock_events (
        med_id INTEGER NOT NULL REFERENCES medications(id) ON DELETE CASCADE,
        t INTEGER NOT NULL,
        delta REAL NOT NULL,
        reason TEXT NOT NULL
      )''');
    await db.execute('''
      CREATE TABLE reminders (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        user_id TEXT NOT NULL,
        kind TEXT NOT NULL,
        title TEXT NOT NULL,
        time TEXT NOT NULL,
        days TEXT NOT NULL DEFAULT '[1,2,3,4,5,6,7]',
        enabled INTEGER NOT NULL DEFAULT 1
      )''');
  }

  /// Versiunea 3: sincronizarea cu serverul.
  /// - `remote_id`: id-ul rândului pe server (uuid, generat aici), ca o reîncercare să nu-l dubleze.
  /// - `dirty`: crește la fiecare schimbare; 0 = urcat. Sincronizarea pune 0 doar dacă valoarea
  ///   n-a mai crescut între timp, deci o schimbare făcută în timpul urcării nu se pierde.
  /// - `sync_deletes`: ce s-a șters aici și trebuie șters și pe server.
  static Future<void> _upgradeTo3(Database db) async {
    const uuid = 'lower(hex(randomblob(16)))';
    for (final t in ['sessions', 'test_results', 'medications']) {
      await db.execute('ALTER TABLE $t ADD COLUMN remote_id TEXT');
      await db.execute('UPDATE $t SET remote_id = $uuid');
      await db.execute('CREATE UNIQUE INDEX ${t}_remote ON $t(remote_id)');
      await db.execute('''
        CREATE TRIGGER ${t}_new AFTER INSERT ON $t WHEN NEW.remote_id IS NULL
        BEGIN UPDATE $t SET remote_id = $uuid WHERE rowid = NEW.rowid; END''');
    }
    for (final t in ['sessions', 'test_results', 'medications', 'intakes']) {
      await db.execute('ALTER TABLE $t ADD COLUMN dirty INTEGER NOT NULL DEFAULT 1');
      await db.execute('''
        CREATE TRIGGER ${t}_dirty AFTER UPDATE ON $t WHEN NEW.dirty = OLD.dirty
        BEGIN UPDATE $t SET dirty = OLD.dirty + 1 WHERE rowid = NEW.rowid; END''');
    }
    await db.execute('''
      CREATE TABLE sync_deletes (
        tbl TEXT NOT NULL,
        remote_id TEXT NOT NULL,
        extra INTEGER,
        user_id TEXT NOT NULL
      )''');
    // Sesiunile neterminate nu ajung pe server, deci nici ștergerea lor.
    await db.execute('''
      CREATE TRIGGER sessions_gone AFTER DELETE ON sessions WHEN OLD.ended_at IS NOT NULL
      BEGIN INSERT INTO sync_deletes (tbl, remote_id, user_id) VALUES ('sessions', OLD.remote_id, OLD.user_id); END''');
    await db.execute('''
      CREATE TRIGGER medications_gone AFTER DELETE ON medications
      BEGIN INSERT INTO sync_deletes (tbl, remote_id, user_id) VALUES ('medications', OLD.remote_id, OLD.user_id); END''');
    // O doză anulată („Am luat” → anulează): pe server se șterge după medicament și ora programată.
    await db.execute('''
      CREATE TRIGGER intakes_gone AFTER DELETE ON intakes
      BEGIN
        INSERT INTO sync_deletes (tbl, remote_id, extra, user_id)
        SELECT 'intakes', m.remote_id, OLD.scheduled_at, m.user_id FROM medications m WHERE m.id = OLD.med_id;
      END''');
  }

  /// Versiunea 4: stările ON / OFF și impacturile se țin aici, ca să urce în cont și după o perioadă fără internet.
  static Future<void> _upgradeTo4(Database db) async {
    await db.execute('''
      CREATE TABLE motor_states (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        user_id TEXT NOT NULL,
        at INTEGER NOT NULL,
        kind TEXT NOT NULL,
        remote_id TEXT NOT NULL DEFAULT (lower(hex(randomblob(16)))),
        dirty INTEGER NOT NULL DEFAULT 1
      )''');
    await db.execute('CREATE INDEX motor_states_user ON motor_states(user_id, at)');
    await db.execute('''
      CREATE TABLE safety_events (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        user_id TEXT NOT NULL,
        at INTEGER NOT NULL,
        outcome TEXT NOT NULL,
        simulated INTEGER NOT NULL DEFAULT 0,
        remote_id TEXT NOT NULL DEFAULT (lower(hex(randomblob(16)))),
        dirty INTEGER NOT NULL DEFAULT 1
      )''');
    await db.execute('CREATE INDEX safety_events_user ON safety_events(user_id, at)');
    await db.execute('CREATE INDEX sessions_user ON sessions(user_id, simulated, started_at)');
    // Până acum, spirala și vocea unui cont adevărat erau marcate simulate dacă mănușa nu era conectată.
    const wrong = "SELECT id FROM sessions WHERE simulated = 1 AND kind = 'test' AND user_id <> '$localPatient'";
    final phoneSessions = 'SELECT session_id FROM test_results WHERE test IN $_phoneTests AND session_id IN ($wrong)';
    await db.execute('UPDATE test_results SET dirty = dirty + 1 WHERE session_id IN ($phoneSessions)');
    await db.execute('UPDATE sessions SET simulated = 0 WHERE id IN ($phoneSessions)');
  }

  /// Versiunea 5: întrebările notate pentru medic. Rămân pe telefon; ajung la medic doar în pagina de consultație.
  static Future<void> _upgradeTo5(Database db) async {
    await db.execute('''
      CREATE TABLE doctor_questions (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        user_id TEXT NOT NULL,
        text TEXT NOT NULL,
        created_at INTEGER NOT NULL,
        answered_at INTEGER
      )''');
    await db.execute('CREATE INDEX doctor_questions_user ON doctor_questions(user_id, created_at)');
  }

  /// Șterge de pe telefon tot ce ține de un cont (după ștergerea contului sau la cerere).
  Future<void> deleteUserData(String userId) => _db.transaction((tx) async {
    for (final table in ['sessions', 'medications', 'reminders', 'motor_states', 'safety_events', 'doctor_questions', 'sync_deletes']) {
      await tx.delete(table, where: 'user_id = ?', whereArgs: [userId]);
    }
    // Declanșatoarele de mai sus notează ce s-a șters, ca să se șteargă și pe server; aici nu mai e cazul.
    await tx.delete('sync_deletes', where: 'user_id = ?', whereArgs: [userId]);
  });

  /// Stările motorii notate de pacient, cele mai noi primele.
  Future<List<MotorStateEntry>> motorStates({DateTime? from, DateTime? to, int limit = 200, String? userId}) async {
    final rows = await _db.query(
      'motor_states',
      where: 'user_id = ? AND at >= ? AND at < ?',
      whereArgs: [userId ?? this.userId, from?.millisecondsSinceEpoch ?? 0, to?.millisecondsSinceEpoch ?? (1 << 52)],
      orderBy: 'at DESC',
      limit: limit,
    );
    return [
      for (final r in rows)
        if (MotorStateKind.byId(r['kind']! as String) case final kind?)
          MotorStateEntry(at: DateTime.fromMillisecondsSinceEpoch(r['at']! as int), kind: kind),
    ];
  }

  /// [uploaded]: intrări preluate din versiuni vechi, care au fost deja trimise în cont.
  Future<void> addMotorState(MotorStateEntry entry, {String? userId, bool uploaded = false}) => _db.insert('motor_states', {
    'user_id': userId ?? this.userId,
    'at': entry.at.millisecondsSinceEpoch,
    'kind': entry.kind.id,
    if (uploaded) 'dirty': 0,
  });

  /// Întrebările pentru medic, în ordinea în care au fost notate.
  Future<List<DoctorQuestion>> doctorQuestions({String? userId}) async {
    final rows = await _db.query('doctor_questions', where: 'user_id = ?', whereArgs: [userId ?? this.userId], orderBy: 'created_at, id');
    return [for (final r in rows) DoctorQuestion.fromRow(r)];
  }

  /// Întrebarea nouă primește un număr; una cunoscută se schimbă pe loc.
  Future<DoctorQuestion> saveDoctorQuestion(DoctorQuestion question) async {
    final row = {'user_id': userId, ...question.toRow()};
    if (question.id == null) return question.copyWith(id: await _db.insert('doctor_questions', row));
    await _db.update('doctor_questions', row, where: 'id = ? AND user_id = ?', whereArgs: [question.id, userId]);
    return question;
  }

  Future<void> deleteDoctorQuestion(int id) => _db.delete('doctor_questions', where: 'id = ? AND user_id = ?', whereArgs: [id, userId]);

  /// Un impact semnalat de mănușă și ce a răspuns omul la „Ești bine?”. Întoarce numărul lui, pentru [answerSafetyEvent].
  Future<int> addSafetyEvent(SafetyEvent event, {required bool simulated}) => _db.insert('safety_events', {
    'user_id': userId,
    'at': event.at.millisecondsSinceEpoch,
    'outcome': event.outcome.id,
    'simulated': simulated ? 1 : 0,
  });

  /// Răspunsul venit după ce impactul a fost notat.
  Future<void> answerSafetyEvent(int id, SafetyOutcome outcome) =>
      _db.rawUpdate('UPDATE safety_events SET outcome = ?, dirty = dirty + 1 WHERE id = ?', [outcome.id, id]);

  Future<List<SafetyEvent>> safetyEvents({required bool simulated, DateTime? from, DateTime? to, String? userId}) async {
    final rows = await _db.query(
      'safety_events',
      where: 'user_id = ? AND simulated = ? AND at >= ? AND at < ?',
      whereArgs: [userId ?? this.userId, simulated ? 1 : 0, from?.millisecondsSinceEpoch ?? 0, to?.millisecondsSinceEpoch ?? (1 << 52)],
      orderBy: 'at DESC',
    );
    return [
      for (final r in rows)
        SafetyEvent(at: DateTime.fromMillisecondsSinceEpoch(r['at']! as int), outcome: SafetyOutcome.byId(r['outcome'])),
    ];
  }

  /// Baza de date brută, pentru depozitele care adaugă tabele (medicamente, remindere).
  Database get raw => _db;

  Future<int> startSession({
    required DateTime at,
    required HandState activity,
    required bool simulated,
    SessionKind kind = SessionKind.free,
    String? userId,
  }) => _db.insert('sessions', {
    'started_at': at.millisecondsSinceEpoch,
    'activity': activity.code,
    'simulated': simulated ? 1 : 0,
    'kind': kind.name,
    'user_id': userId ?? this.userId,
  });

  Future<void> addTestResult(int sessionId, TestResultRecord r) => _db.insert('test_results', r.toRow(sessionId));

  Future<List<TestResultRecord>> testResults(int sessionId) async {
    final rows = await _db.query('test_results', where: 'session_id = ?', whereArgs: [sessionId], orderBy: 'started_at');
    return rows.map(TestResultRecord.fromRow).toList();
  }

  /// Rezultatele unui test în timp (cele mai noi primele), pentru comparații și grafice.
  /// [simulated] alege felul datelor de la mănușă; testele adevărate făcute cu telefonul vin oricum.
  Future<List<TestResultRecord>> resultsOf(String test, {required bool simulated, int limit = 30, String? userId}) async {
    final rows = await _db.rawQuery(
      '''SELECT r.* FROM test_results r JOIN sessions s ON s.id = r.session_id
         WHERE r.test = ? AND (s.simulated = ? OR (s.simulated = 0 AND r.test IN $_phoneTests)) AND s.user_id = ? AND s.ended_at IS NOT NULL
         ORDER BY r.started_at DESC LIMIT ?''',
      [test, simulated ? 1 : 0, userId ?? this.userId, limit],
    );
    return rows.map(TestResultRecord.fromRow).toList();
  }

  /// Eșantioanele unei perioade (pentru sumele pe zi, săptămână, lună).
  Future<List<SampleRecord>> samplesBetween(DateTime from, DateTime to, {required bool simulated, String? userId}) async {
    final rows = await _db.rawQuery(
      '''SELECT x.* FROM samples x JOIN sessions s ON s.id = x.session_id
         WHERE s.simulated = ? AND s.user_id = ? AND s.ended_at IS NOT NULL AND x.t >= ? AND x.t < ? ORDER BY x.t''',
      [simulated ? 1 : 0, userId ?? this.userId, from.millisecondsSinceEpoch, to.millisecondsSinceEpoch],
    );
    return rows.map(SampleRecord.fromRow).toList();
  }

  /// Media indicelui de tremor într-o perioadă, fără să aducă toate eșantioanele; null = nicio măsurătoare.
  Future<double?> averageIndex(DateTime from, DateTime to, {required bool simulated}) async {
    final rows = await _db.rawQuery(
      '''SELECT AVG(x.idx) AS mean FROM samples x JOIN sessions s ON s.id = x.session_id
         WHERE s.simulated = ? AND s.user_id = ? AND s.ended_at IS NOT NULL AND x.t >= ? AND x.t < ?''',
      [simulated ? 1 : 0, userId, from.millisecondsSinceEpoch, to.millisecondsSinceEpoch],
    );
    return (rows.first['mean'] as num?)?.toDouble();
  }

  Future<void> addSamples(int sessionId, List<SampleRecord> samples) async {
    final batch = _db.batch();
    for (final s in samples) {
      batch.insert('samples', s.toRow(sessionId));
    }
    await batch.commit(noResult: true);
  }

  Future<void> addEvent(int sessionId, EventRecord e) =>
      _db.insert('events', {'session_id': sessionId, 't': e.at.millisecondsSinceEpoch, 'kind': e.kind.name, 'text': e.text});

  Future<void> setNote(int sessionId, String note) => _db.update('sessions', {'note': note}, where: 'id = ?', whereArgs: [sessionId]);

  /// Închide sesiunea și calculează rezumatul din eșantioane și evenimente.
  /// Pentru testele fără mănușă (ex. spirală, voce), unde `samples` este gol,
  /// folosește scorurile din `test_results` ca să nu salveze `avg_index = 0`.
  Future<SessionRecord> finishSession(int sessionId, {required DateTime at}) async {
    final stats = (await _db.rawQuery(
      '''
      SELECT COUNT(*) AS cnt,
             AVG(CASE WHEN freq > 0 THEN freq END) AS avg_freq,
             COALESCE(ROUND(AVG(idx)), 0) AS avg_index,
             COALESCE(MAX(idx), 0) AS max_index
      FROM samples WHERE session_id = ?''',
      [sessionId],
    )).first;
    var avgIndex = (stats['avg_index']! as num).toInt();
    var maxIndex = (stats['max_index']! as num).toInt();
    var avgFreq = stats['avg_freq'];
    if ((stats['cnt']! as num).toInt() == 0) {
      final testStats = (await _db.rawQuery(
        '''
        SELECT COUNT(*) AS cnt,
               COALESCE(ROUND(AVG(value)), 0) AS avg_val,
               COALESCE(ROUND(MAX(value)), 0) AS max_val
        FROM test_results
        WHERE session_id = ? AND test IN ('rest', 'postural', 'kinetic', 'spiral', 'voice')''',
        [sessionId],
      )).first;
      if ((testStats['cnt']! as num).toInt() > 0) {
        avgIndex = (testStats['avg_val']! as num).toInt().clamp(0, 100);
        maxIndex = (testStats['max_val']! as num).toInt().clamp(0, 100);
      }
    }
    final activity = (await _db.rawQuery('SELECT state FROM samples WHERE session_id = ? GROUP BY state ORDER BY COUNT(*) DESC LIMIT 1', [
      sessionId,
    ]));
    final alerts =
        Sqflite.firstIntValue(await _db.rawQuery("SELECT COUNT(*) FROM events WHERE session_id = ? AND kind = 'alert'", [sessionId])) ?? 0;
    await _db.update(
      'sessions',
      {
        'ended_at': at.millisecondsSinceEpoch,
        'avg_freq': avgFreq,
        'avg_index': avgIndex,
        'max_index': maxIndex,
        'alert_count': alerts,
        if (activity.isNotEmpty) 'activity': activity.first['state'],
      },
      where: 'id = ?',
      whereArgs: [sessionId],
    );
    return (await session(sessionId))!;
  }

  /// La sesiunile cu un singur test, și care a fost.
  static const _sessionColumns = [
    '*',
    "CASE WHEN kind = 'test' THEN (SELECT test FROM test_results WHERE session_id = sessions.id LIMIT 1) END AS test",
  ];

  /// Al cui e sesiunea: medicul demonstrativ deschide și sesiunile pacientului de pe acest telefon.
  Future<String> sessionOwner(int id) async =>
      (await _db.query('sessions', columns: ['user_id'], where: 'id = ?', whereArgs: [id])).single['user_id']! as String;

  Future<SessionRecord?> session(int id) async {
    final rows = await _db.query('sessions', columns: _sessionColumns, where: 'id = ?', whereArgs: [id]);
    return rows.isEmpty ? null : SessionRecord.fromRow(rows.first);
  }

  /// Sesiunile încheiate, cele mai noi primele. Cele simulate nu se amestecă cu cele reale făcute cu mănușa;
  /// testele adevărate făcute cu telefonul apar în ambele liste.
  Future<List<SessionRecord>> sessions({required bool simulated, DateTime? since, int limit = 200, String? userId}) async {
    final rows = await _db.query(
      'sessions',
      columns: _sessionColumns,
      where:
          '''ended_at IS NOT NULL AND (simulated = ? OR (simulated = 0 AND id IN (SELECT session_id FROM test_results WHERE test IN $_phoneTests)))
          AND user_id = ?${since != null ? ' AND started_at >= ?' : ''}''',
      whereArgs: [simulated ? 1 : 0, userId ?? this.userId, if (since != null) since.millisecondsSinceEpoch],
      orderBy: 'started_at DESC',
      limit: limit,
    );
    return rows.map(SessionRecord.fromRow).toList();
  }

  Future<List<SampleRecord>> samples(int sessionId) async {
    final rows = await _db.query('samples', where: 'session_id = ?', whereArgs: [sessionId], orderBy: 't');
    return rows.map(SampleRecord.fromRow).toList();
  }

  Future<List<EventRecord>> events(int sessionId) async {
    final rows = await _db.query('events', where: 'session_id = ?', whereArgs: [sessionId], orderBy: 't');
    return rows.map(EventRecord.fromRow).toList();
  }

  Future<void> deleteSession(int id) => _db.delete('sessions', where: 'id = ?', whereArgs: [id]);

  /// Șterge sesiunile rămase deschise (de ex. aplicația a fost închisă în timpul înregistrării).
  Future<void> deleteUnfinished() => _db.delete('sessions', where: 'ended_at IS NULL');

  Future<void> close() => _db.close();
}
