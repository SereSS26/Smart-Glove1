import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:manusa_app/auth/auth.dart';
import 'package:manusa_app/auth/supabase_auth.dart';
import 'package:manusa_app/data/clinic_repository.dart';
import 'package:manusa_app/data/safety_event.dart';
import 'package:manusa_app/data/secure_store.dart';
import 'package:manusa_app/data/supabase_clinic.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase/supabase.dart' as sb;

void main() {
  group('restaurarea contului real și linkurile de e-mail', () {
    const userId = 'aaaaaaaa-0000-0000-0000-000000000001';
    final profile = {'id': userId, 'role': 'patient', 'full_name': 'Pacient de test', 'email': 'test@example.com'};

    Future<(SupabaseAuth, SharedPreferences, SecureStore)> authenticated() async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final payload = base64Url.encode(utf8.encode(jsonEncode({'sub': userId, 'exp': 4102444800}))).replaceAll('=', '');
      final client = sb.SupabaseClient(
        'https://exemplu.supabase.co',
        'sb_publishable_test',
        authOptions: const sb.AuthClientOptions(autoRefreshToken: false),
        httpClient: MockClient((req) async {
          if (req.url.path.endsWith('/token') && jsonDecode(req.body)['password'] != 'test12345') {
            final error = {'code': 400, 'error_code': 'invalid_credentials', 'msg': 'Invalid login credentials'};
            return http.Response(jsonEncode(error), 400, request: req, headers: {'content-type': 'application/json'});
          }
          final data = req.url.path.endsWith('/token')
              ? {
                  'access_token': 'eyJhbGciOiJIUzI1NiJ9.$payload.test',
                  'refresh_token': 'test-refresh',
                  'token_type': 'bearer',
                  'expires_in': 3600,
                  'user': {'id': userId, 'aud': 'authenticated', 'email': 'test@example.com', 'created_at': '2026-01-01T00:00:00Z'},
                }
              : req.url.path.endsWith('/profiles')
              ? profile
              : <String, Object>{};
          return http.Response(jsonEncode(data), 200, request: req, headers: {'content-type': 'application/json'});
        }),
      );
      addTearDown(client.dispose);
      final secure = SecureStore.plain(prefs);
      final auth = SupabaseAuth(client, prefs, secure);
      await auth.signIn('test@example.com', 'test12345');
      return (auth, prefs, secure);
    }

    test('profilul salvat aparține sesiunii curente; logout îl șterge', () async {
      final (auth, prefs, secure) = await authenticated();
      expect(auth.restore()?.id, userId);
      await secure.write('auth.profile', jsonEncode({...profile, 'id': 'alt-cont'}));
      expect(auth.restore(), isNull);
      await auth.signOut();
      expect(secure.read('auth.profile'), isNull);
      expect(prefs.getBool('auth.remember'), isNull);
      expect(auth.restore(), isNull);
    });

    test('la ștergerea contului, o parolă greșită nu șterge nimic și mesajul vorbește doar despre parolă', () async {
      final (auth, _, _) = await authenticated();
      await expectLater(
        auth.deleteAccount('altceva'),
        throwsA(isA<AuthException>().having((e) => e.message, 'mesaj', 'Parola nu e bună. Încearcă din nou.')),
      );
      expect(auth.restore()?.id, userId, reason: 'contul rămâne deschis');
    });

    for (final invalid in ['{invalid', '[]', '{"id":42}']) {
      test('un profil local deteriorat nu blochează pornirea: $invalid', () async {
        final (auth, _, secure) = await authenticated();
        await secure.write('auth.profile', invalid);
        expect(auth.restore(), isNull);
        expect(secure.read('auth.profile'), isNull);
      });
    }

    test('resetarea parolei revine în aplicație pe telefon și în subfolderul corect pe web', () {
      final base = Uri.parse('https://seress26.github.io/Smart-Glove1/?code=secret#access_token=secret');
      expect(passwordResetRedirect(web: false, base: base), 'ro.manusa.app://login-callback');
      expect(passwordResetRedirect(web: true, base: base), 'https://seress26.github.io/Smart-Glove1/');
      expect(passwordResetRedirect(web: true, base: Uri.parse('http://localhost:8765/')), 'http://localhost:8765/');
    });
  });

  group('contul nou', () {
    /// Cere un cont și întoarce ce a plecat spre server.
    Future<Map<String, dynamic>> signUpBody({required bool medicalStaff}) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      late Map<String, dynamic> body;
      final client = sb.SupabaseClient(
        'https://exemplu.supabase.co',
        'sb_publishable_test',
        authOptions: const sb.AuthClientOptions(autoRefreshToken: false, authFlowType: sb.AuthFlowType.implicit),
        httpClient: MockClient((req) async {
          body = jsonDecode(req.body) as Map<String, dynamic>;
          final user = {'id': 'u1', 'aud': 'authenticated', 'email': 'nou@example.com', 'created_at': '2026-01-01T00:00:00Z'};
          return http.Response(jsonEncode(user), 200, request: req, headers: {'content-type': 'application/json'});
        }),
      );
      addTearDown(client.dispose);
      await expectLater(
        SupabaseAuth(
          client,
          prefs,
          SecureStore.plain(prefs),
        ).signUp(name: 'Mihai Stan', email: 'nou@example.com', password: 'Parola12', medicalStaff: medicalStaff),
        throwsA(isA<ConfirmEmailException>().having((e) => e.email, 'adresa', 'nou@example.com')),
      );
      return body;
    }

    test('personalul medical cere doar verificarea; aplicația nu trimite niciodată un rol', () async {
      final staff = (await signUpBody(medicalStaff: true))['data'] as Map<String, dynamic>;
      expect(staff, {'full_name': 'Mihai Stan', 'account_type': 'medical_staff'});
      final patient = (await signUpBody(medicalStaff: false))['data'] as Map<String, dynamic>;
      expect(patient.keys, isNot(contains('role')));
      expect(patient.keys, isNot(contains('account_type')));
    });
  });

  group('erorile serverului, în română', () {
    test('parola greșită, internetul, contul existent, codul expirat', () {
      expect(
        authMessage(sb.AuthApiException('Invalid login credentials', statusCode: '400', code: 'invalid_credentials')),
        'E-mailul sau parola nu se potrivesc.',
      );
      expect(authMessage(const SocketException('Failed host lookup')), 'Nu e conexiune la internet. Încearcă din nou.');
      expect(authMessage(sb.AuthRetryableFetchException(message: 'x')), 'Nu e conexiune la internet. Încearcă din nou.');
      expect(authMessage(http.ClientException('Failed to fetch')), 'Nu e conexiune la internet. Încearcă din nou.');
      expect(
        authMessage(sb.AuthApiException('User already registered', statusCode: '422', code: 'user_already_exists')),
        'Există deja un cont cu acest e-mail.',
      );
      expect(
        authMessage(sb.AuthApiException('Token has expired', statusCode: '403', code: 'otp_expired')),
        'Codul e greșit sau a expirat. Cere altul.',
      );
      expect(
        authMessage(sb.AuthWeakPasswordException(message: 'weak', statusCode: '422', reasons: const [])),
        'Parola trebuie să aibă cel puțin 8 caractere.',
      );
      expect(
        authMessage(sb.AuthApiException('Internal detail should stay hidden', statusCode: '500', code: 'unexpected_failure')),
        'Nu a mers. Încearcă din nou.',
      );
    });
  });

  group('profilul de pe server', () {
    test('pacientul: vârsta, diagnosticul și codul', () {
      final u = appUserFromProfile({
        'id': 'u1',
        'role': 'patient',
        'full_name': 'Ion Popescu',
        'email': 'pacient@manusa.ro',
        'age': 68,
        'diagnosis': 'boala Parkinson',
        'patient_code': 'K7P-3QX',
      });
      expect((u.role, u.details, u.code, u.shortName), (UserRole.patient, '68 de ani · boala Parkinson', 'K7P-3QX', 'Ion'));
    });

    test('medicul: specialitatea, fără cod', () {
      final u = appUserFromProfile({
        'id': 'd1',
        'role': 'doctor',
        'full_name': 'Dr. Andreea Pavel',
        'email': 'medic@manusa.ro',
        'details': 'Neurolog',
        'patient_code': null,
      });
      expect((u.isDoctor, u.details, u.code, u.shortName), (true, 'Neurolog', null, 'Dr. Pavel'));
    });

    test('pacientul fără vârstă: detaliile nu arată „0 ani”', () {
      expect(patientFromServer({'id': 'x', 'full_name': 'Ana', 'age': null, 'diagnosis': ''}).details, '');
      expect(patientFromServer({'id': 'x', 'full_name': 'Ana', 'age': 70, 'diagnosis': ''}).nameAndAge, 'Ana, 70 de ani');
    });
  });

  group('medicul citește de pe server', () {
    const patient = 'cccccccc-0000-0000-0000-00000000000c';
    final requests = <Uri>[];

    /// Un server PostgREST mic: pacientul are doar date simulate, 1.500 de minute (deci 2 pagini).
    SupabaseClinic clinicWith({int simulatedMinutes = 1500, bool linked = true, String linkStatus = 'linked'}) {
      final start = DateTime.utc(2026, 11, 1, 9);
      final minutes = [
        for (var i = 0; i < simulatedMinutes; i++)
          {
            'minute': start.add(Duration(minutes: i)).toIso8601String(),
            'freq': 5.0,
            'rms': 3.0,
            'idx': 40 + i % 30,
            'state': 0,
            'f1': null,
            'f2': 50,
            'f3': null,
            'f4': null,
            'f5': null,
          },
      ];
      final client = MockClient((req) async {
        requests.add(req.url);
        final q = req.url.queryParameters;
        final table = req.url.pathSegments.last;
        Object body;
        switch (table) {
          case 'link_patient':
            body = {'status': linkStatus};
          case 'linked_patients':
            body = [
              if (linked) {'id': patient, 'full_name': 'Ion Popescu', 'age': 68, 'diagnosis': 'boala Parkinson', 'threshold': 55},
            ];
          case 'minute_samples':
            final rows = q['simulated'] == 'eq.true' ? minutes : <Object>[];
            final offset = int.parse(q['offset'] ?? '0');
            final limit = int.parse(q['limit'] ?? '1000');
            body = rows.skip(offset).take(limit).toList();
          case 'sessions':
            body = [
              {
                'id': 'ffffffff-0000-0000-0000-000000000001',
                'user_id': patient,
                'started_at': start.toIso8601String(),
                'ended_at': start.add(const Duration(minutes: 10)).toIso8601String(),
                'activity': 0,
                'kind': 'assessment',
                'note': '',
                'avg_freq': 5.0,
                'avg_index': 50,
                'max_index': 70,
                'alert_count': 1,
                'simulated': '${q['simulated']}'.contains('true'),
              },
            ];
          case 'test_results' when q.containsKey('session_id'):
            body = [
              {
                'test': 'voice',
                'value': 40,
                'started_at': start.toIso8601String(),
                'ended_at': start.add(const Duration(seconds: 6)).toIso8601String(),
                // Pacientul scrie singur aceste valori: ce nu e număr nu ajunge pe ecranul medicului.
                'metrics': {'index_version': 3, 'tremor_hz': 5.1, 'nota': '<b>text</b>'},
                'trace': [1, 'x', 2],
              },
            ];
          case 'test_results':
            Map<String, Object> result(String test, double value, {int? version}) => {
              'test': test,
              'value': value,
              'started_at': start.toIso8601String(),
              'metrics': {'index_version': ?version},
            };
            // De la cel mai nou la cel mai vechi, ca serverul.
            body = [
              result('tapping_glove', 3.4),
              result('voice', 22, version: 3),
              result('voice', 88), // scara veche, care nu se compară
              result('spiral', 41),
              result('tapping_glove', 3.0),
            ];
          case 'motor_states':
            body = [
              {'recorded_at': start.toIso8601String(), 'kind': 'off'},
              {'recorded_at': start.toIso8601String(), 'kind': 'necunoscut'},
            ];
          case 'safety_events':
            body = [
              {'user_id': patient, 'recorded_at': start.toIso8601String(), 'outcome': 'help'},
            ];
          case 'medications':
            body = [
              {
                'id': 'eeeeeeee-0000-0000-0000-000000000001',
                'user_id': patient,
                'name': 'Madopar',
                'strength': '250 mg',
                'form': 'tablet',
                'dose': 1,
                'times': ['08:00', '20:00'],
                'stock': 20,
                'pack_size': 100,
                'warn_days': 5,
                'color': 2,
                'note': '',
                'active': true,
                'created_at': start.toIso8601String(),
              },
            ];
          case 'intakes':
            body = [
              {
                'med_id': 'eeeeeeee-0000-0000-0000-000000000001',
                'user_id': patient,
                'scheduled_at': start.toIso8601String(),
                'status': 'taken',
                'taken_at': start.toIso8601String(),
              },
              // Doza unui medicament oprit: nu are cu ce să se lege.
              {
                'med_id': 'eeeeeeee-0000-0000-0000-000000000099',
                'user_id': patient,
                'scheduled_at': start.toIso8601String(),
                'status': 'taken',
              },
            ];
          default:
            return http.Response('{}', 404, request: req);
        }
        return http.Response.bytes(
          utf8.encode(jsonEncode(body)),
          200,
          request: req,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });
      return SupabaseClinic(sb.SupabaseClient('https://exemplu.supabase.co', 'sb_publishable_test', httpClient: client));
    }

    setUp(requests.clear);

    test('fără date reale ia datele simulate, citite pe pagini, și leagă dozele de medicamente', () async {
      final r = await clinicWith().record(patient, from: DateTime(2026, 10, 1), to: DateTime(2026, 12, 1));
      expect(r.samples, hasLength(1500));
      expect(r.samples.first.fingers, [null, 50]);
      expect(r.sessions.single.simulated, isTrue);
      expect(r.patient.threshold, 55);
      expect(r.simulated, isTrue);
      expect(r.tapping.map((p) => p.value), [3.0, 3.4]); // cronologic
      expect(r.spirals.map((p) => p.value), [41]);
      expect(r.voices.map((p) => p.value), [22]);
      expect(r.motorStates, hasLength(1));
      expect(r.safetyEvents.single.outcome, SafetyOutcome.help);
      expect(r.meds.single.times, ['08:00', '20:00']);
      expect(r.intakes.single.medId, r.meds.single.id);
      final pages = requests.where((u) => u.path.endsWith('minute_samples') && u.queryParameters['simulated'] == 'eq.true');
      expect(pages.map((u) => u.queryParameters['offset']), ['0', '1000']);
      final tapping = requests.singleWhere((u) => u.path.endsWith('test_results'));
      expect(tapping.queryParametersAll['started_at'], [
        'gte.${DateTime(2026, 10, 1).toUtc().toIso8601String()}',
        'lt.${DateTime(2026, 12, 1).toUtc().toIso8601String()}',
      ]);
    });

    test('testele făcute cu telefonul se văd și lângă date simulate, și fără nicio mănușă', () async {
      String? filter(String table) => requests.singleWhere((u) => u.path.endsWith(table)).queryParameters['simulated'];
      final range = (from: DateTime(2026, 10, 1), to: DateTime(2026, 12, 1));
      await clinicWith().record(patient, from: range.from, to: range.to);
      expect((filter('/sessions'), filter('/test_results')), ('in.("false","true")', 'in.("false","true")'));

      requests.clear();
      final phoneOnly = await clinicWith(simulatedMinutes: 0).record(patient, from: range.from, to: range.to);
      expect((filter('/sessions'), filter('/test_results')), ('in.("false")', 'in.("false")'));
      expect(phoneOnly.simulated, isFalse);
      expect(phoneOnly.samples, isEmpty);
      expect(phoneOnly.voices.map((p) => p.value), [22]);
    });

    test('rezultatele unei sesiuni: doar numerele din ce a trimis pacientul', () async {
      final r = (await clinicWith().sessionResults('ffffffff-0000-0000-0000-000000000001')).single;
      expect((r.test, r.value), ('voice', 40));
      expect(r.metrics, {'index_version': 3, 'tremor_hz': 5.1});
      expect(r.trace, [1, 2]);
      expect(requests.single.queryParameters['session_id'], 'eq.ffffffff-0000-0000-0000-000000000001');
    });

    test('medicul primește doar câmpurile de care are nevoie: lista vine din funcția serverului, nu din profiluri', () async {
      final patients = await clinicWith().patients();
      expect(patients.single.nameAndAge, 'Ion Popescu, 68 de ani');
      expect(requests.map((u) => u.path), ['/rest/v1/rpc/linked_patients']);
    });

    test('accesul oprit de pacient dă un mesaj clar, nu un ecran gol', () async {
      await expectLater(
        clinicWith(linked: false).record(patient, from: DateTime(2026, 10, 1), to: DateTime(2026, 12, 1)),
        throwsA(isA<ClinicException>().having((e) => e.message, 'mesaj', 'Pacientul ți-a oprit accesul la date.')),
      );
    });

    test('rezumatul listei citește tot grupul, cu motivele de urmărit', () async {
      final all = await clinicWith(simulatedMinutes: 30).summaries(now: DateTime(2026, 11, 2));
      expect(all.single.patient.id, patient);
      expect(all.single.risks.keys, contains(RiskFlag.impact));
    });

    test('fiecare răspuns la cod are mesajul lui', () async {
      for (final (status, message) in [
        ('code_not_found', 'Nu există niciun pacient cu acest cod'),
        ('already_linked', 'Pacientul e deja în lista ta'),
        ('rate_limited', 'Prea multe încercări'),
        ('not_a_doctor', 'Doar conturile de medic verificate'),
      ]) {
        await expectLater(
          clinicWith(linkStatus: status).linkPatient('ZZZ-ZZZ'),
          throwsA(isA<ClinicException>().having((e) => e.message, status, startsWith(message))),
        );
      }
      requests.clear();
      await expectLater(clinicWith().linkPatient('12'), throwsA(isA<ClinicException>()));
      expect(requests, isEmpty);
      await clinicWith().linkPatient('k7p3qx');
    });
  });
}
