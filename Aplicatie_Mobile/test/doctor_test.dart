import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:manusa_app/core/contract.dart';
import 'package:manusa_app/data/clinic_repository.dart';
import 'package:manusa_app/data/db/app_database.dart';
import 'package:manusa_app/data/db/models.dart';
import 'package:manusa_app/data/demo_clinic.dart';
import 'package:manusa_app/data/demo_seed.dart';
import 'package:manusa_app/data/medications.dart';
import 'package:manusa_app/data/motor_state.dart';
import 'package:manusa_app/data/safety_event.dart';
import 'package:manusa_app/features/doctor/add_patient_screen.dart';
import 'package:manusa_app/features/doctor/weekly_summary.dart';
import 'package:manusa_app/services/csv.dart';
import 'package:manusa_app/services/dose_curve.dart';
import 'package:manusa_app/services/history_stats.dart';
import 'package:manusa_app/services/report_service.dart';
import 'package:manusa_app/state/clinic_providers.dart';
import 'package:manusa_app/state/providers.dart';
import 'package:manusa_app/ui/ui.dart';

import 'helpers.dart';

SampleRecord _s(DateTime at, int i) =>
    SampleRecord(at: at, frequency: 4.8, rms: 1, index: i, state: HandState.rest, fingers: const [30, 50, null, null, null]);

/// Pacienți cu litere românești în nume, fără date.
class _NamedClinic extends ClinicRepository {
  static const _names = ['Zoe Marin', 'Ștefan Țurcanu', 'Ana Radu'];

  ClinicPatient _patient(String name) => ClinicPatient(id: name, name: name, age: 0, diagnosis: '');

  @override
  Future<List<ClinicPatient>> patients() async => [for (final name in _names) _patient(name)];

  @override
  Future<PatientRecord> record(String patientId, {required DateTime from, required DateTime to}) async => PatientRecord(
    patient: _patient(patientId),
    samples: const [],
    sessions: const [],
    tapping: const [],
    meds: const [],
    intakes: const [],
  );
}

/// Clinica demonstrativă, dar cu adăugare de pacienți, ca pe server.
class _LinkingClinic extends DemoClinic {
  _LinkingClinic(super.db);

  final codes = <String>[];
  final exports = <String>[];

  @override
  bool get canLink => true;

  @override
  Future<void> linkPatient(String code) async {
    codes.add(code);
    if (code != 'K7P-3QX') throw const ClinicException('Nu există niciun pacient cu acest cod.');
  }

  @override
  Future<void> logExport(String patientId) async => exports.add(patientId);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final now = DateTime(2026, 11, 21, 15, 0);

  test('pe 7, 30 și 90 de zile: bare pe zile sau pe săptămâni, calendarul ultimelor zile', () {
    final samples = [for (var d = 0; d < 90; d++) _s(DateTime(2026, 11, 21 - d, 9), 40)];
    for (final (days, bars, cells) in [(7, 7, 7), (30, 30, 30), (90, 13, 35)]) {
      final st = rollingStats(days: days, samples: samples, previous: const [], sessions: const [], threshold: 60, now: now);
      expect(st.bars, hasLength(bars), reason: '$days zile');
      expect(st.cells, hasLength(cells), reason: '$days zile');
      expect(st.mean, 40);
    }
    expect(dailyMeans(samples, days: 3, now: now), [40, 40, 40]);
  });

