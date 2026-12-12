import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:manusa_app/auth/auth.dart';
import 'package:manusa_app/auth/supabase_auth.dart';
import 'package:manusa_app/data/clinic_repository.dart';
import 'package:manusa_app/data/supabase_clinic.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase/supabase.dart' as sb;

void main() {
  group('restaurarea contului real și linkurile de e-mail', () {
    const userId = 'aaaaaaaa-0000-0000-0000-000000000001';
    final profile = {'id': userId, 'role': 'patient', 'full_name': 'Pacient de test', 'email': 'test@example.com'};

    Future<(SupabaseAuth, SharedPreferences, sb.SupabaseClient)> authenticated() async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final payload = base64Url.encode(utf8.encode(jsonEncode({'sub': userId, 'exp': 4102444800}))).replaceAll('=', '');
      final client = sb.SupabaseClient(
        'https://exemplu.supabase.co',
        'sb_publishable_test',
        authOptions: const sb.AuthClientOptions(autoRefreshToken: false),
        httpClient: MockClient((req) async {
          final data = req.url.path.endsWith('/token')
              ? {
                  'access_token': 'eyJhbGciOiJIUzI1NiJ9.$payload.test',
                  'refresh_token': 'test-refresh',
                  'token_type': 'bearer',
                  'expires_in': 3600,
                  'user': {'id': userId, 'aud': 'authenticated', 'created_at': '2026-01-01T00:00:00Z'},
                }
              : req.url.path.endsWith('/profiles')
              ? profile
              : <String, Object>{};
          return http.Response(jsonEncode(data), 200, request: req, headers: {'content-type': 'application/json'});
        }),
      );
      addTearDown(client.dispose);
      final auth = SupabaseAuth(client, prefs);
      await auth.signIn('test@example.com', 'test12345');
      return (auth, prefs, client);
    }

    test('profilul salvat aparține sesiunii curente; logout îl șterge', () async {
      final (auth, prefs, _) = await authenticated();
      expect(auth.restore()?.id, userId);
      await prefs.setString('auth.profile', jsonEncode({...profile, 'id': 'alt-cont'}));
      expect(auth.restore(), isNull);
      await auth.signOut();
      expect(prefs.getString('auth.profile'), isNull);
      expect(prefs.getBool('auth.remember'), isNull);
      expect(auth.restore(), isNull);
    });

    for (final invalid in ['{invalid', '[]', '{"id":42}']) {
      test('un profil local deteriorat nu blochează pornirea: $invalid', () async {
        final (auth, prefs, _) = await authenticated();
        await prefs.setString('auth.profile', invalid);
        expect(auth.restore(), isNull);
        expect(prefs.getString('auth.profile'), isNull);
      });
    }

    test('resetarea parolei revine în aplicație pe telefon și în subfolderul corect pe web', () {
      final base = Uri.parse('https://seress26.github.io/Smart-Glove1/?code=secret#access_token=secret');
      expect(passwordResetRedirect(web: false, base: base), 'ro.manusa.app://login-callback');
      expect(passwordResetRedirect(web: true, base: base), 'https://seress26.github.io/Smart-Glove1/');
      expect(passwordResetRedirect(web: true, base: Uri.parse('http://localhost:8765/')), 'http://localhost:8765/');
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
      expect((u.role, u.details, u.code, u.shortName), (UserRole.patient, '68 ani · boala Parkinson', 'K7P-3QX', 'Ion'));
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
      expect(patientFromProfile({'id': 'x', 'full_name': 'Ana', 'age': null, 'diagnosis': ''}).details, '');
      expect(patientFromProfile({'id': 'x', 'full_name': 'Ana', 'age': 70, 'diagnosis': ''}).nameAndAge, 'Ana, 70 ani');
    });
  });

  group('medicul citește de pe server', () {
    const patient = 'cccccccc-0000-0000-0000-00000000000c';
    final requests = <Uri>[];

    /// Un server PostgREST mic: pacientul are doar date simulate, 1.500 de minute (deci 2 pagini).
    SupabaseClinic clinicWith({int simulatedMinutes = 1500, int patientCount = 1, bool linkFails = false}) {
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
        if (table == 'link_patient') {
          return linkFails
              ? http.Response(jsonEncode({'code': 'P0002', 'message': 'code_not_found', 'details': null, 'hint': null}), 400, request: req)
              : http.Response(jsonEncode(patient), 200, request: req);
        }
        switch (table) {
          case 'profiles':
            final row = {'id': patient, 'full_name': 'Ion Popescu', 'age': 68, 'diagnosis': 'boala Parkinson', 'threshold': 55};
            final offset = int.parse(q['offset'] ?? '0');
            final limit = int.parse(q['limit'] ?? '1000');
            body = q['id'] != null
                ? row
                : [
                    for (var i = 0; i < patientCount; i++) {...row, 'id': '$patient-$i'},
                  ].skip(offset).take(limit).toList();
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
                'simulated': q['simulated'] == 'eq.true',
              },
            ];
          case 'test_results':
            body = [
              {'value': 3.4},
              {'value': 3.0},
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
      expect(r.tapping, [3.0, 3.4]); // cronologic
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

    test('lista pacienților nu se oprește la limita primei pagini', () async {
      final patients = await clinicWith(patientCount: 1500).patients();
      expect(patients, hasLength(1500));
      final pages = requests.where((u) => u.path.endsWith('profiles'));
      expect(pages.map((u) => u.queryParameters['offset']), ['0', '1000']);
    });

    test('codul greșit dă un mesaj clar', () async {
      await expectLater(
        clinicWith(linkFails: true).linkPatient('ZZZ-ZZZ'),
        throwsA(isA<ClinicException>().having((e) => e.message, 'mesaj', startsWith('Nu există niciun pacient cu acest cod'))),
      );
      await expectLater(clinicWith().linkPatient('12'), throwsA(isA<ClinicException>()));
      await clinicWith().linkPatient('k7p3qx');
    });
  });
}
