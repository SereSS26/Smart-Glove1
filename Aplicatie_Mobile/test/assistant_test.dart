import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:manusa_app/app.dart';
import 'package:manusa_app/data/db/app_database.dart';
import 'package:manusa_app/data/emergency_contact.dart';
import 'package:manusa_app/data/medication_repository.dart';
import 'package:manusa_app/data/medications.dart';
import 'package:manusa_app/data/motor_state.dart';
import 'package:manusa_app/features/assistant/assistant_screen.dart';
import 'package:manusa_app/features/assistant/assistant_widgets.dart';
import 'package:manusa_app/features/consultation/consultation_screen.dart';
import 'package:manusa_app/features/medications/review_medications_screen.dart';
import 'package:manusa_app/features/reminders/medication_form.dart';
import 'package:manusa_app/features/tests/test_runner_screen.dart';
import 'package:manusa_app/features/tests/voice_test_screen.dart';
import 'package:manusa_app/services/assistant/command_parser.dart';
import 'package:manusa_app/services/assistant/dose_finder.dart';
import 'package:manusa_app/services/assistant/speech_input.dart';
import 'package:manusa_app/services/assistant/spoken_text.dart';
import 'package:manusa_app/state/providers.dart';

import 'helpers.dart';

const _patient = {'authUserId': 'p-ion', 'assistant.dictation.p-ion': true, 'source': 'ble'};

/// O oră din program la care doza se ia chiar acum.
String get _now {
  final now = DateTime.now();
  return hm(now.hour, now.minute);
}