  test('clinica demo: fiecare pacient de urmărit are motivul lui; Ion vine din baza locală', () async {
    final db = await openTestDatabase();
    final clinic = DemoClinic(db, clock: () => now);
    final from = DateTime(2026, 11, 1);
    final to = DateTime(2026, 11, 22);
    final byName = <String, PatientSummary>{};
    for (final p in await clinic.patients()) {
      byName[p.name] = summarize(
        await clinic.record(p.id, from: from, to: to),
        now: now,
      );
    }
    expect(byName.keys, containsAll(['Maria Ionescu', 'Gheorghe Dumitru', 'Vasile Marin', 'Elena Stan', 'Ion Popescu']));
    expect(byName['Maria Ionescu']!.risks[RiskFlag.worsening], contains('tremor în creștere'));
    expect(byName['Gheorghe Dumitru']!.risks[RiskFlag.lowAdherence], contains('aderență'));
    expect(byName['Vasile Marin']!.risks[RiskFlag.silent], 'fără date de 4 zile');
    expect(byName['Elena Stan']!.needsAttention, isFalse);
    expect(byName['Ion Popescu']!.risks[RiskFlag.silent], 'fără date încă');

    // O sesiune înregistrată ca pacient apare imediat la medic.
    final id = await db.startSession(at: DateTime(2026, 11, 21, 10), activity: HandState.rest, simulated: false);
    await db.addSamples(id, [for (var i = 0; i < 120; i++) _s(DateTime(2026, 11, 21, 10, 0, i), 48)]);
    await db.finishSession(id, at: DateTime(2026, 11, 21, 10, 2));
    final ion = await clinic.record(AppDatabase.localPatient, from: from, to: to);
    expect(ion.sessions, hasLength(1));
    expect(ion.simulated, isFalse);
    expect(summarize(ion, now: now).mean7, 48);

    // Aceleași date la fiecare pornire.
    final again = summarize(
      await DemoClinic(db, clock: () => now).record('p-maria', from: from, to: to),
      now: now,
    );
    expect(again.mean7, byName['Maria Ionescu']!.mean7);
  });

  test('clinica demo spune aceeași poveste la orice oră și în orice zi', () async {
    final db = await openTestDatabase();
    const story = {
      'Maria Ionescu': RiskFlag.worsening,
      'Gheorghe Dumitru': RiskFlag.lowAdherence,
      'Vasile Marin': RiskFlag.silent,
      'Elena Stan': null,
    };
    for (var day = 0; day < 30; day++) {
      for (final hour in [0, 8, 13, 22]) {
        final at = DateTime(2026, 12, 20 + day, hour, 30);
        final summaries = await DemoClinic(db, clock: () => at).summaries(now: at);
        for (final s in summaries.where((s) => !s.patient.local)) {
          // Maria poate avea în plus alerte azi.
          expect(s.risks.keys.where((r) => r != RiskFlag.overThreshold), [?story[s.patient.name]], reason: '${s.patient.name}, $at');
        }
      }
    }
  });

  test('la unul dintre pacienții demo se vede cum scade efectul dozei, oricând se face prezentarea', () async {
    final db = await openTestDatabase();
    addTearDown(db.close);
    for (final now in [DateTime(2026, 12, 31, 9, 5), DateTime(2027, 1, 15, 12), DateTime(2027, 3, 9, 20)]) {
      final record = await DemoClinic(db, clock: () => now).record('p-gheorghe', from: now.subtract(const Duration(days: 60)), to: now);
      final curve = DoseCurve.of(samples: record.samples, intakes: record.intakes, now: now);
      expect(curve.rise, 4, reason: '$now');
    }
  });

  test('impactul semnalat de mănușă trece înaintea oricărui alt motiv, dar nu dacă e simulat', () async {
    final db = await openTestDatabase();
    final at = DateTime(2026, 11, 20, 18, 5);
    Future<PatientSummary> summary() async => summarize(
      await localRecord(db, from: DateTime(2026, 11, 1), to: DateTime(2026, 11, 22), simulated: false),
      now: now,
    );
    await db.addSafetyEvent(SafetyEvent(at: at, outcome: SafetyOutcome.ok), simulated: true);
    expect((await summary()).risks.keys, [RiskFlag.silent]);
    await db.addSafetyEvent(SafetyEvent(at: at, outcome: SafetyOutcome.noAnswer), simulated: false);
    final s = await summary();
    expect(s.risks.keys.first, RiskFlag.impact);
    expect(s.risks[RiskFlag.impact], contains('nu a răspuns'));
    expect(s.priority, lessThan(10));
  });

  test('rezumatul săptămânal nu conține nume: se vede și cu telefonul blocat', () {
    const a = ClinicPatient(id: 'a', name: 'Maria Ionescu', age: 72, diagnosis: 'x');
    const b = ClinicPatient(id: 'b', name: 'Elena Stan', age: 59, diagnosis: 'y');
    PatientSummary sum(ClinicPatient p, Map<RiskFlag, String> risks) =>
        PatientSummary(patient: p, daily: const [], mean7: 40, delta7: 0, alertsToday: 0, adherence7: null, lastData: null, risks: risks);
    final text = weeklySummaryText([
      sum(a, {RiskFlag.worsening: 'tremor în creștere: +20 % în 7 zile'}),
      sum(b, const {}),
    ]);
    expect(text, '2 pacienți · 1 de urmărit.');
    expect(weeklySummaryText([sum(b, const {})]), '1 pacient · niciunul de urmărit.');
  });

