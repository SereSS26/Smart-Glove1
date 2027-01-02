import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:manusa_app/core/contract.dart';
import 'package:manusa_app/core/tests.dart';
import 'package:manusa_app/data/clinic_repository.dart';
import 'package:manusa_app/data/db/app_database.dart';
import 'package:manusa_app/data/db/models.dart';
import 'package:manusa_app/data/doctor_question.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late AppDatabase db;

  setUpAll(sqfliteFfiInit);
  setUp(() async => db = await AppDatabase.open(inMemoryDatabasePath, factory: databaseFactoryFfi));
  tearDown(() => db.close());

  SampleRecord sample(DateTime t, double freq, int index, HandState state) =>
      SampleRecord(at: t, frequency: freq, rms: index * 0.3, index: index, state: state, fingers: const [10, 20, 30, 40, null]);

  test('o sesiune salvată are rezumatul corect', () async {
    final t0 = DateTime(2026, 11, 19, 9);
    final id = await db.startSession(at: t0, activity: HandState.rest, simulated: false);
    await db.addSamples(id, [
      sample(t0, 0, 20, HandState.rest),
      sample(t0.add(const Duration(seconds: 1)), 4.0, 60, HandState.rest),
      sample(t0.add(const Duration(seconds: 2)), 5.0, 70, HandState.posture),
    ]);
    await db.addEvent(id, EventRecord(at: t0, kind: EventKind.alert));
    await db.addEvent(id, EventRecord(at: t0, kind: EventKind.mark));
    final s = await db.finishSession(id, at: t0.add(const Duration(minutes: 3)));

    expect(s.avgFrequency, closeTo(4.5, 1e-9)); // secunda fără tremor nu intră în medie
    expect(s.avgIndex, 50);
    expect(s.maxIndex, 70);
    expect(s.alertCount, 1);
    expect(s.activity, HandState.rest);
    expect(s.duration, const Duration(minutes: 3));
    expect((await db.samples(id)).last.fingers, [10, 20]);
  });

  test('sesiunile simulate nu apar în istoricul real', () async {
    final t0 = DateTime(2026, 11, 19, 9);
    final real = await db.startSession(at: t0, activity: HandState.rest, simulated: false);
    final demo = await db.startSession(at: t0, activity: HandState.rest, simulated: true);
    await db.finishSession(real, at: t0);
    await db.finishSession(demo, at: t0);
    await db.startSession(at: t0, activity: HandState.rest, simulated: false); // neîncheiată

    expect((await db.sessions(simulated: false)).map((s) => s.id), [real]);
    expect((await db.sessions(simulated: true)).map((s) => s.id), [demo]);
  });

  test('testele făcute cu telefonul apar și lângă datele simulate ale mănușii, și lângă cele reale', () async {
    final t0 = DateTime(2026, 11, 19, 9);
    Future<int> test(TestKind kind, {required bool simulated}) async {
      final id = await db.startSession(at: t0, activity: kind.state, simulated: simulated, kind: SessionKind.test);
      await db.addTestResult(id, TestResultRecord(test: kind.id, startedAt: t0, endedAt: t0, value: 40));
      await db.finishSession(id, at: t0);
      return id;
    }

    final voice = await test(TestKind.voice, simulated: false);
    final spiral = await test(TestKind.spiral, simulated: false);
    final tapping = await test(TestKind.tappingGlove, simulated: true);

    expect((await db.sessions(simulated: true)).map((s) => s.id), unorderedEquals([voice, spiral, tapping]));
    expect((await db.sessions(simulated: false)).map((s) => s.id), unorderedEquals([voice, spiral]));
    for (final simulated in [true, false]) {
      expect(await db.resultsOf(TestKind.voice.id, simulated: simulated), hasLength(1));
      expect(await db.resultsOf(TestKind.spiral.id, simulated: simulated), hasLength(1));
      expect(await db.resultsOf(TestKind.tappingGlove.id, simulated: simulated), hasLength(simulated ? 1 : 0));
    }

    // Raportul nu numește simulate niște măsurători adevărate.
    final from = DateTime(2026, 11, 19), to = DateTime(2026, 11, 20);
    expect((await localRecord(db, from: from, to: to, simulated: true)).simulated, isTrue);
    await db.deleteSession(tapping);
    final record = await localRecord(db, from: from, to: to, simulated: true);
    expect(record.simulated, isFalse);
    expect(record.sessions, hasLength(2));
  });

  test('o înregistrare întreruptă se păstrează până la ultima secundă; cea fără date se șterge', () async {
    final t0 = DateTime(2026, 11, 19, 9);
    final cut = await db.startSession(at: t0, activity: HandState.rest, simulated: false);
    await db.addSamples(cut, [for (var i = 0; i < 20; i++) sample(t0.add(Duration(seconds: i)), 5, 40, HandState.rest)]);
    await db.startSession(at: t0, activity: HandState.rest, simulated: false);
    final done = await db.startSession(at: t0, activity: HandState.rest, simulated: false);
    await db.finishSession(done, at: t0.add(const Duration(minutes: 1)));

    await db.closeUnfinished();
    final sessions = {for (final s in await db.sessions(simulated: false)) s.id: s};
    expect(sessions.keys.toSet(), {cut, done});
    expect(sessions[cut]!.duration, const Duration(seconds: 19));
    expect(sessions[cut]!.avgIndex, 40);
    expect(sessions[done]!.duration, const Duration(minutes: 1));
    expect(await db.raw.query('sessions', where: 'ended_at IS NULL'), isEmpty);
  });

  test('ștergerea unei sesiuni șterge și eșantioanele', () async {
    final t0 = DateTime(2026, 11, 19, 9);
    final id = await db.startSession(at: t0, activity: HandState.rest, simulated: false);
    await db.addSamples(id, [sample(t0, 4, 40, HandState.rest)]);
    await db.deleteSession(id);
    expect(await db.samples(id), isEmpty);
  });

  test('întrebările pentru medic sunt ale contului și se șterg odată cu el', () async {
    final at = DateTime(2026, 12, 20, 9);
    db.userId = 'ana';
    final first = await db.saveDoctorQuestion(DoctorQuestion(text: 'Pot să beau cafea?', createdAt: at));
    await db.saveDoctorQuestion(first.answer(at));
    db.userId = 'ion';
    final other = await db.saveDoctorQuestion(DoctorQuestion(text: 'Pot să conduc?', createdAt: at));
    await db.deleteDoctorQuestion(first.id!); // întrebarea altui cont nu se atinge

    expect((await db.doctorQuestions(userId: 'ana')).single.answered, isTrue);
    await db.deleteUserData('ana');
    expect(await db.doctorQuestions(userId: 'ana'), isEmpty);
    expect((await db.doctorQuestions()).single.id, other.id);
  });

  /// Baza, cum era înainte de versiunea 6.
  Future<void> asVersion5(AppDatabase db) async {
    await db.raw.execute('ALTER TABLE sessions DROP COLUMN from_account');
    await db.raw.execute('ALTER TABLE medications DROP COLUMN uploaded');
    await db.raw.execute('DROP TABLE sync_state');
    await db.raw.execute('PRAGMA user_version = 5');
  }

  test('o bază din versiunea trecută primește întrebările și își păstrează datele', () async {
    final folder = Directory.systemTemp.createTempSync('manusa_db');
    addTearDown(() => folder.deleteSync(recursive: true));
    final path = '${folder.path}/vechi.db';
    final old = await AppDatabase.open(path, factory: databaseFactoryFfi);
    final id = await old.startSession(at: DateTime(2026, 12, 1), activity: HandState.rest, simulated: false);
    await old.finishSession(id, at: DateTime(2026, 12, 1, 0, 5));
    await asVersion5(old);
    await old.raw.execute('DROP TABLE doctor_questions');
    await old.raw.execute('PRAGMA user_version = 4');
    await old.close();

    final now = await AppDatabase.open(path, factory: databaseFactoryFfi);
    addTearDown(now.close);
    expect((await now.sessions(simulated: false)).single.id, id);
    expect(await now.doctorQuestions(), isEmpty);
    await now.saveDoctorQuestion(DoctorQuestion(text: 'Întrebare', createdAt: DateTime(2026, 12, 20)));
    expect(await now.doctorQuestions(), hasLength(1));
  });

  test('tapping-ul pe ecran făcut într-un cont adevărat nu mai e trecut la simulate', () async {
    final folder = Directory.systemTemp.createTempSync('manusa_db');
    addTearDown(() => folder.deleteSync(recursive: true));
    final path = '${folder.path}/vechi.db';
    final t0 = DateTime(2026, 12, 1);
    final old = await AppDatabase.open(path, factory: databaseFactoryFfi);
    Future<int> test(TestKind kind, String user) async {
      final id = await old.startSession(at: t0, activity: kind.state, simulated: true, kind: SessionKind.test, userId: user);
      await old.addTestResult(id, TestResultRecord(test: kind.id, startedAt: t0, endedAt: t0, value: 4));
      // Ce trimitea mănușa simulată în timpul testului.
      await old.addSamples(id, [
        SampleRecord(at: t0, frequency: 5, rms: 1, index: 27, state: HandState.action, fingers: const [10, 20, null, null, null]),
      ]);
      await old.finishSession(id, at: t0);
      return id;
    }

    final screen = await test(TestKind.tappingScreen, 'u-ana');
    final glove = await test(TestKind.tappingGlove, 'u-ana');
    final demo = await test(TestKind.tappingScreen, AppDatabase.localPatient);
    await old.raw.execute('UPDATE sessions SET dirty = 0');
    await old.raw.execute('UPDATE test_results SET dirty = 0');
    await asVersion5(old);
    await old.close();

    final now = await AppDatabase.open(path, factory: databaseFactoryFfi);
    addTearDown(now.close);
    final sessions = {for (final row in await now.raw.query('sessions')) row['id']: row};
    expect(
      [
        for (final id in [screen, glove, demo]) sessions[id]!['simulated'],
      ],
      [0, 1, 1],
    );
    expect(sessions[screen]!['dirty'], greaterThan(0), reason: 'urcă din nou în cont, cu eticheta bună');
    expect(
      [
        for (final id in [screen, glove, demo]) sessions[id]!['avg_index'],
      ],
      [0, 27, 27],
    );
    expect({for (final row in await now.raw.query('samples')) row['session_id']}, {glove, demo});
    expect((await now.raw.query('test_results', where: 'dirty > 0')).single['session_id'], screen);
  });

  test('numerele din cod sunt aceleași și în browser, unde deplasarea pe biți are doar 32', () {
    final wrong = [
      for (final file in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart')))
        for (final shift in RegExp(r'<<\s*(\d+)').allMatches(file.readAsStringSync()))
          if (int.parse(shift[1]!) > 30) '${file.path}: ${shift[0]}',
    ];
    expect(wrong, isEmpty);
  });
}
