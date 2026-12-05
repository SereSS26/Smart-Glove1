import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:manusa_app/auth/auth.dart';
import 'package:manusa_app/auth/supabase_auth.dart';
import 'package:manusa_app/data/supabase_clinic.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase/supabase.dart' as sb;

/// Verificare explicită, prin autentificarea și repository-ul folosite de aplicație:
/// flutter test tool/auth_live_readonly_test.dart \
///   --dart-define-from-file=config/supabase.json --reporter expanded
///
/// Nu creează conturi, legături sau date clinice și nu modifică roluri. Clientul
/// blochează orice scriere în baza de date înainte de a trimite cererea.
/// Conturile demo sunt fictive; se pot suprascrie cu --dart-define pentru
/// LIVE_PATIENT_EMAIL/PASSWORD și LIVE_DOCTOR_EMAIL/PASSWORD.
class _ReadOnlyClient extends http.BaseClient {
  final http.Client _inner = http.Client();

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    final authSession = request.url.path == '/auth/v1/token' || request.url.path == '/auth/v1/logout';
    if (request.method != 'GET' && !(request.method == 'POST' && authSession)) {
      throw StateError('Verificarea read-only a blocat o scriere: ${request.method} ${request.url.path}');
    }
    return _inner.send(request);
  }

  @override
  void close() => _inner.close();
}

const _url = String.fromEnvironment('SUPABASE_URL');
const _key = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');
const _patientEmail = String.fromEnvironment('LIVE_PATIENT_EMAIL', defaultValue: 'pacient@manusa.ro');
const _patientPassword = String.fromEnvironment('LIVE_PATIENT_PASSWORD', defaultValue: 'pacient123');
const _doctorEmail = String.fromEnvironment('LIVE_DOCTOR_EMAIL', defaultValue: 'medic@manusa.ro');
const _doctorPassword = String.fromEnvironment('LIVE_DOCTOR_PASSWORD', defaultValue: 'medic123');

void main() {
  test('login real pacient și medic, evoluție și separarea datelor (read-only)', () async {
    expect(_url, isNotEmpty, reason: 'Adaugă --dart-define-from-file=config/supabase.json');
    expect(_key, isNotEmpty, reason: 'Lipsește cheia publică Supabase.');
    final transport = _ReadOnlyClient();
    final client = sb.SupabaseClient(_url, _key, httpClient: transport, authOptions: const sb.AuthClientOptions(autoRefreshToken: false));
    addTearDown(() async {
      await client.dispose();
      transport.close();
    });
    // Acesta este un test manual Flutter, păstrat în tool/ ca să nu ruleze în CI offline.
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final auth = SupabaseAuth(client, prefs);

    // Vizitatorii nu primesc rânduri clinice, indiferent dacă serverul răspunde
    // cu o listă goală (RLS) sau cu lipsă de privilegii la nivelul tabelei.
    try {
      expect(await client.from('sessions').select('id').limit(1), isEmpty);
    } on sb.PostgrestException catch (e) {
      expect(e.code, anyOf('42501', 'PGRST301', 'PGRST302'));
    }
    stdout.writeln('✓ accesul anonim la sesiuni este refuzat');

    final patient = await auth.signIn(_patientEmail, _patientPassword);
    expect(patient.role, UserRole.patient);
    expect(auth.restore()?.id, patient.id);
    final ownPatients = await client.from('profiles').select('id').eq('role', 'patient');
    expect(ownPatients.map((p) => p['id']), [patient.id]);
    await client.from('sessions').select('id').eq('user_id', patient.id).limit(1);
    await auth.signOut();
    expect(auth.restore(), isNull);
    stdout.writeln('✓ pacient: login, profil, sesiune restaurată și logout');

    final doctor = await auth.signIn(_doctorEmail, _doctorPassword);
    expect(doctor.role, UserRole.doctor);
    final clinic = SupabaseClinic(client);
    final patients = await clinic.patients();
    expect(patients, isNotEmpty, reason: 'Medicul de test trebuie să aibă cel puțin un pacient asociat.');
    final links = await client.from('care_links').select('doctor_id, patient_id');
    expect(links.every((l) => l['doctor_id'] == doctor.id), isTrue);
    expect(patients.map((p) => p.id).toSet(), links.map((l) => l['patient_id'] as String).toSet());

    final now = DateTime.now();
    final to = DateTime(now.year, now.month, now.day + 1);
    final from = DateTime(now.year, now.month, now.day - 89);
    var sessions = 0;
    var samples = 0;
    for (final p in patients) {
      final record = await clinic.record(p.id, from: from, to: to);
      expect(record.patient.id, p.id);
      expect(record.samples.every((s) => !s.at.isBefore(from) && s.at.isBefore(to)), isTrue);
      expect(record.sessions.every((s) => !s.startedAt.isBefore(from) && s.startedAt.isBefore(to)), isTrue);
      sessions += record.sessions.length;
      samples += record.samples.length;
    }
    expect(sessions, greaterThan(0), reason: 'Conturile demo trebuie să aibă istoric pentru evoluție.');
    expect(samples, greaterThan(0));
    final summaries = await clinic.summaries(now: now);
    expect(summaries.map((summary) => summary.patient.id).toSet(), patients.map((patient) => patient.id).toSet());
    final otherPatient = patients.firstWhere((p) => p.id != patient.id).id;
    stdout.writeln('✓ medic: ${patients.length} pacienți asociați; $sessions sesiuni și $samples eșantioane în 90 zile');
    await auth.signOut();

    await auth.signIn(_patientEmail, _patientPassword);
    expect(await client.from('profiles').select('id').eq('id', otherPatient), isEmpty);
    for (final table in ['sessions', 'minute_samples', 'test_results', 'medications', 'intakes']) {
      expect(await client.from(table).select('user_id').eq('user_id', otherPatient).limit(1), isEmpty, reason: table);
    }
    await auth.signOut();
    stdout.writeln('✓ pacientul nu poate citi profilul sau datele altui pacient; nicio scriere clinică executată');
  }, timeout: const Timeout(Duration(minutes: 3)));
}
