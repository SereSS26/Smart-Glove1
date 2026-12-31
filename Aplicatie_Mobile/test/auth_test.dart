import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:manusa_app/auth/auth.dart';
import 'package:manusa_app/auth/doctor_verification.dart';
import 'package:manusa_app/data/clinic_repository.dart';
import 'package:manusa_app/services/biometric_auth.dart';
import 'package:manusa_app/state/clinic_providers.dart';
import 'package:manusa_app/state/providers.dart';
import 'package:manusa_app/ui/ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers.dart';

/// Un telefon cu amprentă, pe care omul o acceptă sau nu.
class _Biometrics extends BiometricAuthService {
  bool accepts = false;
  int asked = 0;

  @override
  Future<bool> isSupported() async => true;

  @override
  Future<bool> authenticate({String? reason}) async {
    asked++;
    return accepts;
  }
}

/// Verificarea medicului, fără server.
class _Verification implements DoctorVerification {
  _Verification(this.auth);

  final FakeAuth auth;
  DoctorRequest? sent;

  @override
  Future<DoctorRequest?> request() async => sent;

  @override
  Future<void> submit(DoctorRequest r) async => sent = r;

  @override
  Future<void> redeem(String code) async {
    if (code != 'SG-BUN') throw const AuthException('Codul nu e bun sau a expirat. Cere altul de la clinică.');
    auth.current = FakeAuth.doctor;
  }
}

class _NoClinic extends ClinicRepository {
  int reads = 0;

  @override
  Future<List<ClinicPatient>> patients() async {
    reads++;
    return const [];
  }

  @override
  Future<PatientRecord> record(String patientId, {required DateTime from, required DateTime to}) => throw StateError('fără acces');
}