  group('raportul', () {
    PeriodReport report({String name = 'Maria Ionescu', bool simulated = false}) {
      final med = Medication(id: 1, name: 'Madopar', times: const ['08:00', '20:00'], createdAt: DateTime(2026, 11, 1));
      final record = PatientRecord(
        patient: ClinicPatient(id: 'a', name: name, age: 72, diagnosis: 'tremor esențial'),
        simulated: simulated,
        samples: [_s(DateTime(2026, 11, 20, 9), 50), _s(DateTime(2026, 11, 20, 9, 1), 71), _s(DateTime(2026, 11, 21, 9), 40)],
        sessions: const [],
        tapping: [(at: DateTime(2026, 11, 20, 10), value: 3.25)],
        spirals: [(at: DateTime(2026, 11, 20, 10), value: 41)],
        voices: [(at: DateTime(2026, 11, 20, 10), value: 22)],
        motorStates: [MotorStateEntry(at: DateTime(2026, 11, 20, 8), kind: MotorStateKind.off)],
        safetyEvents: [SafetyEvent(at: DateTime(2026, 11, 20, 18), outcome: SafetyOutcome.ok)],
        meds: [med],
        intakes: [Intake(medId: 1, scheduledAt: DateTime(2026, 11, 20, 8), status: IntakeStatus.taken)],
      );
      final stats = rollingStats(days: 7, samples: record.samples, previous: const [], sessions: const [], threshold: 60, now: now);
      return PeriodReport(record: record, stats: stats, now: now);
    }

    test('CSV: un rând pe zi, cu tot ce s-a măsurat și golul rămas gol', () {
      final lines = report().toCsv().split('\n');
      expect(lines, hasLength(8));
      expect(lines.first.split(';').first, 'Data');
      final header = lines.first.split(';');
      Map<String, String> day(String date) => Map.fromIterables(header, lines.singleWhere((l) => l.startsWith(date)).split(';'));
      final d = day('2026-11-20');
      expect(d['Media indicelui'], '60,50');
      expect(d['Maxim'], '71');
      expect(d['Peste prag (60) %'], '50,00');
      expect(d['Deget mare, îndoire %'], '30,00');
      expect(d['Arătător, îndoire %'], '50,00');
      expect(d['Tapping, atingeri/s'], '3,25');
      expect(d['Spirală, indice'], '41,00');
      expect(d['Voce, indice'], '22,00');
      expect(d['Impacturi'], '1');
      expect((d['Doze programate'], d['Doze luate']), ('2', '1'));
      expect((d['ON'], d['OFF']), ('0', '1'));
      expect(d['Date simulate'], 'nu');
      expect(day('2026-11-19')['Media indicelui'], '');
    });

    test('textul nu poate rula ca formulă în Excel, iar numerele rămân numere', () {
      for (final text in ['=1+1', '+40700', '-2', '@SUM(A1)', '\tx', '\rx']) {
        expect(Csv.cell(text).replaceAll('"', ''), startsWith("'"), reason: jsonEncode(text));
      }
      expect(Csv.cell(-2), '-2');
      expect(Csv.cell(3.5), '3,50');
      expect(Csv.cell('a;b'), '"a;b"');
      expect(Csv.cell('zis "da"'), '"zis ""da"""');
      expect(Csv.cell(null), '');
    });

    test('numele fișierului nu conține semne care ies din folder', () {
      expect(report(name: '../../Țăran Ștefan').fileName('pdf'), 'raport_taran_stefan_2026-11-15.pdf');
      expect(report(name: '张伟').fileName('csv', index: 2), 'raport_pacient_2_2026-11-15.csv');
    });

    test('PDF-ul se generează și pentru date simulate, și fără date', () async {
      for (final r in [report(), report(simulated: true)]) {
        final bytes = await ReportService.build(r);
        expect(ascii.decode(bytes.sublist(0, 5)), '%PDF-');
        expect(bytes.length, greaterThan(5000));
      }
      final empty = PeriodReport(
        record: const PatientRecord(
          patient: ClinicPatient(id: 'x', name: 'Fără Date', age: 0, diagnosis: ''),
          samples: [],
          sessions: [],
          tapping: [],
          meds: [],
          intakes: [],
        ),
        stats: rollingStats(days: 30, samples: const [], previous: const [], sessions: const [], threshold: 60, now: now),
        now: now,
      );
      expect(await ReportService.build(empty), isNotEmpty);
      expect(empty.toCsv().split('\n'), hasLength(31));
    });
  });

