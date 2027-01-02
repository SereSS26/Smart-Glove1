import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:manusa_app/app.dart';
import 'package:manusa_app/core/contract.dart';
import 'package:manusa_app/core/format.dart';
import 'package:manusa_app/core/tests.dart';
import 'package:manusa_app/data/db/app_database.dart';
import 'package:manusa_app/data/db/models.dart';
import 'package:manusa_app/data/demo_seed.dart';
import 'package:manusa_app/features/history/history_screen.dart';
import 'package:manusa_app/services/history_stats.dart';
import 'package:manusa_app/state/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'helpers.dart';

SampleRecord _s(DateTime at, int index) => SampleRecord(
  at: at,
  frequency: 4.8,
  rms: index * 0.3,
  index: index,
  state: HandState.rest,
  fingers: const [null, null, null, null, null],
);

void main() {
  sqfliteFfiInit();
  setUpAll(() => initializeDateFormatting('ro'));
  final now = DateTime(2026, 11, 21, 15, 30); // sâmbătă

  group('perioadele', () {
    test('săptămâna începe lunea, luna e luna calendaristică', () {
      final w = rangeFor(Period.week, 0, now);
      expect(w.start, DateTime(2026, 11, 16));
      expect(w.end, DateTime(2026, 11, 23));
      expect(w.label, '16 – 22 noiembrie');
      expect(rangeFor(Period.week, 1, now).label, '9 – 15 noiembrie');
      final m = rangeFor(Period.month, 0, now);
      expect(m.days, 30);
      expect(m.label, 'Noiembrie 2026');
      expect(rangeFor(Period.month, 1, now).label, 'Octombrie 2026');
      expect(rangeFor(Period.day, 0, now).label, 'Azi · 21 noiembrie');
      expect(rangeFor(Period.day, 1, now).label, 'Ieri · 20 noiembrie');
    });

    test('procentul față de perioada trecută și timpul peste prag', () {
      final range = rangeFor(Period.week, 0, now);
      final samples = [for (var i = 0; i < 100; i++) _s(DateTime(2026, 11, 17, 9, 0, i), i < 20 ? 70 : 40)];
      final previous = [for (var i = 0; i < 100; i++) _s(DateTime(2026, 11, 10, 9, 0, i), 55)];
      final st = computeStats(
        period: Period.week,
        range: range,
        samples: samples,
        previous: previous,
        sessions: const [],
        threshold: 60,
        now: now,
      );
      expect(st.mean, closeTo(46, 0.01));
      expect(st.deltaPercent, -16); // (46 − 55) / 55
      expect(st.overThreshold, closeTo(20, 0.01));
      expect(st.peak, 70);
      expect(st.bars, hasLength(7));
      expect(st.bars[1].value, closeTo(46, 0.01)); // marți
      expect(st.bars[5].highlight, isTrue); // sâmbătă = azi
    });

    test('calendarul lunii: noiembrie 2026 începe duminică', () {
      final range = rangeFor(Period.month, 0, now);
      final st = computeStats(
        period: Period.month,
        range: range,
        samples: [_s(DateTime(2026, 11, 3, 10), 30)],
        previous: const [],
        sessions: const [],
        threshold: 60,
        now: now,
      );
      expect(st.leadingBlanks, 6);
      expect(st.cells, hasLength(30));
      expect(st.cells[2].value, 30);
      expect(st.cells[20].today, isTrue);
      expect(st.cells[25].future, isTrue);
      expect(st.deltaPercent, isNull);
    });

    test('graficul zilei începe la 6, iar după o măsurătoare sau o doză de noapte, la ora ei', () {
      List<StatBar> bars(List<SampleRecord> samples, [Set<int> doses = const {}]) => computeStats(
        period: Period.day,
        range: rangeFor(Period.day, 0, now),
        samples: samples,
        previous: const [],
        sessions: const [],
        threshold: 60,
        now: now,
        doseHours: doses,
      ).bars;
      expect(bars([_s(DateTime(2026, 11, 21, 9), 40)]), hasLength(18));
      final night = bars([_s(DateTime(2026, 11, 21, 0, 20), 30), _s(DateTime(2026, 11, 21, 9), 40)]);
      expect(night, hasLength(24));
      expect((night.first.detail, night.first.value), ('0:00', 30));
      final dose = bars([_s(DateTime(2026, 11, 21, 9), 40)], {5});
      expect((dose.first.detail, dose.first.dose), ('5:00', true));
    });

    test('dimineața față de seară', () {
      final s = [
        for (var i = 0; i < 10; i++) _s(DateTime(2026, 11, 20, 9, i), 40),
        for (var i = 0; i < 10; i++) _s(DateTime(2026, 11, 20, 20, i), 50),
      ];
      expect(morningEveningInsight(s)?.text, 'Seara, tremorul e cu 25 % mai mare decât dimineața.');
    });
  });

  test('tapping-ul din Istoric e al perioadei alese: cu mănușa sau pe ecran, care a fost ultimul', () async {
    SharedPreferences.setMockInitialValues({'source': 'ble'});
    final db = await openTestDatabase();
    final container = ProviderContainer(
      overrides: [prefsProvider.overrideWithValue(await SharedPreferences.getInstance()), databaseProvider.overrideWithValue(db)],
    );
    addTearDown(container.dispose);
    final today = DateTime.now();
    Future<void> tapping(TestKind kind, int daysAgo, double rate, {int minute = 0}) async {
      final at = DateTime(today.year, today.month, today.day - daysAgo, 0, minute);
      final id = await db.startSession(at: at, activity: kind.state, simulated: false, kind: SessionKind.test);
      await db.addTestResult(id, TestResultRecord(test: kind.id, startedAt: at, endedAt: at, value: rate));
      await db.finishSession(id, at: at);
    }

    await tapping(TestKind.tappingGlove, 0, 3.1);
    await tapping(TestKind.tappingScreen, 1, 5.2);
    await tapping(TestKind.tappingGlove, 1, 2.9, minute: 5);
    await tapping(TestKind.tappingScreen, 2, 5.5);
    Future<double?> shown(int daysAgo) async {
      final day = container.listen(historyDataProvider((Period.day, daysAgo)).future, (_, _) {});
      final data = await day.read();
      day.close();
      return data.tapping;
    }

    expect([await shown(0), await shown(1), await shown(2), await shown(3)], [3.1, 2.9, 5.5, null]);
  });

  testWidgets('„Toate sesiunile” din Explorează le arată și pe cele din lunile trecute', (tester) async {
    await loadFonts();
    final db = (await tester.runAsync(openTestDatabase))!;
    await tester.runAsync(() => fillDemoHistory(db, days: 70));
    await pumpApp(tester, prefs: {'authUserId': 'p-ion'}, database: db);
    await tester.tap(find.byKey(const ValueKey('fila ${Tabs.browse}')));
    await settle(tester);
    await tapText(tester, 'Toate sesiunile');
    final sessions = (await tester.runAsync(() => db.sessions(simulated: true, limit: 1000)))!;
    final oldest = Fmt.weekdayDate(sessions.last.startedAt, year: sessions.last.startedAt.year != DateTime.now().year);
    final label = '${oldest[0].toUpperCase()}${oldest.substring(1)}';
    await tester.scrollUntilVisible(
      find.text(label),
      1500,
      scrollable: find.descendant(of: find.byType(SessionsScreen), matching: find.byType(Scrollable)).first,
      maxScrolls: 200,
    );
    expect(find.text(label), findsOneWidget);
  });

  testWidgets('Istoricul se desenează pe zi, săptămână și lună, cu 3 luni de date demo', (tester) async {
    await loadFonts();
    SharedPreferences.setMockInitialValues({'dataSource': 0});
    final prefs = await SharedPreferences.getInstance();
    final db = await tester.runAsync(() async {
      final db = await AppDatabase.open(inMemoryDatabasePath, factory: databaseFactoryFfi);
      final n = await fillDemoHistory(db, days: 40);
      expect(n, greaterThan(60));
      return db;
    });
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(() {
      tester.view.reset();
      tester.platformDispatcher.clearAllTestValues();
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [prefsProvider.overrideWithValue(prefs), databaseProvider.overrideWithValue(db!)],
        child: const MaterialApp(home: Scaffold(body: HistoryScreen())),
      ),
    );
    for (var i = 0; i < 20 && find.text('Media săptămânii').evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Media săptămânii'), findsOneWidget);
    expect(tester.takeException(), isNull);
    for (final p in ['Lună', 'Zi', 'Săptămână']) {
      await tester.tap(find.text(p));
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(tester.takeException(), isNull, reason: p);
    }
    // Ultima perioadă aleasă e săptămâna: cardul principal o spune, iar sesiunile sunt grupate pe zile.
    expect(find.text('Media săptămânii'), findsOneWidget);
    await tester.tap(find.byTooltip('Perioada anterioară'));
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Înapoi la azi'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
