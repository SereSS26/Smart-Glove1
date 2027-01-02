import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:manusa_app/core/contract.dart';
import 'package:manusa_app/core/glove_source.dart';
import 'package:manusa_app/core/live_packet.dart';
import 'package:manusa_app/core/tests.dart';
import 'package:manusa_app/core/widgets.dart';
import 'package:manusa_app/data/clinic_repository.dart';
import 'package:manusa_app/data/emergency_contact.dart';
import 'package:manusa_app/data/medication_repository.dart';
import 'package:manusa_app/data/medications.dart';
import 'package:manusa_app/data/safety_event.dart';
import 'package:manusa_app/data/simulated_glove.dart';
import 'package:manusa_app/features/calibrate/calibrate_screen.dart';
import 'package:manusa_app/features/connect/connect_screen.dart';
import 'package:manusa_app/features/reminders/reminders_screen.dart';
import 'package:manusa_app/features/report_preview_screen.dart';
import 'package:manusa_app/features/settings/emergency_contact_screen.dart';
import 'package:manusa_app/features/tests/test_picker_screen.dart';
import 'package:manusa_app/features/tests/test_runner_screen.dart';
import 'package:manusa_app/services/phone_settings.dart';
import 'package:manusa_app/services/report_service.dart';
import 'package:manusa_app/state/providers.dart';
import 'package:manusa_app/state/reminder_providers.dart';
import 'package:manusa_app/ui/ui.dart';
import 'package:printing/printing.dart';

import 'helpers.dart';

/// O mănușă care primește comenzile, dar nu simte nicio calibrare, sau nu le primește deloc ([deaf]).
class _StubbornGlove extends SimulatedGlove {
  _StubbornGlove() : super(calibrated: false);
  bool deaf = false;

  @override
  Future<bool> send(ControlCommand command, [int value = 0]) async => !deaf;
}

/// Ora 12, într-o zi anume.
class _Noon extends Clock {
  @override
  DateTime build() => DateTime(2026, 11, 21, 12);
}

class _Report implements PrintableReport {
  @override
  String get title => 'Raport';
  @override
  String get subtitle => 'Ion Popescu · 16 – 22 noiembrie';
  @override
  bool get hasCsv => true;
  @override
  Future<Uint8List> build() async => Uint8List(0);
  @override
  Future<void> share({required bool pdf}) async {}
}