  test('codul pacientului se recunoaște scris oricum, dar nu din alt text', () {
    for (final text in ['K7P-3QX', 'k7p3qx', ' K7P 3QX ']) {
      expect(careCodeFrom(text), 'K7P-3QX', reason: text);
    }
    for (final text in ['', 'K7P-3Q', 'K7P-3QXX', 'https://exemplu.ro/K7P-3QX', '5941234567890']) {
      expect(careCodeFrom(text), isNull, reason: text);
    }
  });

  group('ecranele medicului', () {
    setUpAll(loadFonts);

    testWidgets('lista, filtrele, ordonarea, detaliul pe toate filele și rapoartele, la text 130 %', (tester) async {
      await pumpApp(tester, prefs: {'authUserId': 'd-pavel'}, textScale: 1.3);
      expect(find.text('Necesită atenție'), findsOneWidget);
      final worsening = find.bySemanticsLabel('Tremor în creștere: 1');
      expect(worsening, findsOneWidget);
      await tester.ensureVisible(worsening);
      await tester.tap(worsening);
      await settle(tester);
      expect(find.text('Maria Ionescu, 72\u00A0de\u00A0ani'), findsOneWidget);
      expect(find.text('Gheorghe Dumitru, 65\u00A0de\u00A0ani'), findsNothing);
      await tester.tap(worsening);
      await settle(tester);

      await tester.tap(find.byTooltip('Ordonează lista: Prioritate'));
      await settle(tester);
      await tapText(tester, 'Nume');
      expect(find.text('Necesită atenție'), findsNothing);
      expect(tester.takeException(), isNull);

      final search = find.byType(TextField);
      await tester.ensureVisible(search);
      await tester.enterText(search, 'elena');
      await settle(tester);
      expect(find.text('Elena Stan, 59\u00A0de\u00A0ani'), findsOneWidget);
      expect(find.text('Maria Ionescu, 72\u00A0de\u00A0ani'), findsNothing);
      await tester.enterText(search, 'maria');
      await settle(tester);

      await tapText(tester, 'Maria Ionescu, 72\u00A0de\u00A0ani');
      await settle(tester);
      expect(find.text('Media indicelui'), findsOneWidget);
      for (final tab in ['Sesiuni', 'Medicație', '90 de zile', 'Prezentare', '7 zile']) {
        await tapText(tester, tab, first: true);
        expect(tester.takeException(), isNull, reason: tab);
      }
      await tester.tap(find.byTooltip('Înapoi'));
      await settle(tester);

      await tapText(tester, 'Rapoarte');
      await tapText(tester, 'Toți pacienții');
      await tester.scrollUntilVisible(find.text('Generează și trimite (5)'), 400, scrollable: find.byType(Scrollable).last);
      expect(find.text('Generează și trimite (5)'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('pacienții se găsesc și scriși fără semne, iar Ș stă la S', (tester) async {
      await pumpApp(
        tester,
        auth: FakeAuth(current: FakeAuth.doctor),
        prefs: {'source': 'ble'},
        overrides: [clinicProvider.overrideWithValue(_NamedClinic()), bleProvider.overrideWithValue(FakeBle())],
      );
      double top(String name) => tester.getTopLeft(find.text(name)).dy;
      expect(top('Ana Radu') < top('Ștefan Țurcanu') && top('Ștefan Țurcanu') < top('Zoe Marin'), isTrue);
      for (final typed in ['stefan', 'turcanu ste', 'ȘTEFAN']) {
        await tester.enterText(find.byType(TextField), typed);
        await settle(tester, times: 3);
        expect(find.text('Ștefan Țurcanu'), findsOneWidget, reason: typed);
        expect(find.text('Ana Radu'), findsNothing, reason: typed);
      }
    });

    testWidgets('medicul demonstrativ șterge chiar datele demonstrative', (tester) async {
      final db = (await tester.runAsync(openTestDatabase))!;
      await pumpApp(tester, database: db, prefs: {'authUserId': 'd-pavel'});
      await tester.runAsync(() => fillDemoHistory(db, days: 10));
      await tester.runAsync(
        () => ProviderScope.containerOf(tester.element(find.byType(Navigator).first)).read(authProvider.notifier).deleteAccount(''),
      );
      await settle(tester);
      for (final table in ['sessions', 'medications', 'motor_states']) {
        expect(await tester.runAsync(() => db.raw.query(table)), isEmpty, reason: table);
      }
    });

    testWidgets('pacientul fără mănușă: medicul îi vede vocea și spirala, fără „stabil” și fără „nicio înregistrare”', (tester) async {
      final clinic = FakePhoneOnlyClinic()..offline = true;
      await pumpApp(
        tester,
        auth: FakeAuth(current: FakeAuth.doctor),
        overrides: [clinicProvider.overrideWithValue(clinic)],
      );
      expect(find.text('Doar teste făcute cu telefonul'), findsOneWidget);
      expect(find.textContaining('stabil'), findsNothing);
      expect(find.textContaining('fără date'), findsNothing);

      await tapText(tester, 'Ana Radu, 61\u00A0de\u00A0ani');
      expect(find.text('fără măsurători cu mănușa'), findsOneWidget);
      expect(find.text('Nicio înregistrare în această perioadă.'), findsNothing);
      expect(find.text('Indicele de tremor'), findsNothing);
      await tester.scrollUntilVisible(find.text('Vocea și spirala'), 200, scrollable: find.byType(Scrollable).first);

      await tapText(tester, 'Sesiuni', first: true);
      await tapText(tester, 'Tremor vocal', first: true);
      expect(find.text('Rezultatele testelor nu s-au putut încărca.'), findsOneWidget);
      clinic.offline = false;
      await tapText(tester, 'Încearcă din nou');
      expect(find.text('Rezultatul testului'), findsOneWidget);
      expect(find.textContaining('crescut'), findsWidgets);
      expect(find.text('Frecvență medie'), findsNothing, reason: 'vocea nu are frecvență și medie ca un tremor de mână');
      await tapText(tester, 'Detalii pentru medic');
      expect(find.textContaining('192'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('pacientul se adaugă după cod, cu mesaj clar când codul nu e bun', (tester) async {
      final db = (await tester.runAsync(openTestDatabase))!;
      final clinic = _LinkingClinic(db);
      await pumpApp(tester, prefs: {'authUserId': 'd-pavel'}, database: db, overrides: [clinicProvider.overrideWithValue(clinic)]);
      await tester.tap(find.byTooltip('Adaugă pacient cu codul lui'));
      await settle(tester);
      final code = find.byType(TextField);
      await tester.enterText(code, '12');
      await tapText(tester, 'Adaugă');
      expect(find.textContaining('Codul are 6 caractere'), findsOneWidget);
      expect(clinic.codes, isEmpty);
      await tester.enterText(code, 'zzz zzz');
      await tapText(tester, 'Adaugă');
      expect(find.text('Nu există niciun pacient cu acest cod.'), findsOneWidget);
      await tester.enterText(code, 'k7p3qx');
      await tapText(tester, 'Adaugă');
      expect(clinic.codes, ['ZZZ-ZZZ', 'K7P-3QX']);
      expect(find.text('Pacientul a fost adăugat.'), findsOneWidget);
    });

    testWidgets('pe tabletă: lista în stânga, detaliul în dreapta', (tester) async {
      await pumpApp(tester, prefs: {'authUserId': 'd-pavel'}, size: const Size(1280, 800));
      expect(find.textContaining('Alege un pacient din listă'), findsOneWidget);
      final page = find.descendant(of: find.byType(AppPage), matching: find.byType(Scrollable)).first;
      await tester.scrollUntilVisible(find.text('Elena Stan, 59\u00A0de\u00A0ani'), 300, scrollable: page);
      await tapText(tester, 'Elena Stan, 59\u00A0de\u00A0ani');
      expect(find.text('Media indicelui'), findsOneWidget);
      expect(find.text('Elena Stan'), findsOneWidget);
      expect(find.byTooltip('Raport PDF sau CSV'), findsOneWidget);
      expect(find.byTooltip('Înapoi'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
}
