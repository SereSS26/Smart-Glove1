import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:manusa_app/core/contract.dart';
import 'package:manusa_app/core/tests.dart';
import 'package:manusa_app/data/db/app_database.dart';
import 'package:manusa_app/data/db/models.dart';
import 'package:manusa_app/data/medication_repository.dart';
import 'package:manusa_app/data/medications.dart';
import 'package:manusa_app/data/motor_state.dart';
import 'package:manusa_app/data/safety_event.dart';
import 'package:manusa_app/data/sync/sync_service.dart';
import 'package:manusa_app/state/providers.dart';
import 'package:manusa_app/state/reminder_providers.dart';
import 'package:manusa_app/state/sync_providers.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'helpers.dart';

/// Același cont pe două telefoane: unul nou primește tot istoricul, iar ce se schimbă pe unul ajunge și pe celălalt.
const _me = 'aaaaaaaa-0000-0000-0000-00000000000a';

/// Un telefon cu baza lui.
class _Phone {
  _Phone(this.db, FakeRemoteStore remote, {String user = _me})
    : sync = SyncService(db.raw, remote, userId: user),
      meds = MedicationRepository(db.raw, userId: user) {
    db.userId = user;
  }

  final AppDatabase db;
  final SyncService sync;
  final MedicationRepository meds;

  /// Cât aduce o deschidere a aplicației cu internet.
  Future<int> open() async => (await sync.push()).medicationsHere + await sync.pull();

  Future<Medication> only() async => (await meds.medications()).single;
}

