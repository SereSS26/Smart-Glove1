import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:manusa_app/core/contract.dart';
import 'package:manusa_app/core/live_packet.dart';
import 'package:manusa_app/data/emergency_contact.dart';
import 'package:manusa_app/data/safety_event.dart';
import 'package:manusa_app/data/simulated_glove.dart';
import 'package:manusa_app/features/calibrate/calibrate_screen.dart';
import 'package:manusa_app/features/connect/connect_screen.dart';
import 'package:manusa_app/features/settings/emergency_contact_screen.dart';
import 'package:manusa_app/services/phone_settings.dart';
import 'package:manusa_app/state/providers.dart';
import 'package:manusa_app/ui/ui.dart';

import 'helpers.dart';

/// O mănușă care primește comenzile, dar nu simte nicio calibrare, sau nu le primește deloc ([deaf]).
class _StubbornGlove extends SimulatedGlove {
  _StubbornGlove() : super(calibrated: false);
  bool deaf = false;

  @override
  Future<bool> send(ControlCommand command, [int value = 0]) async => !deaf;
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
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(container(tester).read(settingsProvider).onboardingDone, isTrue);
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
    await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextButton)));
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
