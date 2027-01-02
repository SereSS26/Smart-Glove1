import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:manusa_app/auth/auth.dart';
import 'package:manusa_app/auth/doctor_verification.dart';
import 'package:manusa_app/auth/password_recovery.dart';
import 'package:manusa_app/core/contract.dart';
import 'package:manusa_app/core/strings.dart';
import 'package:manusa_app/core/tests.dart';
import 'package:manusa_app/data/care_team.dart';
import 'package:manusa_app/data/clinic_repository.dart';
import 'package:manusa_app/data/db/app_database.dart';
import 'package:manusa_app/data/db/models.dart';
import 'package:manusa_app/data/demo_clinic.dart';
import 'package:manusa_app/data/demo_seed.dart';
import 'package:manusa_app/data/emergency_contact.dart';
import 'package:manusa_app/data/medication_repository.dart';
import 'package:manusa_app/data/medications.dart';
import 'package:manusa_app/data/prescription_parser.dart';
import 'package:manusa_app/features/assistant/assistant_screen.dart';
import 'package:manusa_app/features/assistant/assistant_widgets.dart';
import 'package:manusa_app/features/auth/confirm_email_screen.dart';
import 'package:manusa_app/features/auth/register_screen.dart';
import 'package:manusa_app/features/auth/reset_password_screen.dart';
import 'package:manusa_app/features/calibrate/calibrate_screen.dart';
import 'package:manusa_app/features/connect/connect_screen.dart';
import 'package:manusa_app/features/consultation/consultation_screen.dart';
import 'package:manusa_app/features/doctor/add_patient_screen.dart';
import 'package:manusa_app/features/doctor/patient_detail_screen.dart';
import 'package:manusa_app/features/history/charts.dart';
import 'package:manusa_app/features/history/history_screen.dart';
import 'package:manusa_app/features/history/session_detail_screen.dart';
import 'package:manusa_app/features/medications/import_text_screen.dart';
import 'package:manusa_app/features/medications/review_medications_screen.dart';
import 'package:manusa_app/features/medications/scan_screen.dart';
import 'package:manusa_app/features/reminders/add_sheet.dart';
import 'package:manusa_app/features/reminders/medication_form.dart';
import 'package:manusa_app/features/reminders/reminder_edit_screen.dart';
import 'package:manusa_app/features/reminders/reminders_screen.dart';
import 'package:manusa_app/features/reminders/time_dialog.dart';
import 'package:manusa_app/features/settings/care_code_screen.dart';
import 'package:manusa_app/features/settings/delete_account_screen.dart';
import 'package:manusa_app/features/settings/emergency_contact_screen.dart';
import 'package:manusa_app/features/settings/info_screens.dart';
import 'package:manusa_app/features/settings/privacy_screen.dart';
import 'package:manusa_app/features/settings/settings_screen.dart';
import 'package:manusa_app/features/settings/sos_dialog.dart';
import 'package:manusa_app/features/summary/summary_data.dart';
import 'package:manusa_app/features/summary/summary_screen.dart';
import 'package:manusa_app/features/tests/spiral_test_screen.dart';
import 'package:manusa_app/features/tests/test_picker_screen.dart';
import 'package:manusa_app/features/tests/test_result_screen.dart';
import 'package:manusa_app/features/tests/test_runner_screen.dart';
import 'package:manusa_app/features/tests/voice_test_screen.dart';
import 'package:manusa_app/l10n/messages.dart';
import 'package:manusa_app/services/assistant/speech_input.dart';
import 'package:manusa_app/services/biometric_auth.dart';
import 'package:manusa_app/services/history_stats.dart';
import 'package:manusa_app/services/phone_settings.dart';
import 'package:manusa_app/services/tapping.dart';
import 'package:manusa_app/services/voice/voice_analysis.dart';
import 'package:manusa_app/state/assistant_providers.dart';
import 'package:manusa_app/state/clinic_providers.dart';
import 'package:manusa_app/state/providers.dart';
import 'package:manusa_app/state/voice_providers.dart';
import 'package:manusa_app/ui/ui.dart';

import 'helpers.dart';

