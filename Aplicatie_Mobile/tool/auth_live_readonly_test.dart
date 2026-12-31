import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:manusa_app/auth/auth.dart';
import 'package:manusa_app/auth/supabase_auth.dart';
import 'package:manusa_app/data/secure_store.dart';
import 'package:manusa_app/data/supabase_clinic.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase/supabase.dart' as sb;

/// Verificarea proiectului live după o migrare, prin autentificarea și clinica folosite de aplicație:
///
///   flutter test tool/auth_live_readonly_test.dart --reporter expanded \
///     --dart-define-from-file=config/supabase.json --dart-define-from-file=conturi.json
///
/// `conturi.json` rămâne pe calculatorul tău și conține LIVE_PATIENT_EMAIL, LIVE_PATIENT_PASSWORD,
/// LIVE_DOCTOR_EMAIL și LIVE_DOCTOR_PASSWORD: un pacient și un medic verificat, care are cel puțin un alt pacient.
///
/// Nu creează conturi, legături sau date și nu schimbă roluri: clientul blochează orice scriere înainte
/// de a trimite cererea. Dovada completă a izolării, cu scrieri, e `rls_check_test.dart`, pe o bază locală.
class _ReadOnlyClient extends http.BaseClient {
  final http.Client _inner = http.Client();

  /// Singurele cereri POST permise: intrarea și ieșirea din cont și cele două liste citite prin funcții.
  static const _allowedPosts = {'/auth/v1/token', '/auth/v1/logout', '/rest/v1/rpc/linked_patients', '/rest/v1/rpc/linked_doctors'};

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    if (request.method != 'GET' && !(request.method == 'POST' && _allowedPosts.contains(request.url.path))) {
      throw StateError('Verificarea a blocat o scriere: ${request.method} ${request.url.path}');
    }
    return _inner.send(request);
  }

  @override
  void close() => _inner.close();
}

const _url = String.fromEnvironment('SUPABASE_URL');
const _key = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');
const _patientEmail = String.fromEnvironment('LIVE_PATIENT_EMAIL');
const _patientPassword = String.fromEnvironment('LIVE_PATIENT_PASSWORD');
const _doctorEmail = String.fromEnvironment('LIVE_DOCTOR_EMAIL');
const _doctorPassword = String.fromEnvironment('LIVE_DOCTOR_PASSWORD');

const _patientTables = ['sessions', 'minute_samples', 'test_results', 'medications', 'intakes', 'motor_states', 'safety_events'];

void main() {
  test('intrarea în cont și separarea datelor pe proiectul live, fără nicio scriere', () async {
    if ([_url, _key, _patientEmail, _patientPassword, _doctorEmail, _doctorPassword].any((v) => v.isEmpty)) {
      fail('Lipsesc parametrii --dart-define scriși la începutul fișierului.');
    }
    final transport = _ReadOnlyClient();
    final client = sb.SupabaseClient(_url, _key, httpClient: transport, authOptions: const sb.AuthClientOptions(autoRefreshToken: false));
    addTearDown(() async {
      await client.dispose();
      transport.close();
    });
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final auth = SupabaseAuth(client, prefs, SecureStore.plain(prefs));

    // Vizitatorii nu primesc rânduri, fie că serverul răspunde cu o listă goală, fie că refuză cererea.
    for (final table in [..._patientTables, 'profiles', 'care_links']) {
      try {
        expect(await client.from(table).select().limit(1), isEmpty, reason: table);
      } on sb.PostgrestException catch (e) {
        expect(e.code, anyOf('42501', 'PGRST301', 'PGRST302'), reason: table);
      }
    }
    stdout.writeln('✓ fără cont nu se citește nimic');

    final doctor = await auth.signIn(_doctorEmail, _doctorPassword);
    expect(doctor.role, UserRole.doctor);
    final clinic = SupabaseClinic(client);
    final patients = await clinic.patients();
    expect(patients, isNotEmpty, reason: 'Medicul de test trebuie să aibă cel puțin un pacient.');
    final linked = patients.map((p) => p.id).toSet();
    for (final table in _patientTables) {
      final seen = (await client.from(table).select('user_id').limit(1000)).map((r) => r['user_id'] as String).toSet();
      expect(linked.containsAll(seen), isTrue, reason: '$table: medicul vede date ale unor pacienți nelegați de el');
    }
    expect((await clinic.summaries(now: DateTime.now())).map((s) => s.patient.id).toSet(), linked);
    stdout.writeln('✓ medicul: ${patients.length} pacienți și numai datele lor');
    await auth.signOut();

    final patient = await auth.signIn(_patientEmail, _patientPassword);
    expect(patient.role, UserRole.patient);
    expect(auth.restore()?.id, patient.id);
    expect((await client.from('profiles').select('id')).map((r) => r['id']), [patient.id]);
    final other = linked.firstWhere((id) => id != patient.id, orElse: () => fail('Medicul de test are nevoie de încă un pacient.'));
    for (final table in _patientTables) {
      expect(await client.from(table).select('user_id').neq('user_id', patient.id).limit(1), isEmpty, reason: table);
      expect(await client.from(table).select('user_id').eq('user_id', other).limit(1), isEmpty, reason: table);
    }
    await auth.signOut();
    expect(auth.restore(), isNull);
    stdout.writeln('✓ pacientul: doar profilul și datele lui');
  }, timeout: const Timeout(Duration(minutes: 3)));
}