void main() {
  setUpAll(loadFonts);

  late AppDatabase db;
  late FakeSpeech speech;
  AppDatabase? previous;
  tearDown(() => previous = null);

  Future<Medication> add(WidgetTester tester, Medication m) async =>
      (await tester.runAsync(() => MedicationRepository(db.raw, userId: 'p-ion').save(m)))!;

  Future<List<Medication>> meds(WidgetTester tester) async =>
      (await tester.runAsync(MedicationRepository(db.raw, userId: 'p-ion').medications))!;

  Future<List<Intake>> taken(WidgetTester tester) async {
    final today = dayOf(DateTime.now());
    final all = (await tester.runAsync(
      () => MedicationRepository(db.raw, userId: 'p-ion').intakesBetween(today, today.add(const Duration(days: 1))),
    ))!;
    return all.where((i) => i.status == IntakeStatus.taken).toList();
  }

  /// Aplicația cu asistentul deschis din butonul mare, după ce a auzit [heard].
  Future<void> open(
    WidgetTester tester,
    List<Object> heard, {
    List<Medication> medicines = const [],
    Map<String, Object> prefs = const {},
  }) async {
    // Baza din memorie e una singură cât e deschisă.
    if (previous case final old?) await tester.runAsync(old.close);
    previous = db = (await tester.runAsync(openTestDatabase))!;
    for (final m in medicines) {
      await add(tester, m);
    }
    speech = FakeSpeech(heard);
    await pumpApp(
      tester,
      database: db,
      prefs: {..._patient, ...prefs},
      overrides: [speech.provider, FakeRecorder().provider, FakePlayer().provider, bleProvider.overrideWithValue(FakeBle())],
    );
    await tester.tap(find.byType(AssistantBar));
    await settle(tester);
  }

  /// Omul mai spune ceva, cât asistentul ascultă.
  Future<void> say(WidgetTester tester, Object heard) async {
    expect(speech.listening, isTrue, reason: 'asistentul nu ascultă');
    speech.hear(heard);
    await settle(tester);
  }

  Medication madopar({List<String>? times}) =>
      Medication(name: 'Madopar', strength: '250 mg', times: times ?? [_now], createdAt: DateTime.now().subtract(const Duration(days: 2)));

  group('ascultarea', () {
    testWidgets('prima dată întreabă unde ajunge vocea; fără acord se scrie', (tester) async {
      await open(tester, [], prefs: {'assistant.dictation.p-ion': false});
      expect(find.text('Cum vorbim?'), findsOneWidget);
      expect(speech.listens, 0);
      await tapText(tester, 'Scriu sau apăs pe butoane');
      expect(speech.listens, 0);
      await tester.enterText(find.byType(TextField), 'mă simt rigid');
      await tester.testTextInput.receiveAction(TextInputAction.send);
      await settle(tester);
      expect(find.text('Notez: Rigid / Tremor (OFF).'), findsOneWidget);
      expect(speech.listens, 0, reason: 'cine scrie nu pornește microfonul');
    });

    testWidgets('butonul mare e pe toate filele și ascultă din prima apăsare', (tester) async {
      await open(tester, []);
      expect(speech.listening, isTrue);
      expect(speech.language, 'ro');
      speech.partial('am luat');
      await tester.pump();
      expect(find.text('am luat'), findsOneWidget);
      await tester.tap(find.byTooltip('Înapoi'));
      await settle(tester);
      expect(speech.listening, isFalse, reason: 'la ieșire microfonul se oprește');
      for (var i = 0; i < 4; i++) {
        await tester.tap(find.byType(NavigationDestination).at(i));
        await settle(tester, times: 3);
        expect(find.byType(AssistantBar).hitTestable(), findsOneWidget);
      }
    });

    testWidgets('două încercări neînțelese duc la lista de butoane, fără reproș', (tester) async {
      await open(tester, ['ce frumos e afară']);
      expect(find.text('Nu am înțeles. Mai spune o dată, te rog.'), findsOneWidget);
      await say(tester, 'tralala');
      expect(find.text('Alege de mai jos ce vrei să fac.'), findsOneWidget);
      expect(speech.listening, isFalse);
      expect(find.byType(AssistantExamples), findsOneWidget);
    });

    testWidgets('ia prima variantă a dictării care înseamnă ceva', (tester) async {
      await open(tester, [
        ['a lua toata', 'nu mă simt bine deloc'],
      ]);
      expect(find.text('Ești bine?'), findsOneWidget);
    });

    testWidgets('fără microfon, fără dictare sau fără internet rămân scrisul și lista', (tester) async {
      for (final (issue, message) in [
        (SpeechIssue.blocked, 'Nu am acces la microfon.'),
        (SpeechIssue.unavailable, 'Pe acest dispozitiv nu există dictare în limba aplicației.'),
        (SpeechIssue.offline, 'Dictarea are nevoie de internet.'),
        (SpeechIssue.failed, 'Microfonul nu a pornit.'),
        (SpeechIssue.silence, 'Nu am auzit nimic.'),
      ]) {
        await open(tester, [issue]);
        expect(find.text(message), findsOneWidget);
        expect(find.byType(AssistantExamples), findsOneWidget);
        expect(speech.listening, isFalse);
      }
    });

    test('codurile de eroare ale telefoanelor și ale browserului', () {
      for (final (code, issue) in [
        ('error_no_match', SpeechIssue.silence),
        ('no-speech', SpeechIssue.silence),
        ('error_permission', SpeechIssue.blocked),
        ('not-allowed', SpeechIssue.blocked),
        ('error_speech_recognizer_request_not_authorized', SpeechIssue.blocked),
        ('error_network', SpeechIssue.offline),
        ('error_server_disconnected', SpeechIssue.offline),
        ('error_language_not_supported', SpeechIssue.unavailable),
        ('service-not-allowed', SpeechIssue.unavailable),
        ('error_assets_not_installed', SpeechIssue.unavailable),
        ('error_audio_error', SpeechIssue.failed),
        ('error_busy', SpeechIssue.failed),
      ]) {
        expect(SpeechIssue.of(code), issue, reason: code);
      }
    });
  });

  group('dozele', () {
    testWidgets('bifează numai după „da”, apoi se poate anula', (tester) async {
      await open(tester, ['am luat Madopar'], medicines: [madopar()]);
      final question = find.textContaining('Bifez?');
      expect(question, findsOneWidget);
      expect(await taken(tester), isEmpty);
      await say(tester, 'da');
      expect(find.textContaining('Am bifat Madopar 250 mg'), findsOneWidget);
      expect(await taken(tester), hasLength(1));
      await tapText(tester, 'Anulează bifa');
      expect(await taken(tester), isEmpty);
      expect(find.text('Am scos bifa.'), findsOneWidget);
    });

    testWidgets('ce scrie pe un buton se poate și spune', (tester) async {
      await open(tester, ['am luat Madopar', 'da', 'anulează bifa'], medicines: [madopar()]);
      expect(await taken(tester), hasLength(1));
      await tester.tap(find.text('Apasă și vorbește'));
      await settle(tester);
      expect(find.text('Am scos bifa.'), findsOneWidget);
      expect(await taken(tester), isEmpty);
    });

    testWidgets('la „Ce doză ai luat?” se poate răspunde și „niciuna”', (tester) async {
      final other = Medication(
        name: 'Azilect',
        strength: '1 mg',
        times: ['23:58'],
        createdAt: DateTime.now().subtract(const Duration(days: 2)),
      );
      await open(tester, ['am luat paracetamolul', 'niciuna'], medicines: [madopar(), other]);
      expect(find.text('Bine, nu bifez nimic.'), findsOneWidget);
      expect(await taken(tester), isEmpty);
    });

    testWidgets('„nu” și un răspuns neclar nu bifează nimic', (tester) async {
      await open(tester, ['am luat doza'], medicines: [madopar()]);
      await say(tester, 'poate');
      expect(find.textContaining('Bifez?'), findsWidgets);
      await say(tester, 'nu');
      expect(find.text('Bine, nu bifez nimic.'), findsOneWidget);
      expect(await taken(tester), isEmpty);
    });

    testWidgets('o doză bifată deja se spune, nu se bifează din nou', (tester) async {
      await open(tester, ['am luat Madopar', 'da', 'am luat Madopar'], medicines: [madopar()]);
      await tester.tap(find.text('Apasă și vorbește'));
      await settle(tester);
      expect(find.textContaining('E deja bifat: Madopar 250 mg · '), findsOneWidget);
      expect(await taken(tester), hasLength(1));
    });

    testWidgets('două medicamente la aceeași oră se pot bifa împreună sau pe rând', (tester) async {
      final other = Medication(
        name: 'Azilect',
        strength: '1 mg',
        times: [_now],
        createdAt: DateTime.now().subtract(const Duration(days: 2)),
      );
      await open(tester, ['am luat doza'], medicines: [madopar(), other]);
      await tapText(tester, 'Numai Azilect 1 mg');
      expect(await taken(tester), hasLength(1));
      expect(find.textContaining('Am bifat Azilect 1 mg'), findsOneWidget);
    });

    testWidgets('un medicament din afara listei nu bifează altul', (tester) async {
      await open(tester, ['am luat paracetamolul'], medicines: [madopar()]);
      expect(find.textContaining('Nu găsesc „Paracetamolul”'), findsOneWidget);
      expect(await taken(tester), isEmpty);
    });

    testWidgets('la „pot să mai iau una?” nu dă sfaturi, dar poate nota întrebarea', (tester) async {
      await open(tester, ['pot să mai iau o pastilă'], medicines: [madopar()]);
      expect(find.text('Despre doză nu pot da sfaturi. Întreabă medicul sau farmacistul.'), findsOneWidget);
      expect(await taken(tester), isEmpty);
      await tapText(tester, 'Notează întrebarea pentru medic');
      expect(find.text('„Pot să mai iau o pastilă?”'), findsOneWidget);
      final saved = (await tester.runAsync(() => db.doctorQuestions(userId: 'p-ion')))!;
      expect(saved.single.text, 'Pot să mai iau o pastilă?');
    });

    testWidgets('după prea multe pastile arată 112', (tester) async {
      await open(tester, ['am luat doza de două ori'], medicines: [madopar()]);
      expect(find.textContaining('sună acum medicul, farmacistul sau 112'), findsOneWidget);
      expect(find.text('Sună la 112'), findsOneWidget);
    });

    test('găsește doza din program', () {
      final noon = DateTime(2026, 12, 20, 12);
      final list = [
        Medication(id: 1, name: 'Madopar', times: const ['08:00', '14:00', '21:00'], createdAt: DateTime(2026)),
        Medication(id: 2, name: 'Azilect', times: const ['08:00'], createdAt: DateTime(2026)),
      ];
      List<PlanEntry> plan(DateTime now, [List<Intake> intakes = const []]) =>
          dayPlan(meds: list, reminders: const [], intakes: intakes, testDone: false, day: dayOf(now), now: now);
      Intake done(int med, String time) =>
          Intake(medId: med, scheduledAt: atTime(noon, time), status: IntakeStatus.taken, at: atTime(noon, time));
      String found(DoseMatch m) => switch (m) {
        DoseFound(:final doses, :final early) =>
          '${doses.map((d) => d.med!.name).join('+')} ${doses.first.time}${early == null ? '' : ' devreme'}',
        DoseDone() => 'gata',
        DoseChoice(:final slots) => 'alege din ${slots.length}',
        NoDoseToday() => 'nimic',
      };

      expect(found(findDose(const TakeDose(), plan(noon), noon)), 'Madopar+Azilect 08:00', reason: 'ultima trecută și nebifată');
      expect(found(findDose(const TakeDose(part: DayPart.evening), plan(noon), noon)), 'Madopar 21:00 devreme');
      expect(found(findDose(const TakeDose(time: '08:15'), plan(noon), noon)), 'Madopar+Azilect 08:00');
      expect(found(findDose(const TakeDose(time: '02:00'), plan(noon), noon)), 'Madopar 14:00 devreme', reason: '„cea de la două”');
      expect(found(findDose(const TakeDose(time: '02:00', part: DayPart.night), plan(noon), noon)), 'alege din 3');
      expect(found(findDose(const TakeDose(heard: 'am luat azilect'), plan(noon), noon)), 'Azilect 08:00');
      expect(found(findDose(const TakeDose(time: '17:00'), plan(noon), noon)), 'alege din 3');
      final morning = [done(1, '08:00'), done(2, '08:00')];
      expect(found(findDose(const TakeDose(part: DayPart.morning), plan(noon, morning), noon)), 'gata');
      expect(found(findDose(const TakeDose(), plan(noon, morning), noon)), 'Madopar 14:00 devreme');
      expect(found(findDose(const TakeDose(name: 'Paracetamol'), plan(noon), noon)), 'alege din 3');
      expect(found(findDose(const TakeDose(), const [], noon)), 'nimic');
      expect(nextDoses(plan(noon, morning)).next.single.time, '14:00');
      expect(nextDoses(plan(noon)).now, hasLength(2));
    });
  });

  group('medicamentele', () {
    testWidgets('unul dictat ajunge pe ecranul de verificare și se salvează numai de acolo', (tester) async {
      await open(tester, ['Adaugă Levodopa 250 miligrame, la 8 și la 20']);
      expect(find.byType(ReviewMedicationsScreen), findsOneWidget);
      expect(find.text('Am auzit: „Adaugă Levodopa 250 miligrame, la 8 și la 20”'), findsOneWidget);
      expect(await meds(tester), isEmpty, reason: 'vocea nu salvează medicamente');
      await tester.scrollUntilVisible(find.text('Salvează medicamentul'), 300, scrollable: find.byType(Scrollable).last);
      await tapText(tester, 'Salvează medicamentul');
      expect(await meds(tester), isEmpty, reason: 'mai e o confirmare a programului');
      await tapText(tester, 'Confirmă și salvează');
      final saved = (await meds(tester)).single;
      expect((saved.name, saved.strength, saved.times.join(' ')), ('Levodopa', '250 mg', '08:00 20:00'));
    });

    testWidgets('orele nespuse se întreabă, nu se ghicesc', (tester) async {
      await open(tester, ['Adaugă Levodopa 100 miligrame dimineața']);
      expect(find.text('Levodopa 100 mg: la ce oră îl iei?'), findsOneWidget);
      await say(tester, 'la șapte și jumătate');
      final review = tester.widget<ReviewMedicationsScreen>(find.byType(ReviewMedicationsScreen));
      expect(review.found.single.toMedication().times, ['07:30']);
    });

    testWidgets('în loc de numele lui se poate cere altceva sau renunța', (tester) async {
      await open(tester, ['adaugă un medicament', 'anulează']);
      expect(find.text('Bine, am renunțat.'), findsOneWidget);
      await open(tester, ['adaugă un medicament', 'arată-mi ziua de azi']);
      expect(find.byType(AssistantScreen), findsNothing);
      expect(find.textContaining('Azi · '), findsOneWidget);
      expect(await meds(tester), isEmpty);
    });

    testWidgets('unul care e deja în listă se deschide, nu se dublează', (tester) async {
      await open(
        tester,
        ['adaugă matopar 250'],
        medicines: [
          madopar(times: const ['08:00', '14:00']),
        ],
      );
      expect(find.text('În listă ai deja Madopar 250 mg, la 08:00, 14:00. Îl deschid pe acesta?'), findsOneWidget);
      await say(tester, 'da');
      expect(find.byType(MedicationEditScreen), findsOneWidget);
      expect(await meds(tester), hasLength(1));
    });

    testWidgets('nu se șterge și nu se schimbă prin voce', (tester) async {
      await open(tester, ['Șterge medicamentul Madopar'], medicines: [madopar()]);
      expect(find.text('Un medicament se schimbă și se șterge numai de pe ecran, ca să nu greșim.'), findsOneWidget);
      expect(await meds(tester), hasLength(1));
    });
  });

  group('starea', () {
    testWidgets('„notează cum mă simt” întreabă cum, apoi ascultă', (tester) async {
      await open(tester, ['notează cum mă simt', 'rigid']);
      expect(find.text('Notez: Rigid / Tremor (OFF).'), findsOneWidget);
    });

    testWidgets('se salvează după cinci secunde, dacă nu e anulată', (tester) async {
      await open(tester, ['mă simt rigid']);
      expect(find.text('Notez: Rigid / Tremor (OFF).'), findsOneWidget);
      expect(find.textContaining('Se salvează singur în'), findsOneWidget);
      await tapText(tester, 'Anulează');
      await tester.pump(const Duration(seconds: 7));
      await settle(tester);
      expect((await tester.runAsync(() => db.motorStates(userId: 'p-ion')))!, isEmpty);

      speech.answers.add('am mișcări necontrolate');
      await tester.tap(find.text('Apasă și vorbește'));
      await settle(tester);
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      await settle(tester);
      expect(find.text('Am notat: Mișcări involuntare.'), findsOneWidget);
      expect((await tester.runAsync(() => db.motorStates(userId: 'p-ion')))!.single.kind, MotorStateKind.dyskinesia);
    });
  });

  group('ajutorul', () {
    final calls = <String>[];
    setUp(() {
      calls.clear();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/url_launcher'),
        (call) async {
          calls.add('${call.method} ${(call.arguments as Map)['url']}');
          return true;
        },
      );
    });

    testWidgets('„mi-e rău” arată 112 și contactul, fără să trimită nimic', (tester) async {
      await open(tester, ['Mi-e rău, anunț-o pe fiica mea']);
      expect(find.text('Ești bine?'), findsOneWidget);
      expect(find.text('Sună la 112'), findsOneWidget);
      expect(find.text('Adaugă un contact de urgență'), findsOneWidget);
      expect(calls, isEmpty);
      await say(tester, 'nu');
      expect(find.text('Ești bine?'), findsOneWidget, reason: '„nu” ține butoanele pe ecran');
      expect(calls, isEmpty);
      await say(tester, 'sunt bine');
      expect(find.text('Mă bucur. Sunt aici dacă ai nevoie.'), findsOneWidget);
    });

    testWidgets('mesajul și apelul pornesc abia când le cere', (tester) async {
      await open(tester, []);
      final container = ProviderScopeContainer.of(tester);
      await tester.runAsync(
        () => container.read(emergencyContactProvider.notifier).set(const EmergencyContact(name: 'Ana', phone: '+40 722 000 000')),
      );
      await say(tester, 'mi-e rău');
      expect(find.text('Sună: Ana'), findsOneWidget);
      await say(tester, 'da, trimite');
      expect(calls.single, startsWith('launch sms:+40722000000?body='));
      await tapText(tester, 'Sună la 112');
      expect(calls.last, 'launch tel:112');
    });

    test('răspunsurile la „Ești bine?”', () {
      HelpAnswer? answer(String s) => parseHelpAnswer(s, language: 'ro');
      expect(answer('sună la 112'), HelpAnswer.ambulance);
      expect(answer('cheamă ambulanța'), HelpAnswer.ambulance);
      expect(answer('da, trimite'), HelpAnswer.message);
      expect(answer('trimite mesajul'), HelpAnswer.message);
      expect(answer('sună-o pe Ana'), HelpAnswer.call);
      expect(answer('sunt bine'), HelpAnswer.fine);
      expect(answer('da'), HelpAnswer.fine);
      expect(answer('nu'), isNull);
      expect(answer('nu mă simt bine'), isNull);
    });
  });

  group('testele și paginile', () {
    testWidgets('testul vocal se deschide direct', (tester) async {
      await open(tester, ['începe testul vocal']);
      expect(find.byType(VoiceTestScreen), findsOneWidget);
    });

    testWidgets('testul de tremor fără mănușă propune ce merge cu telefonul', (tester) async {
      await open(tester, ['începe testul de tremor']);
      expect(find.text('Pentru testul de tremor ai nevoie de mănușă.'), findsOneWidget);
      await tapText(tester, 'Tapping pe ecran');
      expect(find.byType(TestRunnerScreen), findsOneWidget);
    });

    testWidgets('„arată-mi ziua de azi” deschide Istoricul pe zi', (tester) async {
      await open(tester, ['arată-mi ziua de azi']);
      expect(find.byType(AssistantScreen), findsNothing);
      expect(ProviderScopeContainer.of(tester).read(patientTabProvider), Tabs.history);
      expect(find.textContaining('Azi · '), findsOneWidget);
    });

    testWidgets('o întrebare dictată ajunge pe pagina consultației', (tester) async {
      await open(tester, ['notează o întrebare pentru medic']);
      expect(find.text('Spune întrebarea.'), findsOneWidget);
      expect(speech.dictation, isTrue);
      await say(tester, 'dacă am voie să conduc');
      expect(find.text('Am notat întrebarea.'), findsOneWidget);
      await tapText(tester, 'Vezi pagina consultației');
      expect(find.byType(ConsultationScreen), findsOneWidget);
      expect(find.text('Dacă am voie să conduc?'), findsOneWidget);
    });

    testWidgets('la „Spune întrebarea”, „anulează” și „am nevoie de ajutor” nu devin întrebări', (tester) async {
      Future<int> questions() async => (await tester.runAsync(() => db.doctorQuestions(userId: 'p-ion')))!.length;
      await open(tester, ['notează o întrebare pentru medic', 'anulează']);
      expect(find.text('Bine, am renunțat.'), findsOneWidget);
      expect(await questions(), 0);
      await open(tester, ['notează o întrebare pentru medic', 'am nevoie de ajutor']);
      expect(find.text('Ești bine?'), findsOneWidget);
      await open(tester, ['notează o întrebare pentru medic', 'de ce mi-e rău după pastila de dimineață']);
      expect(find.text('Am notat întrebarea.'), findsOneWidget);
      expect(await questions(), 1);
    });

    testWidgets('fiecare rând din listă duce undeva', (tester) async {
      for (final example in AssistantExample.values) {
        await open(tester, [SpeechIssue.silence], medicines: [madopar()]);
        await tapText(tester, example.title);
        expect(speech.listening, isFalse, reason: '${example.name}: o apăsare nu pornește microfonul');
        expect(find.text('Nu am auzit nimic.'), findsNothing, reason: example.name);
      }
    });
  });

  testWidgets('răspunde cu voce cui vorbește, iar difuzorul se poate opri', (tester) async {
    final spoken = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('flutter_tts'), (
      call,
    ) async {
      if (call.method == 'speak') spoken.add('${call.arguments is Map ? (call.arguments as Map)['text'] : call.arguments}');
      return call.method == 'getVoices' ? <Object>[] : 1;
    });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('flutter_tts'),
        null,
      ),
    );
    await open(tester, ['am luat Madopar'], medicines: [madopar()]);
    expect(spoken.single, contains('Bifez?'));
    expect(speech.listening, isTrue, reason: 'după întrebare ascultă răspunsul');
    await tester.tap(find.byTooltip('Oprește vocea asistentului'));
    await settle(tester);
    await say(tester, 'da');
    expect(spoken, hasLength(1));
  });
}

/// Containerul de stări al aplicației din test.
abstract final class ProviderScopeContainer {
  static ProviderContainer of(WidgetTester tester) =>
      ProviderScope.containerOf(tester.element(find.byType(Navigator).first), listen: false);
}