/// Parcurge toate ecranele aplicației, unul după altul. Îl folosesc testul de așezare (`layout_test.dart`)
/// și capturile (`tool/screenshots_test.dart`): un ecran nou se adaugă aici și e verificat în amândouă.
class Walkthrough {
  Walkthrough(
    this.tester,
    this.visit, {
    this.size = const Size(411, 914),
    this.textScale = 1,
    this.language = 'ro',
    this.brightness = Brightness.light,
  });

  final WidgetTester tester;

  /// Se cheamă pe fiecare ecran, după ce s-a așezat.
  final Future<void> Function(String name) visit;
  final Size size;
  final double textScale;
  final String language;
  final Brightness brightness;

  static const _patient = {'authUserId': 'p-ion'};

  Future<AppDatabase> _app({
    Map<String, Object> prefs = const {},
    AuthRepository? auth,
    AppDatabase? database,
    List<Override> overrides = const [],
  }) => pumpApp(
    tester,
    prefs: {'appearance': brightness.name, 'rem.exactAsked': true, ...prefs},
    auth: auth,
    database: database,
    size: size,
    textScale: textScale,
    language: language,
    overrides: overrides,
  );

  Future<AppDatabase> _history() async => (await tester.runAsync(() async {
    await UiMessages.load(language); // Exemplele demonstrative se scriu în limba aleasă.
    final db = await openTestDatabase();
    await fillDemoHistory(db, days: 40);
    return db;
  }))!;

  NavigatorState get _navigator => tester.state<NavigatorState>(find.byType(Navigator).first);
  BuildContext get _context => _navigator.context;
  ProviderContainer get _container => ProviderScope.containerOf(_context);

  Future<void> _tab(int index, String name) async {
    await tester.tap(find.byKey(ValueKey('fila $index')));
    await settle(tester);
    await visit(name);
  }

  /// Coboară cu un ecran, arată ce urmează, apoi se întoarce sus.
  Future<void> _further(String name) async {
    for (final position in scrollPositions()) {
      position.jumpTo(min(size.height * 0.72, position.maxScrollExtent));
    }
    await tester.pump(const Duration(milliseconds: 1500));
    await visit(name);
    for (final position in scrollPositions()) {
      position.jumpTo(0);
    }
    await tester.pump(const Duration(milliseconds: 400));
  }

  /// Deschide o pagină din fila Rezumat, ca din cartonașul ei de sus.
  Future<void> _topic(SummaryTopic topic, String name) async {
    _container.read(summaryTopicProvider.notifier).open(topic);
    // Destul cât să dispară și linia derulării.
    await settle(tester, times: 16);
    await visit(name);
  }

  /// Deschide [screen] peste aplicație, îl arată, face pașii din [then], apoi iese din el.
  Future<void> _page(String name, Widget screen, {Future<void> Function()? then}) async {
    unawaited(_navigator.push(MaterialPageRoute<void>(builder: (_) => screen)));
    await settle(tester);
    await visit(name);
    await then?.call();
    await _goBack(name);
  }

  /// Iese ca un om: butonul înapoi de pe ecran, apoi „Renunț” dacă aplicația întreabă.
  /// Un ecran fără ieșire la vedere sau cu un buton prea mic oprește testul.
  Future<void> _goBack(String name) async {
    for (var i = 0; i < 4 && _navigator.canPop(); i++) {
      for (final position in scrollPositions()) {
        position.jumpTo(0);
      }
      await tester.pump(const Duration(milliseconds: 400));
      final back = find.byTooltip(tr('Înapoi')).hitTestable();
      expect(back, findsOneWidget, reason: '$name nu are buton înapoi la vedere');
      expect(tester.getSize(back).shortestSide, greaterThanOrEqualTo(56), reason: '$name are butonul înapoi prea mic');
      await tester.tap(back);
      await settle(tester, times: 4);
      final confirm = find.descendant(of: find.byType(AlertDialog), matching: find.byType(FilledButton));
      if (confirm.evaluate().isNotEmpty) {
        await visit('${name}_intrebare');
        await tester.tap(confirm);
        await settle(tester, times: 4);
      }
    }
    expect(_navigator.canPop(), isFalse, reason: '$name nu se închide din butonul înapoi');
  }