void main() {
  group('modul demonstrativ', () {
    late DemoSession demo;
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      demo = DemoSession(await SharedPreferences.getInstance());
    });

    test('se deschide fără parolă, e marcat demo și e ținut minte până la ieșire', () async {
      final patient = await demo.enter(UserRole.patient);
      expect(patient.isDemo, isTrue);
      expect(patient.isPatient, isTrue);
      expect(patient.initials, 'IP');
      expect(patient.shortName, 'Ion');
      expect(demo.restore()?.id, 'p-ion');

      final doctor = await demo.enter(UserRole.doctor);
      expect(doctor.isDoctor, isTrue);
      expect(doctor.isDemo, isTrue);
      expect(doctor.shortName, 'Dr. Pavel');

      await demo.leave();
      expect(demo.restore(), isNull);
    });

    test('fără server, conturile cu parolă nu merg', () async {
      final auth = OfflineAuth();
      expect(auth.canRegister, isFalse);
      expect(auth.restore(), isNull);
      for (final password in ['pacient123', 'medic123', '']) {
        await expectLater(auth.signIn('pacient@manusa.ro', password), throwsA(isA<AuthException>()));
      }
      expect(() => auth.signUp(name: 'Ion', email: 'ion@exemplu.ro', password: 'Parola12'), throwsA(isA<AuthException>()));
    });
  });

  test('rolul necunoscut primit de la server rămâne pacient, niciodată medic', () {
    expect(UserRole.fromServer('doctor'), UserRole.doctor);
    expect(UserRole.fromServer('pending_doctor'), UserRole.pendingDoctor);
    for (final other in [null, '', 'admin', 'DOCTOR', 7]) {
      expect(UserRole.fromServer(other), UserRole.patient, reason: '$other');
    }
    expect(FakeAuth.pending.isDoctor, isFalse);
  });

  test('validarea parolei, e-mailului, vârstei și limitarea încercărilor funcționează', () {
    expect(AuthValidation.isValidEmail('ion@exemplu.ro'), isTrue);
    expect(AuthValidation.isValidEmail('ion@exemplu'), isFalse);
    expect(AuthValidation.isValidEmail('ion exemplu@test.ro'), isFalse);
    expect(AuthValidation.validateNewPassword('123456'), isNotNull);
    expect(AuthValidation.validateNewPassword('abcdefgh'), isNotNull);
    expect(AuthValidation.validateNewPassword('12345678'), isNotNull);
    expect(AuthValidation.validateNewPassword('Parola12'), isNull);
    expect(AuthValidation.strengthOf(''), PasswordStrength.empty);
    expect(AuthValidation.strengthOf('abc123'), PasswordStrength.weak);
    expect(AuthValidation.strengthOf('parola12'), PasswordStrength.medium);
    expect(AuthValidation.strengthOf('ParolaSigura12!'), PasswordStrength.strong);
    expect(AuthValidation.validateAge(''), isNull);
    expect(AuthValidation.validateAge('68'), isNull);
    expect(AuthValidation.validateAge('0'), isNotNull);
    expect(AuthValidation.validateAge('150'), isNotNull);

    final throttle = LoginThrottle(maxAttempts: 3, lockout: const Duration(seconds: 30));
    final t0 = DateTime(2026, 12, 12, 10, 0, 0);
    throttle.recordFailure(t0);
    throttle.recordFailure(t0);
    expect(throttle.remaining(t0), Duration.zero);
    throttle.recordFailure(t0);
    expect(throttle.remaining(t0), const Duration(seconds: 30));
    expect(throttle.remaining(t0.add(const Duration(seconds: 10))), const Duration(seconds: 20));
    expect(throttle.remaining(t0.add(const Duration(seconds: 31))), Duration.zero);
  });

  group('ecranele', () {
    setUpAll(loadFonts);

    for (final scale in [1.0, 1.3]) {
      testWidgets('exemplul de pacient intră fără cont, cu istoric gata făcut (text ${(scale * 100).round()} %)', (tester) async {
        final db = await pumpApp(tester, textScale: scale);
        expect(find.text('Cum folosești aplicația?'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tapText(tester, 'Vezi un exemplu de pacient');
        await settle(tester, times: 30);
        expect(find.text('Notificări'), findsWidgets);
        await tapText(tester, 'Setări');
        expect(find.text('Ion Popescu'), findsOneWidget);
        final sessions = await tester.runAsync(() => db.sessions(simulated: true));
        expect(sessions, isNotEmpty);
        expect(await tester.runAsync(() => db.sessions(simulated: false)), isEmpty);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('exemplul de medic se alege din rol', (tester) async {
      await pumpApp(tester);
      await tapText(tester, 'Personal medical');
      await tapText(tester, 'Vezi un exemplu de medic');
      await settle(tester, times: 30);
      expect(find.text('Pacienți'), findsWidgets);
      expect(find.text('Live'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('parola greșită arată mesajul sub câmpuri', (tester) async {
      final auth = FakeAuth(failure: const AuthException('E-mailul sau parola nu se potrivesc.'));
      await pumpApp(tester, auth: auth);
      await tester.enterText(find.byType(TextField).first, 'ana@exemplu.ro');
      await tester.enterText(find.byType(TextField).last, 'nu');
      await tapText(tester, 'Intră');
      expect(auth.calls, ['signIn ana@exemplu.ro remember=true']);
      expect(find.text('E-mailul sau parola nu se potrivesc.'), findsOneWidget);
    });

    testWidgets('contul nou de pacient cere acordul, apoi începe cu pașii de pornire', (tester) async {
      final auth = FakeAuth();
      await pumpApp(tester, auth: auth);
      await tapText(tester, 'Creează cont');
      expect(find.text('Cont de pacient'), findsOneWidget);
      final fields = find.byType(TextField);
      for (final (i, text) in [(0, 'Ana Radu'), (3, 'ana@exemplu.ro'), (4, 'Parola12'), (5, 'Parola12')]) {
        await tester.enterText(fields.at(i), text);
      }
      await tapText(tester, 'Creează contul');
      expect(auth.calls, isEmpty);
      expect(find.text('Ca să creezi contul, bifează acordul pentru datele despre sănătate.'), findsOneWidget);
      await tapText(tester, 'Sunt de acord ca datele mele despre sănătate să fie păstrate în contul meu.');
      await tapText(tester, 'Creează contul');
      expect(auth.calls, ['signUp ana@exemplu.ro staff=false']);
      expect(find.text('Bun venit'), findsOneWidget);
    });

    testWidgets('formularul completat nu se pierde la o atingere greșită', (tester) async {
      await pumpApp(tester, auth: FakeAuth());
      await tapText(tester, 'Creează cont');
      await tester.enterText(find.byType(TextField).first, 'Ana');
      await tester.pump();
      await tester.tap(find.byTooltip('Înapoi'));
      await settle(tester);
      expect(find.text('Renunți la contul nou?'), findsOneWidget);
      await tapText(tester, 'Rămân aici');
      expect(find.text('Cont de pacient'), findsOneWidget);
      // Butonul „înapoi” al telefonului întreabă la fel.
      await tester.binding.handlePopRoute();
      await settle(tester);
      await tapText(tester, 'Renunț');
      expect(find.text('Cum folosești aplicația?'), findsOneWidget);
    });

    testWidgets('adresa neconfirmată duce la ecranul care explică linkul', (tester) async {
      final auth = FakeAuth(failure: ConfirmEmailException('ana@exemplu.ro'));
      await pumpApp(tester, auth: auth);
      await tester.enterText(find.byType(TextField).first, 'ana@exemplu.ro');
      await tester.enterText(find.byType(TextField).last, 'Parola12');
      await tapText(tester, 'Intră');
      expect(find.text('Confirmă adresa'), findsOneWidget);
      expect(find.textContaining('Trimite din nou peste'), findsOneWidget);
      await tester.pump(const Duration(seconds: 61));
      await tester.pump();
      await tapText(tester, 'Trimite din nou');
      expect(auth.calls.last, 'resend ana@exemplu.ro');
    });

    testWidgets('medicul neverificat nu ajunge la pacienți până nu are un cod bun', (tester) async {
      final auth = FakeAuth(current: FakeAuth.pending);
      final clinic = _NoClinic();
      await pumpApp(
        tester,
        auth: auth,
        overrides: [doctorVerificationProvider.overrideWithValue(_Verification(auth)), clinicProvider.overrideWithValue(clinic)],
      );
      expect(find.text('Verificarea contului'), findsOneWidget);
      expect(find.text('Pacienți'), findsNothing);
      expect(clinic.reads, 0);

      final code = find.byType(TextField).first;
      await tester.enterText(code, 'SG-RAU');
      await tapText(tester, 'Activează contul');
      expect(find.textContaining('Codul nu e bun'), findsOneWidget);
      expect(clinic.reads, 0);

      await tester.enterText(code, 'SG-BUN');
      await tapText(tester, 'Activează contul');
      await settle(tester);
      expect(find.text('Pacienți'), findsWidgets);
      expect(find.text('Verificarea contului'), findsNothing);
    });

    testWidgets('cererea trimisă fără cod rămâne în verificare', (tester) async {
      final auth = FakeAuth(current: FakeAuth.pending);
      final verification = _Verification(auth);
      await pumpApp(
        tester,
        auth: auth,
        overrides: [doctorVerificationProvider.overrideWithValue(verification), clinicProvider.overrideWithValue(_NoClinic())],
      );
      final fields = find.byType(TextField);
      for (final (i, text) in [(1, 'Mihai Stan'), (2, 'Neurologie'), (3, 'Clinica Test'), (4, 'A12345')]) {
        await tester.enterText(fields.at(i), text);
      }
      await tapText(tester, 'Trimite cererea');
      expect(verification.sent?.licenseRef, 'A12345');
      await tester.drag(find.byType(CustomScrollView), const Offset(0, 2000));
      await settle(tester);
      expect(find.text('Cererea ta e în verificare'), findsOneWidget);
      expect(find.text('Pacienți'), findsNothing);
    });

    testWidgets('ștergerea contului cere parola și confirmarea, apoi golește și telefonul', (tester) async {
      final auth = FakeAuth(current: FakeAuth.patient);
      final db = await pumpApp(tester, auth: auth, prefs: {'emergencyContact:u-ana': '{"name":"Dan","phone":"0700000000"}'});
      await tester.runAsync(() async {
        final id = await db.raw.insert('sessions', {'started_at': 1, 'ended_at': 2, 'activity': 0, 'simulated': 0, 'user_id': 'u-ana'});
        expect(id, greaterThan(0));
        await db.raw.insert('sessions', {'started_at': 1, 'ended_at': 2, 'activity': 0, 'simulated': 0, 'user_id': 'altcineva'});
      });
      await tapText(tester, 'Setări');
      await tester.scrollUntilVisible(find.text('Șterge contul și datele'), 300, scrollable: find.byType(Scrollable).last);
      await tapText(tester, 'Șterge contul și datele');
      await tapText(tester, 'Șterge contul definitiv');
      expect(find.text('Scrie parola contului.'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Parola12');
      await tapText(tester, 'Șterge contul definitiv');
      expect(find.text('Ștergi contul definitiv?'), findsOneWidget);
      await tapText(tester, 'Șterge tot');
      await settle(tester);
      expect(auth.calls, ['delete Parola12']);
      expect(find.text('Cum folosești aplicația?'), findsOneWidget);
      final left = await tester.runAsync(() => db.raw.query('sessions'));
      expect(left!.map((r) => r['user_id']), ['altcineva']);
      expect((await SharedPreferences.getInstance()).getKeys().where((k) => k.contains('u-ana')), isEmpty);
    });

    testWidgets('„Ieși din cont” din Setări, cu confirmare, duce la autentificare', (tester) async {
      await pumpApp(tester, prefs: {'authUserId': 'd-pavel'});
      await tapText(tester, 'Setări');
      await tester.scrollUntilVisible(find.text('Ieși din cont'), 200, scrollable: find.byType(Scrollable).last);
      await tapText(tester, 'Ieși din cont');
      expect(find.text('Ieși din cont?'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Ieși din cont'));
      await settle(tester);
      expect(find.text('Cum folosești aplicația?'), findsOneWidget);
      expect((await SharedPreferences.getInstance()).getString('authUserId'), isNull);
    });

    testWidgets('blocarea acoperă datele până la deblocare', (tester) async {
      final phone = _Biometrics();
      await pumpApp(
        tester,
        prefs: {'authUserId': 'p-ion', 'auth.biometricLock:p-ion': true},
        overrides: [biometricServiceProvider.overrideWithValue(phone)],
      );
      expect(phone.asked, 1);
      expect(find.text('Deblochează'), findsWidgets);
      // Ce e dedesubt nu se poate citi nici cu cititorul de ecran.
      expect(find.bySemanticsLabel(RegExp('Notificări')), findsNothing);
      phone.accepts = true;
      await tapText(tester, 'Deblochează');
      expect(find.text('Deblochează'), findsNothing);
      expect(find.text('Notificări'), findsWidgets);
    });

    testWidgets('sesiunea medicului se blochează după 15 minute în fundal', (tester) async {
      final phone = _Biometrics()..accepts = false;
      final auth = FakeAuth(current: FakeAuth.doctor);
      await pumpApp(
        tester,
        auth: auth,
        overrides: [biometricServiceProvider.overrideWithValue(phone), clinicProvider.overrideWithValue(_NoClinic())],
      );
      expect(find.text('Pacienți'), findsWidgets);
      expect(phone.asked, 0);
      ProviderScope.containerOf(tester.element(find.byType(AppTabBar))).read(sessionTimedOutProvider.notifier).expire();
      await settle(tester);
      expect(phone.asked, 1);
      expect(find.text('Deblochează'), findsWidgets);
    });

    testWidgets('medicul vede aplicația lui, cu 3 file, și pe tema întunecată', (tester) async {
      await pumpApp(tester, prefs: {'authUserId': 'd-pavel', 'theme': 'dark'});
      expect(Theme.of(tester.element(find.byType(AppTabBar))).brightness, Brightness.dark);
      for (final tab in ['Rapoarte', 'Setări', 'Pacienți']) {
        await tapText(tester, tab);
        expect(tester.takeException(), isNull, reason: tab);
      }
      expect(find.text('Live'), findsNothing);
    });
  });
}
