import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:manusa_app/core/contract.dart';
import 'package:manusa_app/core/format.dart';
import 'package:manusa_app/data/clinic_repository.dart';
import 'package:manusa_app/data/db/models.dart';
import 'package:manusa_app/data/demo_seed.dart';
import 'package:manusa_app/data/doctor_question.dart';
import 'package:manusa_app/data/medications.dart';
import 'package:manusa_app/data/motor_state.dart';
import 'package:manusa_app/data/safety_event.dart';
import 'package:manusa_app/features/consultation/consultation_screen.dart';
import 'package:manusa_app/features/report_preview_screen.dart';
import 'package:manusa_app/l10n/messages.dart';
import 'package:manusa_app/services/visit_report.dart';
import 'package:manusa_app/services/visit_summary.dart';

import 'helpers.dart';

final now = DateTime(2026, 12, 20, 12);
final since = DateTime(2026, 12, 11);

SampleRecord sample(DateTime at, int index) =>
    SampleRecord(at: at, frequency: 5, rms: 1, index: index, state: HandState.rest, fingers: const []);

/// Zece zile după vizită și zece înainte, cu o măsurătoare pe zi.
PatientRecord record() {
  final madopar = Medication(id: 1, name: 'Madopar', strength: '250 mg', times: const ['08:00', '14:00'], createdAt: DateTime(2026));
  final nou = Medication(id: 2, name: 'Azilect', strength: '1 mg', times: const ['09:00'], createdAt: DateTime(2026, 12, 18, 7));
  return PatientRecord(
    patient: const ClinicPatient(id: 'x', name: 'Ana Radu', age: 61, diagnosis: 'boala Parkinson'),
    samples: [for (var d = 1; d <= 20; d++) sample(DateTime(2026, 12, d, 10), d < 11 ? 50 : 40)],
    sessions: [
      SessionRecord(
        id: 1,
        startedAt: DateTime(2026, 12, 15, 10),
        endedAt: DateTime(2026, 12, 15, 10, 5),
        activity: HandState.rest,
        note: '',
        avgFrequency: 5,
        avgIndex: 60,
        maxIndex: 82,
        alertCount: 2,
        simulated: false,
        kind: SessionKind.free,
      ),
    ],
    tapping: [(at: DateTime(2026, 12, 5), value: 2.5), (at: DateTime(2026, 12, 15), value: 3.0)],
    voices: [(at: DateTime(2026, 12, 16), value: 20)],
    motorStates: [
      MotorStateEntry(at: DateTime(2026, 12, 16, 9), kind: MotorStateKind.off),
      MotorStateEntry(at: DateTime(2026, 12, 2, 9), kind: MotorStateKind.off),
    ],
    safetyEvents: [SafetyEvent(at: DateTime(2026, 12, 17, 9), outcome: SafetyOutcome.ok)],
    meds: [madopar, nou],
    intakes: [
      for (var d = 11; d <= 20; d++) ...[
        Intake(medId: 1, scheduledAt: DateTime(2026, 12, d, 8), status: IntakeStatus.taken, at: DateTime(2026, 12, d, 8)),
        if (d > 14) Intake(medId: 1, scheduledAt: DateTime(2026, 12, d, 14), status: IntakeStatus.taken, at: DateTime(2026, 12, d, 14)),
        if (d > 17) Intake(medId: 2, scheduledAt: DateTime(2026, 12, d, 9), status: IntakeStatus.taken, at: DateTime(2026, 12, d, 9)),
      ],
    ],
  );
}