void main() {
  setUpAll(loadFonts);

  ProviderContainer container(WidgetTester tester) => ProviderScope.containerOf(tester.element(find.byType(Navigator).first));

  Future<void> open(WidgetTester tester, Widget screen) async {
    unawaited(tester.state<NavigatorState>(find.byType(Navigator).first).push(MaterialPageRoute<void>(builder: (_) => screen)));
    await settle(tester);
  }

  Future<void> back(WidgetTester tester) async {
    await tester.binding.handlePopRoute();
    await settle(tester);
  }

  testWidgets('prima pornire: înapoi la orice pas, contactul se păstrează, apoi se deschide Live', (tester) async {
    await pumpApp(
      tester,
      auth: FakeAuth(current: FakeAuth.patient),
      prefs: {'onboardingDone': false, 'source': 'ble'},
      overrides: [bleProvider.overrideWithValue(FakeBle()), phoneSettingsProvider.overrideWithValue(const FakePhone(Access.granted))],
    );
    expect(find.text('Bun venit'), findsOneWidget);
    await tapText(tester, 'Începem');
    expect(find.text('Pasul 2 din 5'), findsOneWidget);
    await tester.tap(find.byTooltip('Înapoi'));
    await settle(tester);
    expect(find.text('Bun venit'), findsOneWidget);
    await tapText(tester, 'Începem');
    await tapText(tester, 'Mai târziu');
    expect(find.text('Medicamente și remindere'), findsOneWidget);
    await back(tester);
    expect(find.text('Mănușa ta'), findsOneWidget, reason: 'gestul „înapoi” al telefonului merge ca butonul de pe ecran');
    await tapText(tester, 'Mai târziu');
    await tapText(tester, 'Mai târziu');

    await tapText(tester, 'Salvează și continuă');
    expect(find.text('Scrie numărul de telefon al persoanei.'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'Maria');
    await tester.enterText(find.byType(TextField).last, '+40 722 000 000');
    await tapText(tester, 'Salvează și continuă');
    expect(container(tester).read(emergencyContactProvider)?.phone, '+40 722 000 000');

    expect(find.text('Codul pentru medic'), findsWidgets);
    expect(find.text(FakeAuth.patient.code!), findsOneWidget);
    await tester.tap(find.byType(GradientButton).last);
    await settle(tester);
    expect(find.byType(AppTabBar), findsOneWidget);
    expect(container(tester).read(settingsProvider).onboardingDone, isTrue);
  });

  testWidgets('o doză sărită din greșeală se pune la loc; în browser, amânarea nu promite o notificare', (tester) async {
    final db = (await tester.runAsync(openTestDatabase))!;
    await tester.runAsync(
      () =>
          MedicationRepository(db.raw)
              .save(Medication(name: 'Madopar', strength: '250 mg', times: const ['09:00', '12:00'], createdAt: DateTime(2026, 11, 1))),
    );
    await pumpApp(tester, database: db, prefs: {'authUserId': 'p-ion'}, overrides: [clockProvider.overrideWith(() => _Noon())]);
    await open(tester, const RemindersScreen());
    Future<void> skip() async {
      await tapText(tester, 'Sar peste');
      expect(find.text('sărit'), findsOneWidget);
      expect(find.text('Am notat: Madopar 250 mg, sărit.'), findsOneWidget);
    }

    await skip();
    await tester.tap(find.text('Anulează'));
    await settle(tester);
    expect(find.text('nebifat'), findsOneWidget);
    await skip();
    await tester.pump(const Duration(seconds: 6)); // Mesajul a dispărut: se atinge chiar rândul.
    await tapText(tester, 'sărit');
    expect(find.text('nebifat'), findsOneWidget);

    await tapText(tester, 'Amână 10 min');
    expect(find.textContaining('Am notat: Madopar 250 mg, amânat până la'), findsOneWidget);
  });

  testWidgets('cu mănușa simulată, contul adevărat primește tapping-ul pe ecran; exemplul, pe cel cu mănușa', (tester) async {
    for (final (prefs, auth, kind) in [
      (const <String, Object>{}, FakeAuth(current: FakeAuth.patient), TestKind.tappingScreen),
      (const {'authUserId': 'p-ion'}, null, TestKind.tappingGlove),
    ]) {
      await pumpApp(tester, prefs: prefs, auth: auth, database: await tester.runAsync(openTestDatabase));
      final app = container(tester);
      expect(app.read(connectionProvider), GloveConnection.connected);
      expect(app.read(tappingTestProvider), kind);
    }
  });

  testWidgets('tapping-ul pe ecran, într-un cont adevărat fără mănușă, e o măsurătoare adevărată și intră în raport', (tester) async {
    final db = (await tester.runAsync(openTestDatabase))!;
    await pumpApp(
      tester,
      database: db,
      auth: FakeAuth(current: FakeAuth.patient),
    );
    expect(container(tester).read(settingsProvider).demoMode, isTrue, reason: 'în browser, mănușa e simulată');
    await open(tester, const TestRunnerScreen(tests: [TestKind.tappingScreen]));
    await tapText(tester, 'Încep');
    await tester.pump(const Duration(seconds: 4));
    for (var i = 0; i < 10; i++) {
      await tester.tap(find.bySemanticsLabel(i.isEven ? 'Cercul din stânga' : 'Cercul din dreapta'));
      await tester.pump(const Duration(milliseconds: 300));
    }
    await tester.pump(const Duration(seconds: 20));
    await settle(tester);
    await tapText(tester, 'Vezi rezultatul');
    await tapText(tester, 'Salvează');

    final session = (await tester.runAsync(() => db.sessions(simulated: false)))!.single;
    expect((session.test, session.simulated), (TestKind.tappingScreen, false));
    expect(
      (await tester.runAsync(() => db.samples(session.id)))!,
      isEmpty,
      reason: 'datele mănușii simulate nu intră într-un test adevărat',
    );
    expect((session.avgIndex, session.avgFrequency), (0, null));
    expect(find.textContaining('mod demonstrativ'), findsNothing);
    final record = (await tester.runAsync(
      () => localRecord(
        db,
        patient: ClinicPatient(id: FakeAuth.patient.id, name: 'Ana', age: 0, diagnosis: ''),
        from: DateTime.now().subtract(const Duration(days: 1)),
        to: DateTime.now().add(const Duration(days: 1)),
        simulated: true,
      ),
    ))!;
    expect((record.tapping.length, record.samples.length), (1, 0), reason: 'medicul vede testul, nu un tremor inventat');
    expect(record.simulated, isFalse);
  });

  testWidgets('pagina PDF lasă loc documentului și cu telefonul culcat, și cu text foarte mare', (tester) async {
    await pumpApp(tester, prefs: {'authUserId': 'p-ion'});
    await open(tester, ReportPreviewScreen(report: _Report()));
    for (final (size, text) in [
      (const Size(402, 874), 1.0),
      (const Size(874, 402), 1.0),
      (const Size(320, 568), 2.0),
      (const Size(568, 320), 2.0),
    ]) {
      setPhone(tester, size: size, textScale: text);
      await settle(tester);
      expect(tester.takeException(), isNull, reason: '$size');
      expect(tester.getSize(find.byType(PdfPreview)).height, greaterThan(size.height * 0.5), reason: '$size');
      final send = find.widgetWithText(OutlineBigButton, 'Trimite datele ca CSV');
      await tester.ensureVisible(send);
      await settle(tester, times: 3);
      expect(send.hitTestable(), findsOneWidget, reason: '$size');
    }
  });

  testWidgets('legarea mănușii: caută, alege din listă, acceptă asocierea, primește date', (tester) async {
    final ble = FakeBle();
    await pumpApp(
      tester,
      prefs: {'source': 'ble', 'authUserId': 'p-ion'},
      overrides: [bleProvider.overrideWithValue(ble), phoneSettingsProvider.overrideWithValue(const FakePhone(Access.granted))],
    );
    await open(tester, const ConnectScreen());
    expect(find.text('Nicio mănușă legată încă'), findsOneWidget);
    await tester.tap(find.widgetWithText(GradientButton, 'Caută mănușa'));
    await settle(tester);
    ble.radio.add(BleStatus.ready);
    await settle(tester, times: 3);
    ble.scan.add(
      DiscoveredDevice(
        id: 'G1',
        name: 'Manusa-A1F3',
        serviceData: const {},
        manufacturerData: Uint8List(0),
        rssi: -52,
        serviceUuids: const [],
      ),
    );
    await settle(tester, times: 3);
    await tapText(tester, 'Manusa-A1F3');
    ble.radio.add(BleStatus.ready);
    await settle(tester, times: 3);
    expect(ble.connects, 1);
    ble.linkUp();
    await settle(tester, times: 3);
    expect(find.text('Mănușa e conectată'), findsNothing, reason: 'fără date, legătura nu e gata');
    for (var i = 0; i < 2; i++) {
      ble.data(const [1, 40, 55, 255, 255, 255, 48, 0, 0x34, 0, 34, 0, 80, 3]);
      await settle(tester, times: 2);
    }
    expect(find.text('Mănușa e conectată'), findsOneWidget);
    expect(container(tester).read(settingsProvider).lastDeviceId, 'G1');
  });

  testWidgets('mesajul „Conectează” duce la conectare și după ce pagina cu testele s-a închis', (tester) async {
    await pumpApp(
      tester,
      prefs: {'source': 'ble', 'authUserId': 'p-ion'},
      overrides: [bleProvider.overrideWithValue(FakeBle()), phoneSettingsProvider.overrideWithValue(const FakePhone(Access.granted))],
    );
    await open(tester, const TestPickerScreen());
    await tapText(tester, 'Tremor în repaus');
    await back(tester);
    expect(find.byType(TestPickerScreen), findsNothing);
    await tester.tap(find.widgetWithText(SnackBarAction, 'Conectează'));
    await settle(tester);
    expect(tester.takeException(), isNull);
    expect(find.byType(ConnectScreen), findsOneWidget);
  });

  testWidgets('permisiunea refuzată explică ce lipsește și duce la setări', (tester) async {
    await pumpApp(
      tester,
      prefs: {'source': 'ble', 'authUserId': 'p-ion'},
      overrides: [bleProvider.overrideWithValue(FakeBle()), phoneSettingsProvider.overrideWithValue(const FakePhone(Access.blocked))],
    );
    await open(tester, const ConnectScreen());
    expect(find.text('Aplicația are nevoie de Bluetooth'), findsOneWidget);
    expect(find.widgetWithText(GradientButton, 'Deschide setările'), findsOneWidget);
  });

  testWidgets('calibrarea merge pas cu pas până la capăt', (tester) async {
    await pumpApp(tester, prefs: {'authUserId': 'p-ion'});
    await open(tester, const CalibrateScreen());
    for (final button in ['Salvează „mână deschisă”', 'Salvează „pumn”', 'Calibrează giroscopul']) {
      await tapText(tester, button);
      await settle(tester, times: 50);
    }
    expect(find.text('Calibrare gata'), findsOneWidget);
    expect(container(tester).read(settingsProvider).lastCalibration, isNotNull);
  });

  testWidgets('calibrarea nereușită spune ce să faci și nu trece mai departe', (tester) async {
    final glove = _StubbornGlove();
    await pumpApp(
      tester,
      prefs: {'authUserId': 'p-ion'},
      overrides: [
        gloveSourceProvider.overrideWith((ref) {
          ref.onDispose(glove.dispose);
          unawaited(glove.retry());
          return glove;
        }),
      ],
    );
    await open(tester, const CalibrateScreen());
    await tapText(tester, 'Salvează „mână deschisă”');
    await settle(tester, times: 50);
    await tapText(tester, 'Salvează „pumn”');
    await settle(tester, times: 70);
    expect(find.text('Nu am simțit degetele îndoindu-se. Strânge pumnul și încearcă din nou.'), findsOneWidget);
    expect(find.text('Pasul 2 din 3'), findsOneWidget);
    glove.deaf = true;
    await tapText(tester, 'Salvează „pumn”');
    expect(find.text('Mănușa nu a confirmat. Verifică conexiunea și încearcă din nou.'), findsOneWidget);
    expect(container(tester).read(settingsProvider).lastCalibration, isNull);
  });

  testWidgets('contactul de urgență: nesalvat se întreabă, salvat se poate șterge', (tester) async {
    await pumpApp(tester, prefs: {'authUserId': 'p-ion'});
    await open(tester, const EmergencyContactScreen());
    await tester.enterText(find.byType(TextField).first, 'Maria Popescu');
    await tester.enterText(find.byType(TextField).last, '0722');
    await tapText(tester, 'Salvează contactul');
    expect(find.text('Scrie numărul de telefon al persoanei.'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, '0722 000 000');
    await tester.pump();
    await back(tester);
    expect(find.byType(AlertDialog), findsOneWidget, reason: 'ce s-a scris nu se pierde fără întrebare');
    await tester.tap(find.text('Rămân aici'));
    await settle(tester);
    await tapText(tester, 'Salvează contactul');
    expect(find.byType(EmergencyContactScreen), findsNothing);
    expect(container(tester).read(emergencyContactProvider)?.name, 'Maria Popescu');

    await open(tester, const EmergencyContactScreen());
    await tapText(tester, 'Șterge contactul');
    await tapText(tester, 'Șterge');
    expect(container(tester).read(emergencyContactProvider), isNull);
  });

  group('impactul', () {
    Future<Future<List<SafetyEvent>> Function()> fall(WidgetTester tester) async {
      final db = await pumpApp(tester, prefs: {'authUserId': 'p-ion'}, overrides: [liveProvider.overrideWith(_Live.new)]);
      (container(tester).read(liveProvider.notifier) as _Live).fall();
      await settle(tester);
      expect(find.text('Ești bine?'), findsOneWidget);
      return () async => (await tester.runAsync(() => db.safetyEvents(simulated: true)))!;
    }

    testWidgets('se notează pe loc „fără răspuns”, apoi răspunsul omului', (tester) async {
      final events = await fall(tester);
      expect((await events()).single.outcome, SafetyOutcome.noAnswer);
      await tapText(tester, 'Sunt bine');
      expect(find.text('Ești bine?'), findsNothing);
      expect((await events()).single.outcome, SafetyOutcome.ok);
    });

    testWidgets('după 15 secunde fără răspuns, butonul de ajutor rămâne la îndemână', (tester) async {
      final events = await fall(tester);
      await tester.pump(const Duration(seconds: 1));
      for (var i = 0; i < 15; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      expect(find.text('Timpul de confirmare a expirat. Apasă mai jos pentru a trimite mesajul de ajutor.'), findsOneWidget);
      expect(find.text('Trimite alertă de ajutor'), findsOneWidget);
      await tapText(tester, 'Sunt bine');
      expect((await events()).single.outcome, SafetyOutcome.noAnswer, reason: 'răspunsul a venit prea târziu');
    });
  });
}

class _Live extends LiveNotifier {
  @override
  LiveState build() => const LiveState();

  void fall() => state = LiveState(
    stale: false,
    receivedAt: DateTime.now(),
    packet: const LivePacket(
      fingers: [30, 40],
      frequencyHz: 0,
      rmsDps: 0,
      tremorIndex: 5,
      state: HandState.rest,
      batteryPercent: 80,
      flags: GloveFlags.flexCalibrated | GloveFlags.impactDetected,
    ),
  );
}