  Future<void> _sheet(String name, void Function() open) async {
    open();
    await settle(tester);
    await visit(name);
    _navigator.popUntil((route) => route.isFirst);
    await settle(tester, times: 5);
  }

  /// Apasă pe primul element găsit, după ce derulează până la el: listele construiesc doar ce e aproape de ecran.
  Future<void> _tap(Finder matches) async {
    for (var i = 0; i < 40 && matches.evaluate().isEmpty; i++) {
      for (final position in scrollPositions()) {
        position.jumpTo(min(position.pixels + 200, position.maxScrollExtent));
      }
      await tester.pump(const Duration(milliseconds: 50));
    }
    final finder = matches.first;
    // Ca un om: derulează doar dacă nu se vede deja.
    if (finder.hitTestable().evaluate().isEmpty) await tester.ensureVisible(finder);
    await tester.pump(const Duration(milliseconds: 400));
    // O alertă de jos poate acoperi butonul câteva secunde.
    for (var i = 0; i < 40 && finder.hitTestable().evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    await tester.tap(finder);
    await settle(tester);
  }

  /// Autentificarea, contul nou, resetarea parolei, verificarea medicului, blocarea.
  Future<void> account() async {
    await _app(auth: FakeAuth());
    await visit('cont_01_intrare_pacient');
    await _tap(find.text(tr('Personal medical')));
    await visit('cont_02_intrare_medic');
    await _page(
      'cont_03_cont_nou_pacient',
      const RegisterScreen(),
      then: () async {
        await _tap(find.text(tr('Creează contul')));
        await visit('cont_04_cont_nou_greseala');
      },
    );
    await _page('cont_05_cont_nou_medic', const RegisterScreen(medicalStaff: true));
    await _page('cont_06_confirma_adresa', const ConfirmEmailScreen(email: 'ana.radu@exemplu.ro'));
    await _page('cont_07_reseteaza_parola', const ResetPasswordScreen(email: 'ana.radu@exemplu.ro'));

    final tracker = _Recovering();
    await _app(auth: FakeAuth(), overrides: [passwordRecoveryBootstrapProvider.overrideWithValue(tracker)]);
    await visit('cont_08_parola_noua');

    for (final (name, request) in [
      ('cont_09_verificare', null),
      ('cont_10_verificare_trimisa', _request),
      ('cont_11_verificare_respinsa', _rejected),
    ]) {
      await _app(
        auth: FakeAuth(current: FakeAuth.pending),
        overrides: [doctorVerificationProvider.overrideWithValue(_Verification(request))],
      );
      await visit(name);
    }

    await _app(
      prefs: {..._patient, 'auth.biometricLock:p-ion': true},
      overrides: [biometricServiceProvider.overrideWithValue(_NoFinger())],
    );
    await visit('cont_12_blocare');
  }

  static const _request = DoctorRequest(
    fullName: 'Mihai Stan',
    specialty: 'Neurologie',
    clinic: 'Spitalul Clinic Județean de Urgență Timișoara',
    licenseRef: 'A12345',
  );
  static const _rejected = DoctorRequest(
    fullName: 'Mihai Stan',
    specialty: 'Neurologie',
    clinic: 'Clinica Exemplu',
    licenseRef: 'A1',
    status: DoctorRequestStatus.rejected,
    note: 'Codul de parafă nu e complet.',
  );

  /// Prima pornire a unui pacient cu cont.
  Future<void> onboarding() async {
    await _app(
      prefs: {'onboardingDone': false, 'source': 'ble'},
      auth: FakeAuth(current: FakeAuth.patient),
      overrides: [bleProvider.overrideWithValue(FakeBle())],
    );
    await visit('pornire_1_bun_venit');
    await _tap(find.text(tr('Începem')));
    await visit('pornire_2_manusa');
    await _tap(find.text(tr('Mai târziu')));
    await visit('pornire_3_remindere');
    await _tap(find.text(tr('Mai târziu')));
    await visit('pornire_4_contact');
    await _tap(find.text(tr('Mai târziu')));
    await visit('pornire_5_cod');
  }

  /// Filele pacientului și tot ce se deschide din ele.
  Future<void> patient() async {
    final db = await _history();
    await _app(prefs: _patient, database: db);
    await visit('pacient_01_rezumat');
    await _further('pacient_01_rezumat_jos');
    await _topic(SummaryTopic.tremor, 'pacient_01a_tremor');
    await _further('pacient_01a_tremor_jos');
    await _topic(SummaryTopic.doses, 'pacient_01b_doze');
    await _topic(SummaryTopic.voice, 'pacient_01c_voce');
    await _topic(SummaryTopic.tapping, 'pacient_01d_tapping');
    await _tab(1, 'pacient_02_istoric');
    // Un grafic atins arată valoarea zilei; eticheta dispare singură.
    final chart = find.byType(IndexBarChart);
    await Scrollable.ensureVisible(tester.element(chart), alignment: 0.5);
    await settle(tester, times: 12);
    await tester.tapAt(tester.getRect(chart).centerLeft + const Offset(60, 0));
    await settle(tester, times: 3);
    await visit('pacient_02_istoric_atins');
    await tester.pump(const Duration(seconds: 5));
    await _tap(find.byIcon(Symbols.lightbulb_rounded));
    await visit('pacient_02_observatii');
    _navigator.popUntil((route) => route.isFirst);
    await settle(tester, times: 5);
    await _tab(2, 'pacient_03_exploreaza');
    await _further('pacient_03_exploreaza_jos');
    await tester.enterText(find.byType(TextField), tr('Voce'));
    await settle(tester, times: 3);
    await visit('pacient_03_cautare');
    await tester.enterText(find.byType(TextField), '');
    await settle(tester, times: 3);
    await _page('pacient_04_medicamente', const RemindersScreen(), then: () => _further('pacient_04_medicamente_jos'));
    await _page('pacient_04_setari', const SettingsScreen());

    await _page('pacient_05_sesiuni', const SessionsScreen(period: Period.month, offset: 0));
    final sessions = (await tester.runAsync(() => db.sessions(simulated: true)))!;
    SessionRecord latest(SessionKind kind) => sessions.firstWhere((s) => s.kind == kind);
    await _page('pacient_06_sesiune', SessionDetailScreen(sessionId: latest(SessionKind.free).id));
    await _page('pacient_07_evaluare', SessionDetailScreen(sessionId: latest(SessionKind.assessment).id));
    final voice = (await tester.runAsync(
      () => db.raw.rawQuery("SELECT session_id FROM test_results WHERE test = 'voice' ORDER BY started_at DESC LIMIT 1"),
    ))!;
    await _page('pacient_08_test_vocal_salvat', SessionDetailScreen(sessionId: voice.single['session_id']! as int));

    final repo = MedicationRepository(db.raw, userId: AppDatabase.localPatient);
    final med = (await tester.runAsync(repo.medications))!.first;
    await _sheet('pacient_10_adauga', () => showAddSheet(_context));
    await _page('pacient_11_medicament_nou', const MedicationEditScreen());
    await _page('pacient_12_medicament', MedicationEditScreen(medication: med));
    await _page('pacient_13_reminder', const ReminderEditScreen());
    await _sheet('pacient_13a_ora', () => unawaited(pickTime(_context, '08:00')));
    await _page('pacient_14_scaneaza', const ScanScreen());
    await _page('pacient_15_text', const ImportTextScreen(initial: 'Madopar 250 mg 1 cp de 3 ori pe zi'));
    await _page(
      'pacient_16_verifica',
      ReviewMedicationsScreen(found: parsePrescription('Madopar 250 mg 1-1-1 (100)\nRivotril 0,5 mg ½ cp la culcare')),
    );
    await _sheet('pacient_17_cumparat', () => showBuySheet(_context, _ref, med));

    await _page('pacient_20_conectare_demo', const ConnectScreen());
    await _page('pacient_21_calibrare', const CalibrateScreen());
    await _page('pacient_22_instructiuni', const InstructionsScreen());
    await _page('pacient_23_despre', const AboutScreen());
    await _page('pacient_24_datele_mele', const PrivacyScreen());
    await _page('pacient_25_cod', const CareCodeScreen());
    await _page('pacient_26_contact', const EmergencyContactScreen());
    await _page('pacient_27_sterge_demo', const DeleteAccountScreen());
    await _sheet(
      'pacient_28_sos',
      () => showSosCheckDialog(
        _context,
        contact: const EmergencyContact(name: 'Maria Popescu', phone: '+40 722 000 000'),
        patientName: 'Ion Popescu',
      ),
    );

    // Contul adevărat are în plus sincronizarea, codul cu medicii și ștergerea contului.
    await _app(
      auth: FakeAuth(current: FakeAuth.patient),
      prefs: {'source': 'ble', 'lastDeviceId': 'G1', 'lastDeviceName': 'Manusa-A1F3'},
      overrides: [
        bleProvider.overrideWithValue(FakeBle()),
        phoneSettingsProvider.overrideWithValue(const FakePhone(Access.granted)),
        careTeamProvider.overrideWithValue(_CareTeam()),
      ],
    );
    await visit('pacient_30_rezumat_gol');
    await _topic(SummaryTopic.tremor, 'pacient_30a_fara_manusa');
    await _topic(SummaryTopic.doses, 'pacient_30b_fara_doze');
    await _topic(SummaryTopic.voice, 'pacient_30c_fara_voce');
    await _topic(SummaryTopic.tapping, 'pacient_30d_fara_tapping');
    await _tab(1, 'pacient_31_istoric_gol');
    await _tab(2, 'pacient_32_exploreaza_gol');
    await _page('pacient_32_medicamente_gol', const RemindersScreen());
    await _page('pacient_33_setari_cont', const SettingsScreen());
    await _page('pacient_34_cod_cu_medici', const CareCodeScreen());
    await _page('pacient_35_sterge_contul', const DeleteAccountScreen());

    // Abia a început: câte unul din fiecare. Un rând singur nu arată și nu se citește la fel ca într-o listă.
    final first = (await tester.runAsync(openTestDatabase))!..userId = FakeAuth.patient.id;
    final start = DateTime.now().subtract(const Duration(minutes: 5)), end = start.add(const Duration(seconds: 20));
    final tapping = (await tester.runAsync(() async {
      final med = Medication(name: 'Propranolol', times: const ['23:59'], dose: 0, stock: -1, createdAt: start);
      await MedicationRepository(first.raw, userId: FakeAuth.patient.id).save(med);
      final id = await first.startSession(at: start, activity: HandState.rest, simulated: false, kind: SessionKind.test);
      await first.addTestResult(
        id,
        TestResultRecord(
          test: TestKind.tappingScreen.id,
          startedAt: start,
          endedAt: end,
          value: 5.8,
          metrics: const {'taps': 116, 'rate': 5.8, 'amplitude': 0, 'regularity': 0.05, 'fatigue': 0.02, 'misses': 0},
        ),
      );
      await first.finishSession(id, at: end);
      return id;
    }))!;
    await _app(
      auth: FakeAuth(current: FakeAuth.patient),
      database: first,
    );
    await visit('pacient_40_rezumat_inceput');
    await _tab(1, 'pacient_41_istoric_inceput');
    await _tab(2, 'pacient_42_exploreaza_inceput');
    await _page('pacient_43_medicamente_inceput', const RemindersScreen());
    await _page('pacient_44_sesiuni_inceput', const SessionsScreen.all());
    await _page('pacient_45_tapping_salvat', SessionDetailScreen(sessionId: tapping));
    await _page('pacient_46_consultatia_inceput', const ConsultationScreen());
  }

  /// Asistentul: ascultarea, confirmările, refuzurile și butoanele de ajutor, apoi pagina de consultație.
  Future<void> assistant() async {
    final db = await _history();
    final speech = FakeSpeech();
    await _app(prefs: _patient, database: db, overrides: [speech.provider]);
    Future<void> hear(Object heard) async {
      speech.hear(heard);
      await settle(tester);
    }

    Future<void> ask(String name, Object heard, {Future<void> Function()? then}) => _page(
      name,
      const AssistantScreen(listen: true),
      then: () async {
        await hear(heard);
        await visit('${name}_raspuns');
        await then?.call();
      },
    );

    await _tab(2, 'asistent_00_bara');
    await _sheet('asistent_01_acord', () => unawaited(askDictationConsent(_context)));
    await tester.runAsync(() => _container.read(dictationConsentProvider.notifier).set(true));
    await _page('asistent_02_pornire', const AssistantScreen());
    await _page(
      'asistent_03_asculta',
      const AssistantScreen(listen: true),
      then: () async {
        speech.partial(AssistantExample.dose.phrase);
        await tester.pump();
        await visit('asistent_04_aude');
        await hear(AssistantExample.dose.phrase);
        await visit('asistent_05_doza');
      },
    );
    await ask(
      'asistent_06_neinteles',
      'xyz',
      then: () async {
        await hear('xyz');
        await visit('asistent_06_lista');
      },
    );
    await _page(
      'asistent_07_alege',
      const AssistantScreen(),
      then: () async {
        await _tap(find.text(AssistantExample.dose.title));
        await visit('asistent_08_bifez');
      },
    );
    await ask('asistent_10_stare', AssistantExample.state.phrase);
    await ask('asistent_11_ajutor', AssistantExample.help.phrase);
    await _page(
      'asistent_12_medicament',
      const AssistantScreen(listen: true),
      then: () async {
        await hear(AssistantExample.medicine.phrase);
        await visit('asistent_13_verifica');
      },
    );
    await ask('asistent_14_fara_microfon', SpeechIssue.blocked);
    await _page(
      'asistent_15_scrie',
      const AssistantScreen(),
      then: () async {
        await _tap(find.text(tr('Scriu')));
        await visit('asistent_16_camp');
        await _tap(find.text(AssistantExample.test.title));
      },
    );
    await ask(
      'asistent_17_intrebare',
      AssistantExample.question.phrase,
      then: () async {
        await hear(tr('de exemplu: pot să beau cafea?').split(RegExp('[:：]')).last.trim());
        await visit('asistent_18_notata');
      },
    );

    await _page('consultatie_1_pagina', const ConsultationScreen());
    await _sheet('consultatie_2_intrebare', () => unawaited(editQuestion(_context, _ref)));
  }

  /// Legarea mănușii prin Bluetooth, cu fiecare problemă posibilă.
  Future<void> connection() async {
    Future<FakeBle> open(Access access, {bool known = false}) async {
      final ble = FakeBle();
      await _app(
        prefs: {
          ..._patient,
          'source': 'ble',
          if (known) ...{'lastDeviceId': 'G1', 'lastDeviceName': 'Manusa-A1F3'},
        },
        overrides: [bleProvider.overrideWithValue(ble), phoneSettingsProvider.overrideWithValue(FakePhone(access))],
      );
      unawaited(_navigator.push(MaterialPageRoute<void>(builder: (_) => const ConnectScreen())));
      await settle(tester);
      return ble;
    }

    Future<void> close() async {
      _navigator.popUntil((route) => route.isFirst);
      await settle(tester, times: 4);
    }

    var ble = await open(Access.granted);
    await visit('manusa_1_prima_data');
    await _tap(find.text(tr('Caută mănușa')));
    ble.radio.add(BleStatus.ready);
    await settle(tester, times: 4);
    for (final (id, name, rssi) in [('G1', 'Manusa-A1F3', -52), ('G2', 'Manusa-07C2', -84)]) {
      ble.scan.add(
        DiscoveredDevice(id: id, name: name, serviceData: const {}, manufacturerData: Uint8List(0), rssi: rssi, serviceUuids: const []),
      );
    }
    await settle(tester, times: 4);
    await visit('manusa_2_gasite');
    await close();

    await open(Access.blocked);
    await visit('manusa_3_fara_permisiune');
    await close();

    ble = await open(Access.granted, known: true);
    ble.radio.add(BleStatus.poweredOff);
    await settle(tester, times: 4);
    await visit('manusa_4_bluetooth_oprit');
    await close();

    ble = await open(Access.granted, known: true);
    ble.linkUp();
    await settle(tester, times: 4);
    await tester.pump(const Duration(seconds: 5));
    await settle(tester, times: 2);
    await visit('manusa_5_asociere');
    const packet = [1, 40, 55, 255, 255, 255, 48, 0, 0x34, 0, 34, 0, 80, 3];
    ble.data(packet);
    await settle(tester, times: 3);
    ble.data(packet);
    await settle(tester, times: 2);
    await visit('manusa_6_conectata');
    await close();
  }

  /// Testele ghidate, de la alegere la rezultat.
  Future<void> tests() async {
    await _app(
      prefs: _patient,
      database: await _history(),
      overrides: [
        FakeRecorder().provider,
        FakePlayer().provider,
        phoneVoiceCheckProvider.overrideWithValue((_) async => (analysis: _voice, refused: null)),
      ],
    );
    await _page('test_01_alege', const TestPickerScreen());
    await _page(
      'test_02_pregatire',
      const TestRunnerScreen(tests: TestKind.assessment),
      then: () async {
        await _tap(find.byType(GradientButton));
        await visit('test_03_numaratoare');
        await tester.pump(const Duration(seconds: 3));
        for (var i = 0; i < 40; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        await visit('test_04_inregistrare');
        for (var i = 0; i < 300; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        await visit('test_05_pas_gata');
      },
    );
    await _page('test_06_tapping_ecran', const TestRunnerScreen(tests: [TestKind.tappingScreen]));
    await _page('test_07_rezultat', TestResultScreen(tests: TestKind.assessment, outcomes: _outcomes()));
    await _page(
      'test_08_spirala',
      const SpiralTestScreen(),
      then: () async {
        await _drawSpiral();
        await visit('test_09_spirala_desenata');
        await _tap(find.text(tr('Analizează')));
        await visit('test_10_spirala_rezultat');
      },
    );
    await _page(
      'test_11_voce',
      const VoiceTestScreen(),
      then: () async {
        await _tap(find.text(tr('Începe')));
        await visit('test_12_voce_numaratoare');
        await tester.pump(const Duration(seconds: 3));
        for (var i = 0; i < 20; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        await visit('test_13_voce_inregistrare');
        for (var i = 0; i < 45; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        await settle(tester);
        await visit('test_14_voce_ascultare');
        await _tap(find.text(tr('Vezi rezultatul')));
        await visit('test_15_voce_rezultat');
      },
    );

    // Înregistrarea liberă, pornită din alegerea testului.
    unawaited(_navigator.push(MaterialPageRoute<void>(builder: (_) => const TestPickerScreen())));
    await settle(tester);
    await _tap(find.text(tr('Înregistrare liberă')));
    await settle(tester, times: 12);
    await visit('test_16_sesiune');
    await _tap(find.text(tr(S.addNote)));
    await settle(tester, times: 3);
    await visit('test_17_nota');
    _navigator.pop();
    await settle(tester, times: 3);
    await tester.runAsync(_container.read(sessionProvider.notifier).stop);
    _navigator.popUntil((route) => route.isFirst);
    await settle(tester);
  }

  /// Aplicația medicului.
  Future<void> doctor() async {
    final db = await _history();
    final clinic = _LinkingClinic(db);
    await _app(prefs: {'authUserId': 'd-pavel'}, database: db, overrides: [clinicProvider.overrideWithValue(clinic)]);
    await visit('medic_01_pacienti');
    await _tab(1, 'medic_02_rapoarte');
    await _tab(2, 'medic_03_setari');
    await _page('medic_04_adauga_pacient', const AddPatientScreen());
    final maria = DemoClinic.demoPatients.first;
    await _page(
      'medic_05_pacient',
      PatientDetailScreen(patient: maria),
      then: () async {
        await _tap(find.text(tr('Sesiuni')));
        await visit('medic_06_pacient_sesiuni');
        await _tap(find.text(tr('Medicație')));
        await visit('medic_07_pacient_medicatie');
      },
    );

    // Un pacient fără mănușă: doar vocea și spirala.
    await _app(
      auth: FakeAuth(current: FakeAuth.doctor),
      overrides: [clinicProvider.overrideWithValue(FakePhoneOnlyClinic())],
    );
    await visit('medic_08_un_singur_pacient');
    await _page(
      'medic_08_pacient_fara_manusa',
      const PatientDetailScreen(patient: FakePhoneOnlyClinic.patient),
      then: () async {
        await _tap(find.text(tr('Sesiuni')));
        await _tap(find.text(TestKind.voice.title));
        await visit('medic_09_rezultatul_unui_test');
        _navigator.pop();
        await settle(tester);
      },
    );

    await _app(
      auth: FakeAuth(current: FakeAuth.doctor),
      overrides: [clinicProvider.overrideWithValue(_EmptyClinic())],
    );
    await visit('medic_10_fara_pacienti');
    await _app(
      auth: FakeAuth(current: FakeAuth.doctor),
      overrides: [clinicProvider.overrideWithValue(_BrokenClinic())],
    );
    await visit('medic_11_eroare');
  }

  Future<void> all() async {
    await account();
    await onboarding();
    await patient();
    await assistant();
    await connection();
    await tests();
    await doctor();
  }

  WidgetRef get _ref => tester.element(find.byType(SummaryScreen, skipOffstage: false)) as WidgetRef;

  Future<void> _drawSpiral() async {
    final canvas = tester.getRect(find.byWidgetPredicate((w) => w is GestureDetector && w.onPanUpdate != null).first);
    final radius = canvas.shortestSide / 2 - 22;
    final gesture = await tester.startGesture(canvas.center);
    for (var i = 1; i <= 120; i++) {
      final turn = 2.5 * 2 * 3.14159 * i / 120;
      final r = radius * i / 120 + (i.isEven ? 3 : -3);
      await gesture.moveTo(canvas.center + Offset.fromDirection(turn, r));
      await tester.pump(const Duration(milliseconds: 50));
      if (i % 12 == 0) await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    }
    await gesture.up();
    await settle(tester, times: 3);
  }

  static List<StepOutcome> _outcomes() {
    final at = DateTime.now();
    return [
      for (final (kind, value) in [(TestKind.rest, 34.0), (TestKind.postural, 47.0), (TestKind.kinetic, 64.0)])
        StepOutcome(
          kind: kind,
          samples: const [],
          result: TestResultRecord(
            test: kind.id,
            startedAt: at,
            endedAt: at,
            value: value,
            metrics: {'avg': value, 'max': value + 12, 'freq': 4.8},
          ),
        ),
      StepOutcome(
        kind: TestKind.tappingGlove,
        samples: const [],
        tapping: analyzeTapping([for (var i = 0; i < 150; i++) i % 4 < 2 ? 80 : 10]),
        result: TestResultRecord(test: TestKind.tappingGlove.id, startedAt: at, endedAt: at, value: 2.5, metrics: const {'taps': 37}),
      ),
    ];
  }

  static const _voice = VoiceAnalysis(
    index: 24,
    pitch: 26,
    loudness: 20,
    steadiness: 18,
    onPhone: true,
    tremorHz: 5.1,
    measures: {
      'core_seconds': 5.2,
      'f0_hz': 121,
      'f0_tremor_pct': 1.2,
      'f0_tremor_hz': 5.1,
      'amp_tremor_pct': 8,
      'hnr_db': 19.4,
      'snr_db': 31,
    },
  );
}

class _Recovering extends PasswordRecoveryTracker {
  @override
  bool get pending => true;
}

class _NoFinger extends BiometricAuthService {
  @override
  Future<bool> isSupported() async => true;

  @override
  Future<bool> authenticate({String? reason}) async => false;
}

class _Verification implements DoctorVerification {
  const _Verification(this._sent);
  final DoctorRequest? _sent;

  @override
  Future<DoctorRequest?> request() async => _sent;

  @override
  Future<void> submit(DoctorRequest r) async {}

  @override
  Future<void> redeem(String code) async {}
}

class _CareTeam implements CareTeam {
  @override
  Future<List<CareDoctor>> doctors() async => const [
    CareDoctor(id: 'd1', name: 'Dr. Andreea Pavel', details: 'Neurologie · Spitalul Clinic Județean de Urgență Timișoara'),
  ];

  @override
  Future<void> revoke(String doctorId) async {}
}

class _LinkingClinic extends DemoClinic {
  _LinkingClinic(super.db);
  @override
  bool get canLink => true;
}

class _EmptyClinic extends ClinicRepository {
  @override
  bool get canLink => true;
  @override
  Future<List<ClinicPatient>> patients() async => const [];
  @override
  Future<PatientRecord> record(String patientId, {required DateTime from, required DateTime to}) => throw UnimplementedError();
}

class _BrokenClinic extends _EmptyClinic {
  @override
  Future<List<ClinicPatient>> patients() async => throw const ClinicException('fără internet');
}