void main() {
  late FakeRemoteStore remote;
  late _Phone old, fresh;

  setUpAll(sqfliteFfiInit);
  setUp(() async {
    remote = FakeRemoteStore();
    final folder = Directory.systemTemp.createTempSync('manusa_telefoane');
    Future<_Phone> phone(String name) async {
      final db = await AppDatabase.open('${folder.path}/$name.db', factory: databaseFactoryFfi);
      addTearDown(db.close);
      return _Phone(db, remote);
    }

    addTearDown(() => folder.deleteSync(recursive: true));
    old = await phone('vechi');
    fresh = await phone('nou');
  });

  final t0 = DateTime(2026, 11, 20, 9), day = DateTime(2026, 11, 20), nextDay = DateTime(2026, 11, 21);

  /// O sesiune cu [seconds] eșantioane: primul minut are indicele 20, restul 60.
  Future<int> record(_Phone phone, DateTime from, {int seconds = 90}) async {
    final id = await phone.db.startSession(at: from, activity: HandState.rest, simulated: false, kind: SessionKind.test);
    await phone.db.addSamples(id, [
      for (var i = 0; i < seconds; i++)
        SampleRecord(
          at: from.add(Duration(seconds: i)),
          frequency: i < 60 ? 0 : 5,
          rms: 1,
          index: from.second + i < 60 ? 20 : 60,
          state: HandState.rest,
          fingers: const [10, 20, null, null, null],
        ),
    ]);
    await phone.db.addTestResult(
      id,
      TestResultRecord(
        test: TestKind.rest.id,
        startedAt: from,
        endedAt: from.add(Duration(seconds: seconds)),
        value: 33.5,
        metrics: const {'rms': 0.4},
        trace: const [1, 2.5],
      ),
    );
    await phone.db.finishSession(id, at: from.add(Duration(seconds: seconds)));
    return id;
  }

  test('un telefon nou primește tot ce e în cont, cu aceleași cifre, și nu mai trimite nimic înapoi', () async {
    await record(old, t0);
    final late_ = await record(old, t0.add(const Duration(hours: 1, seconds: 40)), seconds: 150);
    await old.db.setNote(late_, 'după cafea');
    final med = await old.meds.save(
      Medication(
        name: 'Madopar',
        strength: '250 mg',
        form: MedForm.capsule,
        dose: .5,
        times: const ['08:00', '20:00'],
        stock: 39.5,
        packSize: 100,
        note: 'după masă',
        createdAt: t0,
      ),
    );
    await old.meds.markTaken(med.id!, DateTime(2026, 11, 20, 20), at: DateTime(2026, 11, 20, 20, 7));
    await old.db.addMotorState(MotorStateEntry(at: t0, kind: MotorStateKind.off));
    await old.db.addSafetyEvent(SafetyEvent(at: t0, outcome: SafetyOutcome.ok), simulated: false);
    await old.sync.push();

    expect(await fresh.open(), 6, reason: 'medicamentul, doza, două sesiuni, o stare și un impact');

    List<Object?> session(SessionRecord s) => [
      s.startedAt,
      s.endedAt,
      s.note,
      s.test,
      s.avgIndex,
      s.maxIndex,
      s.avgFrequency,
      s.alertCount,
    ];
    final mine = await old.db.sessions(simulated: false), theirs = await fresh.db.sessions(simulated: false);
    expect(theirs.map(session), mine.map(session));

    // Aceeași medie a zilei: un minut adus din cont cântărește cât secundele lui.
    Future<(int, double)> mean(_Phone p) async {
      final samples = await p.db.samplesBetween(day, nextDay, simulated: false);
      return (samples.length, samples.map((s) => s.index).reduce((a, b) => a + b) / samples.length);
    }

    expect(await mean(fresh), await mean(old));
    expect((await fresh.db.samples(theirs.first.id)).map((s) => (s.at, s.index)), [
      (theirs.first.startedAt, 20),
      for (final minute in [1, 2, 3]) (DateTime(2026, 11, 20, 10, minute), 60),
    ]);

    final result = (await fresh.db.testResults(theirs.last.id)).single;
    expect(
      [result.test, result.value, result.metrics, result.trace],
      [
        'rest',
        33.5,
        {'rms': 0.4},
        [1, 2.5],
      ],
    );

    Map<String, Object?> medicine(Medication m) => {...m.toRow(), 'createdAt': m.createdAt};
    expect(medicine(await fresh.only()), medicine(await old.only()));
    final dose = (await fresh.meds.intakesBetween(day, nextDay)).single;
    expect((dose.status, dose.at), (IntakeStatus.taken, DateTime(2026, 11, 20, 20, 7)));
    expect((await fresh.db.motorStates()).single.kind, MotorStateKind.off);
    expect((await fresh.db.safetyEvents(simulated: false)).single.outcome, SafetyOutcome.ok);

    expect(await fresh.sync.pending(), 0);
    final sent = remote.upserts;
    expect(await fresh.open(), 0, reason: 'a doua oară nu mai e nimic nou și nu se dublează nimic');
    expect(remote.upserts, sent);
  });

  test('prima dată se aduce tot, apoi doar ultimele 30 de zile', () async {
    await fresh.open();
    expect(remote.fetched.where((f) => f.$2 != null), isEmpty);
    remote.fetched.clear();
    await fresh.open();
    final since = {for (final (table, at) in remote.fetched) table: at};
    expect(since.keys, containsAll(['medications', 'intakes', 'sessions', 'motor_states', 'safety_events']));
    expect(since['medications'], isNull, reason: 'lista de medicamente se ține mereu întreagă');
    expect(DateTime.now().difference(since['sessions']!).inDays, 30);
  });

  test('ce se schimbă pe un telefon ajunge și pe celălalt, iar ce n-a urcat încă nu se pierde', () async {
    final today = dayOf(DateTime.now()), yesterday = DateTime(today.year, today.month, today.day - 1);
    final med = await old.meds.save(Medication(name: 'Madopar', times: const ['08:00'], stock: 30, createdAt: yesterday));
    await old.open();
    await fresh.open();

    // Pe cel vechi se schimbă orele; pe cel nou se ia doza de la ora nouă.
    await old.meds.save(med.copyWith(times: ['09:00']), now: atTime(today, '07:00'));
    await old.open();
    expect(await fresh.open(), 2, reason: 'orele și doza de ieri, rămasă nebifată');
    expect((await fresh.only()).times, ['09:00']);
    final at = atTime(today, '09:00');
    Future<List<IntakeStatus>> doses(_Phone p) async => [
      for (final i in await p.meds.intakesBetween(today, today.add(const Duration(hours: 23)))) i.status,
    ];
    await fresh.meds.markTaken((await fresh.only()).id!, at);
    await old.open();
    expect(await doses(old), isEmpty, reason: 'doza nu a urcat încă');
    await fresh.open();
    await old.open();
    expect(await doses(old), [IntakeStatus.taken]);
    expect((await old.only()).stock, 29);

    // O schimbare nesalvată încă în cont rămâne, chiar dacă pe server e altceva.
    await fresh.meds.addStock((await fresh.only()).id!, 100);
    remote.failOn = 'medications';
    await expectLater(fresh.open(), throwsA(isA<SocketException>()));
    expect((await fresh.only()).stock, 129);
    remote.failOn = null;
    await fresh.open();
    await old.open();
    expect((await old.only()).stock, 129);
  });

  test('un medicament șters pe un telefon nu mai apare și nu se întoarce, chiar dacă pe celălalt i s-a bifat o doză', () async {
    final med = await old.meds.save(Medication(name: 'Madopar', times: const ['08:00'], stock: 30, createdAt: t0));
    await old.open();
    await fresh.open();
    await fresh.meds.markTaken((await fresh.only()).id!, DateTime(2026, 11, 21, 8));
    await fresh.meds.skip((await fresh.only()).id!, DateTime(2026, 11, 22, 8));

    await old.meds.delete(med.id!);
    await old.open();
    expect(remote.rows('medications'), isEmpty);
    await fresh.open();
    expect(await fresh.meds.medications(), isEmpty);
    expect([...remote.rows('medications'), ...remote.rows('intakes')], isEmpty);
    expect(await fresh.sync.pending(), 0);
    await old.open();
    expect(await old.meds.medications(activeOnly: false), isEmpty);
  });

  test('un medicament nou urcă și când lista din cont e goală', () async {
    await fresh.meds.save(Medication(name: 'Madopar', times: const ['08:00'], createdAt: t0));
    await fresh.open();
    await old.open();
    expect((await old.only()).name, 'Madopar');
  });

  test('ce s-a șters aici nu vine înapoi cât timp ștergerea n-a ajuns în cont', () async {
    final id = await record(old, t0);
    final med = await old.meds.save(Medication(name: 'Madopar', times: const ['08:00'], createdAt: t0));
    await old.meds.markTaken(med.id!, DateTime(2026, 11, 21, 8));
    await old.open();
    await old.meds.undo(med.id!, DateTime(2026, 11, 21, 8));
    await old.db.deleteSession(id);
    await old.sync.pull();
    expect(await old.db.sessions(simulated: false), isEmpty);
    expect(await old.meds.intakesBetween(day, day.add(const Duration(days: 9))), isEmpty);
  });

  test('nota scrisă la o sesiune adusă din cont urcă, iar mediile ei pe minut rămân cele măsurate', () async {
    await record(old, t0);
    await old.sync.push();
    // Vârful minutului e doar pe server și pe telefonul care a măsurat.
    for (final row in remote.rows('minute_samples')) {
      row['idx_max'] = 77;
    }
    await fresh.open();
    final session = (await fresh.db.sessions(simulated: false)).single;
    await fresh.db.setNote(session.id, 'scrisă pe telefonul nou');
    await fresh.sync.push();
    expect(remote.rows('sessions').single['note'], 'scrisă pe telefonul nou');
    expect(remote.rows('minute_samples').map((r) => r['idx_max']), [77, 77]);
  });

  test('ce a trimis mănușa simulată în timpul unui test adevărat nu devine o măsurătoare pe telefonul nou', () async {
    await record(old, t0);
    await old.sync.push();
    for (final row in remote.rows('minute_samples')) {
      row['simulated'] = true;
    }
    await fresh.open();
    expect((await fresh.db.sessions(simulated: false)).single.simulated, isFalse);
    expect(await fresh.db.samplesBetween(day, nextDay, simulated: false), isEmpty);
  });

  test('pragul de alertă ține de cont: nu se pierde pe un telefon nou, iar ultima schimbare ajunge pe toate', () async {
    remote.threshold = 75;
    expect(await fresh.sync.syncThreshold(60), 75, reason: 'pragul implicit al telefonului nou nu îl strică pe cel ales');
    expect(remote.threshold, 75);
    expect(await old.sync.syncThreshold(75), 75);

    expect(await fresh.sync.syncThreshold(50), 50, reason: 'schimbat aici');
    expect(remote.threshold, 50);
    expect(await old.sync.syncThreshold(75), 50, reason: 'schimbat pe alt telefon');
    expect(await old.sync.syncThreshold(50), 50);
  });

  test('după ieșirea din cont nu se mai aduce nimic', () async {
    await record(old, t0);
    final med = await old.meds.save(Medication(name: 'Madopar', times: const ['08:00'], createdAt: t0));
    await old.meds.markTaken(med.id!, DateTime(2026, 11, 20, 8));
    await old.open();
    await fresh.sync.push();
    var left = false;
    remote.during = (what) async => left = true;
    expect(await fresh.sync.pull(stop: () => left), 0);
    expect(await fresh.db.sessions(simulated: false), isEmpty);
    expect(await fresh.meds.intakesBetween(day, nextDay), isEmpty);
    // La următoarea intrare în cont vine tot, de la început.
    remote.during = null;
    expect(await fresh.open(), 2);
  });

  group('aplicația', () {
    setUpAll(loadFonts);

    ProviderContainer container(WidgetTester tester) => ProviderScope.containerOf(tester.element(find.byType(Navigator).first));

    /// Omul are deja în cont un medicament, un test al vocii de azi și un prag ales de el.
    Future<void> usedBefore(WidgetTester tester) async {
      remote.threshold = 75;
      await tester.runAsync(() async {
        final phone = _Phone(old.db, remote, user: FakeAuth.patient.id), now = DateTime.now();
        await phone.meds.save(
          Medication(name: 'Madopar', times: const ['00:01', '23:58'], stock: 30, createdAt: now.subtract(const Duration(days: 3))),
        );
        final id = await phone.db.startSession(at: now, activity: HandState.rest, simulated: false, kind: SessionKind.test);
        await phone.db.addTestResult(id, TestResultRecord(test: TestKind.voice.id, startedAt: now, endedAt: now, value: 22));
        await phone.db.finishSession(id, at: now);
        await phone.sync.push();
      });
    }

    /// Baza lucrează în timp real: se așteaptă până se termină sincronizarea pornită.
    Future<SyncStatus> synced(WidgetTester tester) async {
      await settle(tester, times: 2);
      for (var i = 0; i < 40 && container(tester).read(syncProvider).running; i++) {
        await settle(tester, times: 2);
      }
      await settle(tester);
      return container(tester).read(syncProvider);
    }

    Future<SyncStatus> signedIn(WidgetTester tester, {bool onboarded = true}) async {
      await pumpApp(
        tester,
        prefs: {'onboardingDone': onboarded},
        auth: FakeAuth(current: FakeAuth.patient),
        overrides: [remoteStoreProvider.overrideWithValue(remote), bleProvider.overrideWithValue(FakeBle())],
      );
      return synced(tester);
    }

    testWidgets('pe un telefon nou apar singure medicamentele, testele și pragul, iar ce faci aici urcă', (tester) async {
      await usedBefore(tester);
      final status = await signedIn(tester), app = container(tester);
      expect((status.running, status.error, status.pending), (false, null, 0));
      expect(app.read(settingsProvider).alertThreshold, 75);
      expect(app.read(historyProvider).value!.single.test, TestKind.voice);
      expect(find.textContaining('Madopar'), findsWidgets, reason: 'următoarea doză, în Rezumat');

      final meds = (await tester.runAsync(() => app.read(medicationRepositoryProvider).medications()))!;
      unawaited(app.read(remindersActionsProvider).markTaken(meds.single, atTime(DateTime.now(), '00:01')));
      await settle(tester);
      await tester.pump(const Duration(seconds: 5));
      await synced(tester);
      expect(remote.rows('intakes').single['status'], 'taken');
      expect(remote.rows('medications').single['stock'], 29);

      // Pragul schimbat aici urcă și el.
      app.read(settingsProvider.notifier).update((s) => s.copyWith(alertThreshold: 50));
      await tester.pump(const Duration(seconds: 5));
      await synced(tester);
      expect(remote.threshold, 50);
    });

    testWidgets('la primii pași de pe telefonul nou, medicamentele din cont sunt deja trecute', (tester) async {
      await usedBefore(tester);
      await signedIn(tester, onboarded: false);
      await tapText(tester, 'Începem');
      for (var i = 0; i < 3 && find.text('Adaugă un medicament').evaluate().isEmpty; i++) {
        await tapText(tester, find.text('Mai târziu').evaluate().isEmpty ? 'Continuă' : 'Mai târziu');
      }
      expect(find.text('Madopar · 00:01, 23:58'), findsOneWidget);
      expect(find.text('Continuă'), findsOneWidget, reason: 'pasul e deja făcut');
    });

    testWidgets('fără internet la prima deschidere, datele vin când revine', (tester) async {
      await usedBefore(tester);
      remote.failOn = 'sessions';
      expect((await signedIn(tester)).error, isNotNull);
      final app = container(tester);
      expect(app.read(historyProvider).value, isEmpty);
      expect(find.textContaining('Madopar'), findsWidgets, reason: 'ce a ajuns deja se vede');

      remote.failOn = null;
      unawaited(app.read(syncProvider.notifier).syncNow());
      expect((await synced(tester)).error, isNull);
      expect(app.read(historyProvider).value, hasLength(1));
    });
  });
}
