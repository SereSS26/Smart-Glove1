import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:manusa_app/app.dart';
import 'package:manusa_app/core/contract.dart';
import 'package:manusa_app/core/tests.dart';
import 'package:manusa_app/data/db/app_database.dart';
import 'package:manusa_app/data/db/models.dart';
import 'package:manusa_app/data/demo_seed.dart';
import 'package:manusa_app/data/medication_repository.dart';
import 'package:manusa_app/data/medications.dart';
import 'package:manusa_app/features/settings/settings_screen.dart';
import 'package:manusa_app/features/summary/summary_data.dart';
import 'package:manusa_app/features/summary/topic_bar.dart';
import 'package:manusa_app/services/voice/voice_measures.dart';
import 'package:manusa_app/ui/ui.dart';

import 'helpers.dart';

/// Rezumatul (ce spune sus, cartonașele, paginile lor) și fila Explorează.
void main() {
  setUpAll(loadFonts);

  group('ce spune Rezumatul sus', () {
    final day = DateTime(2026, 12, 28);
    final madopar = Medication(
      id: 1,
      name: 'Madopar',
      strength: '250 mg',
      times: const ['08:00', '14:00', '21:00'],
      createdAt: day.subtract(const Duration(days: 30)),
    );
    List<PlanEntry> planAt(int hour, [int minute = 0]) => dayPlan(
      meds: [madopar],
      reminders: const [],
      intakes: const [],
      testDone: false,
      day: day,
      now: DateTime(day.year, day.month, day.day, hour, minute),
    );

    test('doza de acum vine înaintea celor nebifate', () {
      final finding = dosesToDo(planAt(14, 5))!;
      expect(finding.title, 'E ora dozei');
      expect(finding.text, startsWith('Madopar 250 mg, la 14:00.'));
    });

    test('dozele nebifate, una sau mai multe; înainte de prima, nimic', () {
      expect(dosesToDo(planAt(7)), isNull);
      expect(dosesToDo(planAt(12))!.title, 'O doză nebifată');
      final two = dosesToDo(planAt(20))!;
      expect(two.title, '2 doze nebifate');
      expect(two.text, startsWith('La 08:00, 14:00.'));
    });

    test('fără mănușă, vorbește ultimul test făcut cu telefonul', () {
      TestResultRecord result(TestKind kind, int day, double value) => TestResultRecord(
        test: kind.id,
        startedAt: DateTime(2026, 11, day),
        endedAt: DateTime(2026, 11, day),
        value: value,
        metrics: kind.isVoice ? const {'index_version': voiceIndexVersion} : const {},
      );
      expect(phoneTestFinding((voice: [], tapping: [])), isNull);
      final first = phoneTestFinding((voice: [], tapping: [result(TestKind.tappingScreen, 3, 8.14)]))!;
      expect(first.title, 'Primul tău test');
      expect(first.text, 'Viteza de tapping este 8,1 atingeri/s. Testele următoare arată dacă se schimbă.');
      final later = phoneTestFinding((
        voice: [result(TestKind.voice, 5, 22), result(TestKind.voice, 1, 24)],
        tapping: [result(TestKind.tappingScreen, 3, 8.14)],
      ))!;
      expect(later.title, 'Ultimul test');
      expect(later.text, 'Indicele vocal este 22 (obișnuit), ca de obicei pentru tine (media recentă: 24).');
    });

    test('săptămâna se compară cu cea trecută; sub 5 % nu e o schimbare', () {
      expect(weekFinding(week: null, delta: null).title, 'Începe cu un test');
      expect(weekFinding(week: 40, delta: null).title, 'Prima ta săptămână');
      for (final (delta, title) in [
        (-5, 'O săptămână mai bună'),
        (-4, 'Totul e ca de obicei'),
        (4, 'Totul e ca de obicei'),
        (5, 'O săptămână mai grea'),
      ]) {
        expect(weekFinding(week: 40, delta: delta).title, title, reason: '$delta %');
      }
    });
  });

  Future<AppDatabase> demo(WidgetTester tester) async => (await tester.runAsync(() async {
    final db = await openTestDatabase();
    await fillDemoHistory(db, days: 20);
    return db;
  }))!;

  Finder topic(String name) => find.descendant(of: find.byType(TopicBar), matching: find.text(name));

  testWidgets('media săptămânii e aceeași în Rezumat și în Istoric, iar cifra duce acolo', (tester) async {
    await pumpApp(tester, prefs: {'authUserId': 'p-ion'}, database: await demo(tester));
    final week = tester.widget<CardFact>(find.byWidgetPredicate((w) => w is CardFact && w.name == 'Săptămâna asta')).value;
    await tester.tap(topic('Tremor'));
    await settle(tester);
    final metric = find.byWidgetPredicate((w) => w is Metric && w.title == 'Săptămâna asta');
    expect(tester.widget<Metric>(metric).value, week);
    await tester.ensureVisible(metric);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(metric);
    await settle(tester, times: 12);
    expect(find.text('Media săptămânii'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Indice de tremor $week din 100')), findsOneWidget);
  });

  testWidgets('cartonașele de sus schimbă pagina; fila Rezumat, apăsată din nou, se întoarce la toate', (tester) async {
    await pumpApp(tester, prefs: {'authUserId': 'p-ion'}, database: await demo(tester));
    expect(find.byType(SummaryCard), findsNWidgets(4));
    for (final (name, title) in [
      ('Voce', 'Despre tremorul vocii'),
      ('Tapping', 'Despre tapping'),
      ('Tremor', 'Despre indicele de tremor'),
    ]) {
      await tester.ensureVisible(topic(name));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(topic(name));
      await settle(tester);
      expect(find.text(title, skipOffstage: false), findsOneWidget, reason: name);
      expect(find.byType(SummaryCard), findsNothing);
      // Cartonașul ales trece întreg pe ecran.
      final chip = tester.getRect(find.ancestor(of: topic(name), matching: find.byType(TopicChip)));
      expect(chip.left >= 0 && chip.right <= 411, isTrue, reason: '$name: $chip');
    }
    await tester.tap(find.byKey(const ValueKey('fila ${Tabs.summary}')));
    await settle(tester);
    expect(find.byType(SummaryCard), findsNWidgets(4));
  });

  testWidgets('într-un cont adevărat fără mănușă, tremorul inventat spune peste tot că e simulat', (tester) async {
    for (final (prefs, auth, invented) in [
      (const <String, Object>{}, FakeAuth(current: FakeAuth.patient), true),
      (const {'authUserId': 'p-ion'}, null, false),
    ]) {
      await pumpApp(tester, prefs: prefs, auth: auth, database: await tester.runAsync(openTestDatabase));
      final chip = find.ancestor(of: find.text('Tremor').hitTestable(), matching: find.byType(TopicChip));
      expect(find.descendant(of: chip, matching: find.textContaining('· simulat')), invented ? findsOneWidget : findsNothing);
      await tester.tap(chip);
      await settle(tester);
      expect(find.textContaining('Date simulate · '), invented ? findsOneWidget : findsNothing);
    }
  });

  testWidgets('o înregistrare cu mănușa simulată nu devine media unui om adevărat', (tester) async {
    final db = (await tester.runAsync(openTestDatabase))!..userId = FakeAuth.patient.id;
    final start = DateTime.now().subtract(const Duration(minutes: 2));
    await tester.runAsync(() async {
      final id = await db.startSession(at: start, activity: HandState.rest, simulated: true);
      await db.addSamples(id, [
        SampleRecord(at: start, frequency: 5, rms: 1, index: 23, state: HandState.rest, fingers: const [10, 20]),
      ]);
      await db.finishSession(id, at: start.add(const Duration(minutes: 1)));
    });
    await pumpApp(
      tester,
      database: db,
      auth: FakeAuth(current: FakeAuth.patient),
    );
    expect(find.textContaining('Media tremorului'), findsNothing);
    expect(find.text('Începe cu un test'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('fila 2')));
    await settle(tester);
    expect(find.textContaining('din 100 · simulat', findRichText: true), findsOneWidget);
  });

  testWidgets('doza de acum se bifează din Rezumat și se poate anula', (tester) async {
    final now = DateTime.now();
    final db = (await tester.runAsync(() async {
      final db = await openTestDatabase();
      await MedicationRepository(
        db.raw,
      ).save(Medication(name: 'Madopar', times: [hm(now.hour, now.minute)], stock: 30, createdAt: now.subtract(const Duration(days: 2))));
      return db;
    }))!;
    Future<double> stock() async => (await tester.runAsync(() => MedicationRepository(db.raw).medications()))!.single.stock;
    await pumpApp(tester, prefs: {'authUserId': 'p-ion'}, database: db);
    expect(find.text('E ora dozei'), findsOneWidget);
    await tapText(tester, 'Am luat');
    expect(find.text('Am luat'), findsNothing);
    expect(find.text('Luate: 1 din 1'), findsOneWidget);
    expect(await stock(), 29);
    await tester.tap(find.text('Anulează'));
    await settle(tester);
    expect(find.text('E ora dozei'), findsOneWidget);
    expect(await stock(), 30);
  });

  testWidgets('tapping-ul cu mănușa și cel pe ecran nu se amestecă; rămâne felul făcut ultima dată', (tester) async {
    final now = DateTime.now();
    final db = (await tester.runAsync(() async {
      final db = await openTestDatabase();
      for (final (kind, daysAgo, rate) in [
        (TestKind.tappingGlove, 3, 2.0),
        (TestKind.tappingScreen, 2, 4.8),
        (TestKind.tappingGlove, 1, 3.0),
      ]) {
        final at = now.subtract(Duration(days: daysAgo));
        final id = await db.startSession(at: at, activity: HandState.action, simulated: true, kind: SessionKind.test);
        await db.addTestResult(
          id,
          TestResultRecord(
            test: kind.id,
            startedAt: at,
            endedAt: at.add(const Duration(seconds: 15)),
            value: rate,
            metrics: const {'taps': 40},
          ),
        );
        await db.finishSession(id, at: at.add(const Duration(seconds: 15)));
      }
      return db;
    }))!;
    await pumpApp(tester, prefs: {'authUserId': 'p-ion'}, database: db);
    final container = ProviderScope.containerOf(tester.element(find.byType(AppTabBar)));
    final tapping = container.read(recentTestsProvider).value!.tapping;
    expect([for (final r in tapping) r.value], [3.0, 2.0]);
    expect(earlierAverage(tapping), 2.0);
  });

  group('Explorează', () {
    Future<void> open(WidgetTester tester) async {
      await pumpApp(tester, prefs: {'authUserId': 'p-ion'}, database: await demo(tester));
      await tester.tap(find.byKey(const ValueKey('fila ${Tabs.browse}')));
      await settle(tester);
    }

    testWidgets('căutarea găsește locurile și scrise fără diacritice; golită, arată din nou categoriile', (tester) async {
      await open(tester);
      expect(find.text('Notează rapid'), findsOneWidget);
      for (final (typed, found) in [('manusa', 'Mănușa'), ('SPIRALA', 'Spirală'), ('cod med', 'Codul pentru medic'), ('tema', 'Temă')]) {
        await tester.enterText(find.byType(TextField), typed);
        await tester.pump();
        expect(find.widgetWithText(NavRow, found), findsOneWidget, reason: typed);
        expect(find.text('Notează rapid'), findsNothing);
      }
      await tester.enterText(find.byType(TextField), 'xyz');
      await tester.pump();
      expect(find.text('Nu am găsit „xyz”.'), findsOneWidget);
      await tester.tap(find.byTooltip('Șterge textul'));
      await tester.pump();
      expect(find.text('Notează rapid'), findsOneWidget);
    });

    testWidgets('cercul cu inițiale deschide Setările; înapoi, fila e la fel', (tester) async {
      await open(tester);
      await openSettings(tester);
      expect(find.byType(SettingsScreen), findsOneWidget);
      await tester.tap(find.byTooltip('Înapoi'));
      await settle(tester);
      expect(find.text('Notează rapid'), findsOneWidget);
    });
  });
}