void main() {
  setUpAll(loadFonts);

  test('compară perioada de după vizită cu una la fel de lungă de dinainte', () {
    final v = VisitSummary.of(record(), since: since, now: now);
    expect(v.days, 10);
    expect(VisitSummary.loadFrom(since, now), DateTime(2026, 12, 1));
    final byLabel = {for (final c in v.changes) c.label: c};
    expect(byLabel['Indicele de tremor']!.now, 40);
    expect(byLabel['Indicele de tremor']!.before, 50);
    expect(byLabel['Indicele de tremor']!.percent, -20);
    expect(byLabel['Viteza la tapping']!.percent, 20);
    expect(byLabel['Viteza la tapping']!.lowerIsBetter, isFalse);
    expect(byLabel['Tremorul vocal (0–100)']!.before, isNull);
    expect(byLabel['Tremorul vocal (0–100)']!.percent, isNull);
    expect(byLabel.containsKey('Spirala (0–100)'), isFalse);
  });

  test('dozele sărite, cu ora la care se repetă', () {
    final v = VisitSummary.of(record(), since: since, now: now);
    // Zece dimineți și nouă prânzuri de Madopar, trei dimineți de Azilect; patru prânzuri sărite.
    expect((v.doses, v.missedTotal, v.adherence), (22, 4, 82));
    expect(missedText(v.missed.single), 'Madopar 250 mg: doze sărite, 4 din 19, mai ales la 14:00.');
    expect(v.added.single.name, 'Azilect');
  });

  test('un medicament căruia i s-au schimbat orele după vizită nu e unul nou', () {
    final r = record();
    final changed = Medication(id: 3, name: 'Requip', times: const ['10:00'], createdAt: DateTime(2026, 12, 15, 9));
    final v = VisitSummary.of(
      PatientRecord(
        patient: r.patient,
        samples: r.samples,
        sessions: r.sessions,
        tapping: r.tapping,
        meds: [...r.meds, changed],
        intakes: [
          ...r.intakes,
          for (var d = 1; d < 15; d++) Intake(medId: 3, scheduledAt: DateTime(2026, 12, d, 7), status: IntakeStatus.taken),
        ],
      ),
      since: since,
      now: now,
    );
    expect(v.added.map((m) => m.name), ['Azilect']);
    // De la vizită: patru dimineți la ora veche, luate, și șase la cea nouă, neluate.
    expect(v.missed.where((m) => m.med.id == 3).map((m) => (m.missed, m.scheduled)), [(6, 10)]);
  });

  test('zilele se numără la fel și peste schimbarea orei', () {
    final spring = DateTime(2027, 3, 20), later = DateTime(2027, 4, 2, 9);
    expect(daysBetween(spring, later), 13);
    expect(daysBetween(DateTime(2026, 10, 20), DateTime(2026, 11, 2)), 13);
    expect(VisitSummary.of(record(), since: spring, now: later).days, 14);
    expect(VisitSummary.loadFrom(spring, later), DateTime(2027, 3, 6));
  });

  test('episoadele și stările sunt doar cele de după vizită', () {
    final v = VisitSummary.of(record(), since: since, now: now);
    expect((v.motor.offCount, v.alerts.length, v.impacts.length), (1, 1, 1));
  });

  test('un pacient fără date nu strică pagina', () {
    const empty = PatientRecord(
      patient: ClinicPatient(id: 'x', name: 'Ana', age: 0, diagnosis: ''),
      samples: [],
      sessions: [],
      tapping: [],
      meds: [],
      intakes: [],
    );
    final v = VisitSummary.of(empty, since: since, now: now);
    expect(v.changes, isEmpty);
    expect(v.adherence, isNull);
    expect(v.curve.hasChart, isFalse);
  });

  testWidgets('PDF-ul încape pe o singură pagină, în fiecare limbă', (tester) async {
    final db = (await tester.runAsync(openTestDatabase))!;
    final at = DateTime(2026, 12, 20, 21);
    await tester.runAsync(() => fillDemoHistory(db, days: 60, now: at));
    addTearDown(() => UiMessages.load('ro'));
    for (final language in UiMessages.names.keys) {
      await tester.runAsync(() async {
        await UiMessages.load(language);
        await initializeDateFormatting(language);
        final from = DateTime(2026, 11, 21);
        final data = await localRecord(db, from: VisitSummary.loadFrom(from, at), to: at, simulated: true);
        final visit = VisitSummary.of(data, since: from, now: at);
        expect(visit.curve.rise, isNotNull);
        final long = tr('de exemplu: pot să beau cafea?');
        final bytes = await VisitReport(visit, questions: [for (var i = 0; i < 12; i++) '$long $long']).build();
        final pages = RegExp(r'/Type\s*/Page\b').allMatches(String.fromCharCodes(bytes)).length;
        expect(pages, 1, reason: language);
      });
    }
  });

  testWidgets('întrebările se scriu, se bifează și se șterg; data vizitei schimbă perioada', (tester) async {
    final db = (await tester.runAsync(openTestDatabase))!;
    await tester.runAsync(() => fillDemoHistory(db, days: 40));
    await pumpApp(tester, database: db, prefs: {'authUserId': 'p-ion'});
    await tester.tap(find.byKey(const ValueKey('fila 1')));
    await settle(tester);
    await tapText(tester, 'Consultația');
    expect(find.byType(ConsultationScreen), findsOneWidget);
    expect(find.text('Până alegi data, arătăm ultimele 30 de zile.'), findsOneWidget);

    await tapText(tester, 'Adaugă o întrebare');
    await tester.enterText(find.byType(TextField), 'Pot să beau cafea?');
    await tester.pump();
    await tapText(tester, 'Salvează');
    expect(find.text('Pot să beau cafea?'), findsOneWidget);
    await tester.ensureVisible(find.byType(Checkbox));
    await settle(tester);
    await tester.tap(find.byType(Checkbox));
    await settle(tester);
    List<DoctorQuestion> saved = (await tester.runAsync(() => db.doctorQuestions(userId: 'p-ion')))!;
    expect(saved.single.answered, isTrue);
    expect(find.text('Cele bifate nu mai apar în PDF.'), findsOneWidget);

    await tester.tap(find.byTooltip('Schimbă sau șterge întrebarea'));
    await settle(tester);
    await tapText(tester, 'Șterge întrebarea');
    await tapText(tester, 'Șterge');
    saved = (await tester.runAsync(() => db.doctorQuestions(userId: 'p-ion')))!;
    expect(saved, isEmpty);

    await tester.scrollUntilVisible(find.text('Când ai fost ultima dată la medic?'), -300, scrollable: find.byType(Scrollable).last);
    await tapText(tester, 'Când ai fost ultima dată la medic?');
    await tapText(tester, 'Gata');
    expect(find.textContaining('Ultima vizită: '), findsOneWidget);

    await tester.scrollUntilVisible(find.text('Vezi pagina PDF'), 300, scrollable: find.byType(Scrollable).last);
    await tapText(tester, 'Vezi pagina PDF');
    expect(find.byType(ReportPreviewScreen), findsOneWidget);
    expect(find.text('Trimite datele ca CSV'), findsNothing);
  });

  testWidgets('ziua vizitei, aleasă înainte să se încarce pagina, nu se pierde', (tester) async {
    final db = (await tester.runAsync(() async {
      final db = await openTestDatabase();
      await fillDemoHistory(db, days: 20);
      return db;
    }))!;
    await pumpApp(tester, database: db, prefs: {'authUserId': 'p-ion'});
    final navigator = tester.state<NavigatorState>(find.byType(Navigator).first);
    unawaited(navigator.push(MaterialPageRoute<void>(builder: (_) => const ConsultationScreen())));
    // Pagina se vede, dar baza încă n-a răspuns.
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('Date simulate'), findsNothing);
    await tester.tap(find.text('Când ai fost ultima dată la medic?'));
    await settle(tester);
    await tapText(tester, 'Gata');
    expect(tester.takeException(), isNull);
    expect(find.textContaining('Date simulate'), findsOneWidget, reason: 'a apărut deasupra rândului cât era deschis calendarul');
    expect(find.text('Ultima vizită: ${Fmt.fullDate(DateTime.now())}'), findsOneWidget);
  });
}
