import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:manusa_app/auth/auth.dart';
import 'package:manusa_app/auth/doctor_verification.dart';
import 'package:manusa_app/auth/supabase_auth.dart';
import 'package:manusa_app/core/contract.dart';
import 'package:manusa_app/data/care_team.dart';
import 'package:manusa_app/data/clinic_repository.dart';
import 'package:manusa_app/data/db/app_database.dart';
import 'package:manusa_app/data/db/models.dart';
import 'package:manusa_app/data/medication_repository.dart';
import 'package:manusa_app/data/medications.dart';
import 'package:manusa_app/data/secure_store.dart';
import 'package:manusa_app/data/supabase_clinic.dart';
import 'package:manusa_app/data/sync/remote_store.dart';
import 'package:manusa_app/data/sync/sync_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supabase/supabase.dart' as sb;
import 'package:uuid/uuid.dart';

/// Dovada că nimeni nu vede datele altcuiva, prin codul aplicației, un server Auth și unul PostgREST adevărate.
/// Creează conturi și date, deci pornește numai pe o bază locală:
///
///   supabase start
///   psql postgresql://postgres:postgres@127.0.0.1:54322/postgres -Atc "select private.create_doctor_invite('test')"
///   flutter test tool/rls_check_test.dart --reporter expanded --dart-define=SUPABASE_URL=http://127.0.0.1:54321 \
///     --dart-define=SUPABASE_PUBLISHABLE_KEY=CHEIE --dart-define=DOCTOR_INVITE=COD
///
/// CHEIE e cea din „supabase status”, iar COD e rezultatul comenzii psql.
/// Pentru proiectul live există `auth_live_readonly_test.dart`, care nu scrie nimic.
const _url = String.fromEnvironment('SUPABASE_URL');
const _key = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');
const _invite = String.fromEnvironment('DOCTOR_INVITE');

const _patientTables = ['sessions', 'minute_samples', 'test_results', 'medications', 'intakes', 'motor_states', 'safety_events'];

/// Un om cu telefonul lui: client, sesiune și date proprii.
class _Person {
  _Person(this.client, this.auth, this.password);

  final sb.SupabaseClient client;
  final SupabaseAuth auth;
  final String password;
  late AppUser user;

  Future<List<Map<String, dynamic>>> read(String table) async => await client.from(table).select();
}

final _run = DateTime.now().millisecondsSinceEpoch;
var _count = 0;

sb.SupabaseClient _client() {
  final client = sb.SupabaseClient(
    _url,
    _key,
    authOptions: const sb.AuthClientOptions(autoRefreshToken: false, authFlowType: sb.AuthFlowType.implicit),
  );
  addTearDown(client.dispose);
  return client;
}

Future<_Person> _signUp(String name, {bool medicalStaff = false}) async {
  final client = _client();
  final password = 'Test-$_run-${_count++}', prefs = await SharedPreferences.getInstance();
  final person = _Person(client, SupabaseAuth(client, prefs, SecureStore.plain(prefs)), password);
  person.user = await person.auth.signUp(
    name: name,
    email: '${name.toLowerCase().replaceAll(' ', '.')}.$_run@exemplu.ro',
    password: password,
    age: medicalStaff ? null : 60,
    diagnosis: medicalStaff ? '' : 'tremor esențial',
    medicalStaff: medicalStaff,
  );
  return person;
}

/// Câte un rând în fiecare tabelă cu date medicale.
Future<void> _addData(_Person p) async {
  const uuid = Uuid();
  final session = uuid.v4(), medication = uuid.v4(), now = DateTime.now().toUtc().toIso8601String(), user = {'user_id': p.user.id};
  await p.client.from('sessions').insert({...user, 'id': session, 'started_at': now, 'ended_at': now, 'activity': 0});
  await p.client.from('minute_samples').insert({
    ...user,
    'session_id': session,
    'minute': now,
    'freq': 5,
    'rms': 0.1,
    'idx': 40,
    'idx_max': 50,
    'state': 0,
  });
  await p.client.from('test_results').insert({
    ...user,
    'id': uuid.v4(),
    'session_id': session,
    'test': 'rest',
    'started_at': now,
    'ended_at': now,
    'value': 40,
  });
  await p.client.from('medications').insert({...user, 'id': medication, 'name': 'Madopar', 'color': 0, 'created_at': now});
  await p.client.from('intakes').insert({...user, 'med_id': medication, 'scheduled_at': now, 'status': 'taken'});
  await p.client.from('motor_states').insert({...user, 'recorded_at': now, 'kind': 'on'});
  await p.client.from('safety_events').insert({...user, 'recorded_at': now, 'outcome': 'ok'});
}

/// Un telefon cu baza goală, pe care [p] tocmai a intrat în cont.
Future<(AppDatabase, SyncService)> _phone(_Person p) async {
  sqfliteFfiInit();
  final folder = Directory.systemTemp.createTempSync('manusa_telefon');
  final db = await AppDatabase.open('${folder.path}/telefon.db', factory: databaseFactoryFfi);
  addTearDown(() async {
    await db.close();
    folder.deleteSync(recursive: true);
  });
  db.userId = p.user.id;
  return (db, SyncService(db.raw, SupabaseRemoteStore(p.client), userId: p.user.id));
}

/// Ale cui date vede [who], din toate tabelele.
Future<Set<String>> _seenBy(_Person who) async => {
  for (final table in _patientTables)
    for (final row in await who.read(table)) row['user_id'] as String,
};

/// Cererea trebuie refuzată de server sau să nu schimbe niciun rând.
Future<void> _refused(String what, Future<dynamic> Function() request) async {
  try {
    expect(await request(), anyOf(isNull, isEmpty), reason: what);
  } on sb.PostgrestException catch (e) {
    expect(e.code, anyOf('42501', 'PGRST202', 'PGRST205', 'P0001', '23514'), reason: '$what: ${e.message}');
  }
  stdout.writeln('  ✓ refuzat: $what');
}

void main() {
  // ignore: invalid_use_of_visible_for_testing_member
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('fiecare vede doar datele lui, iar medicul doar pacienții care i-au dat codul', () async {
    if (_url.isEmpty || _key.isEmpty || _invite.isEmpty) fail('Lipsesc parametrii --dart-define scriși la începutul fișierului.');
    final host = Uri.parse(_url).host;
    if (!const {'127.0.0.1', 'localhost', '::1'}.contains(host)) {
      fail('Testul creează conturi: rulează numai pe o bază locală, nu pe $host.');
    }

    final ana = await _signUp('Ana Radu'), ion = await _signUp('Ion Popa');
    await _addData(ana);
    await _addData(ion);
    expect(await _seenBy(ana), {ana.user.id});
    expect(await _seenBy(ion), {ion.user.id});
    expect((await ana.read('profiles')).map((r) => r['id']), [ana.user.id]);
    stdout.writeln('✓ doi pacienți: fiecare vede doar profilul și datele lui');

    // Pe un telefon nou, Ana primește tot ce e în contul ei. Înregistrarea de 20 de ore vine pe pagini.
    final (oldPhone, oldSync) = await _phone(ana);
    final (newPhone, newSync) = await _phone(ana);
    final start = DateTime.now().subtract(const Duration(days: 1)), oldMeds = MedicationRepository(oldPhone.raw, userId: ana.user.id);
    final long = await oldPhone.startSession(at: start, activity: HandState.rest, simulated: false);
    await oldPhone.addSamples(long, [
      for (var i = 0; i < 1200; i++)
        SampleRecord(
          at: start.add(Duration(minutes: i)),
          frequency: 5,
          rms: 0.1,
          index: 40,
          state: HandState.rest,
          fingers: const [10, 20, null, null, null],
        ),
    ]);
    await oldPhone.finishSession(long, at: start.add(const Duration(hours: 20)));
    await oldMeds.save(Medication(name: 'Sinemet', times: const ['08:00', '20:00'], dose: 0.5, stock: 29.5, createdAt: start));
    final sent = await oldSync.push();
    expect((sent.sessions, sent.minutes, sent.medications, sent.medicationsHere), (1, 1200, 1, 1));

    expect((await newSync.push()).medicationsHere, 2);
    expect(await newSync.pull(), 5);
    final counts = {
      'sessions': 2,
      'samples': 1201,
      'test_results': 1,
      'medications': 2,
      'intakes': 1,
      'motor_states': 1,
      'safety_events': 1,
    };
    for (final MapEntry(key: table, value: count) in counts.entries) {
      expect(await newPhone.raw.query(table), hasLength(count), reason: table);
    }
    expect(((await newSync.push()).total, await newSync.pull()), (0, 0));

    // Ce se schimbă pe unul ajunge pe celălalt: un medicament șters și pragul de alertă.
    final newMeds = MedicationRepository(newPhone.raw, userId: ana.user.id);
    final sinemet = (await newMeds.medications()).singleWhere((m) => m.name == 'Sinemet');
    expect((sinemet.times.join(' '), sinemet.dose, sinemet.stock), ('08:00 20:00', 0.5, 29.5));
    await newMeds.delete(sinemet.id!);
    await newSync.push();
    expect((await oldSync.push()).medicationsHere, 1);
    expect((await oldMeds.medications()).map((m) => m.name), ['Madopar']);
    expect((await newSync.syncThreshold(60), await newSync.syncThreshold(45), await oldSync.syncThreshold(60)), (60, 45, 45));
    stdout.writeln('✓ același cont pe două telefoane: cel nou primește tot istoricul, iar schimbările ajung și pe celălalt');

    // Fără cont.
    final stranger = _client();
    for (final table in [..._patientTables, 'profiles', 'care_links', 'doctor_verification_requests', 'audit_events']) {
      await _refused('vizitatorul citește $table', () => stranger.from(table).select().limit(1));
    }
    await _refused('vizitatorul leagă un pacient', () => stranger.rpc<dynamic>('link_patient', params: {'patient_code': ana.user.code}));

    // Un pacient nu poate umbla la datele altuia și nici la rolul lui.
    await _refused(
      'pacientul schimbă sesiunile altuia',
      () => ana.client.from('sessions').update({'note': 'x'}).eq('user_id', ion.user.id).select(),
    );
    await _refused('pacientul șterge sesiunile altuia', () => ana.client.from('sessions').delete().eq('user_id', ion.user.id).select());
    await _refused(
      'pacientul scrie date în numele altuia',
      () => ana.client.from('motor_states').insert({'user_id': ion.user.id, 'recorded_at': '2026-12-31T00:00:00Z', 'kind': 'off'}).select(),
    );
    for (final values in [
      {'role': 'doctor'},
      {'patient_code': 'AAAAAA'},
    ]) {
      await _refused(
        'pacientul își schimbă ${values.keys.first}',
        () => ana.client.from('profiles').update(values).eq('id', ana.user.id).select(),
      );
    }
    await _refused(
      'pacientul se leagă singur ca medic',
      () => ana.client.from('care_links').insert({'doctor_id': ana.user.id, 'patient_id': ion.user.id}).select(),
    );
    await expectLater(SupabaseClinic(ana.client).linkPatient(ion.user.code!), throwsA(isA<ClinicException>()));

    // Rolul cerut de telefon la înscriere nu contează.
    final cheater = _client();
    final reply = await cheater.auth.signUp(
      email: 'rol.$_run@exemplu.ro',
      password: 'Test-$_run-rol',
      data: {'full_name': 'Rol Cerut', 'role': 'doctor'},
    );
    expect((await cheater.from('profiles').select('role').eq('id', reply.user!.id).single())['role'], 'patient');
    stdout.writeln('✓ „role: doctor” trimis la înscriere e ignorat: contul e de pacient');

    // Personalul medical nu vede nimic până la verificare, nici cu un cod de pacient corect.
    final doctor = await _signUp('Mihai Stan', medicalStaff: true);
    expect(doctor.user.role, UserRole.pendingDoctor);
    final clinic = SupabaseClinic(doctor.client);
    await expectLater(clinic.linkPatient(ana.user.code!), throwsA(isA<ClinicException>()));
    expect(await clinic.patients(), isEmpty);
    expect(await _seenBy(doctor), isEmpty);
    final verification = DoctorVerification(doctor.client);
    await verification.submit(
      const DoctorRequest(fullName: 'Mihai Stan', specialty: 'Neurologie', clinic: 'Clinica Exemplu', licenseRef: 'A12345'),
    );
    await _refused(
      'medicul își aprobă singur cererea',
      () => doctor.client.from('doctor_verification_requests').update({'status': 'approved'}).eq('user_id', doctor.user.id).select(),
    );
    expect((await verification.request())!.status, DoctorRequestStatus.pending);
    await expectLater(verification.redeem('GRESIT-0000'), throwsA(isA<AuthException>()));
    expect((await doctor.auth.refresh()).role, UserRole.pendingDoctor);
    stdout.writeln('✓ medicul neverificat: niciun pacient și niciun rând medical, nici cu codul corect al unui pacient');

    await verification.redeem(_invite);
    expect((doctor.user = await doctor.auth.refresh()).role, UserRole.doctor);
    expect(await _seenBy(doctor), isEmpty);
    await clinic.linkPatient(ana.user.code!);
    expect((await clinic.patients()).map((p) => p.id), [ana.user.id]);
    expect(await _seenBy(doctor), {ana.user.id});
    await _refused(
      'medicul schimbă datele pacientului',
      () => doctor.client.from('sessions').update({'note': 'x'}).eq('user_id', ana.user.id).select(),
    );
    await _refused(
      'medicul șterge datele pacientului',
      () => doctor.client.from('medications').delete().eq('user_id', ana.user.id).select(),
    );
    final now = DateTime.now();
    await expectLater(
      clinic.record(ion.user.id, from: now.subtract(const Duration(days: 1)), to: now.add(const Duration(days: 1))),
      throwsA(isA<ClinicException>()),
    );
    stdout.writeln('✓ medicul verificat: o vede numai pe pacienta care i-a dat codul, fără drept de scriere');

    // Invitația e de unică folosință.
    final second = await _signUp('Elena Dinu', medicalStaff: true);
    await expectLater(DoctorVerification(second.client).redeem(_invite), throwsA(isA<AuthException>()));
    expect((await second.auth.refresh()).role, UserRole.pendingDoctor);
    stdout.writeln('✓ invitația folosită nu mai merge a doua oară');

    // Pacienta oprește accesul.
    final team = CareTeam(ana.client);
    expect((await team.doctors()).map((d) => d.id), [doctor.user.id]);
    final oldCode = ana.user.code!;
    await team.revoke(doctor.user.id);
    expect(await clinic.patients(), isEmpty);
    expect(await _seenBy(doctor), isEmpty);
    await expectLater(clinic.linkPatient(oldCode), throwsA(isA<ClinicException>()));
    expect((ana.user = await ana.auth.refresh()).code, isNot(oldCode));
    stdout.writeln('✓ după oprirea accesului, medicul nu mai vede nimic și codul vechi nu mai merge');

    // Ștergerea contului.
    await clinic.linkPatient(ana.user.code!);
    await expectLater(ana.auth.deleteAccount('altă parolă'), throwsA(isA<AuthException>()));
    expect(await _seenBy(doctor), {ana.user.id});
    await ana.auth.deleteAccount(ana.password);
    expect(await _seenBy(doctor), isEmpty);
    expect(await clinic.patients(), isEmpty);
    await expectLater(ana.auth.signIn(ana.user.email, ana.password), throwsA(isA<AuthException>()));
    expect(await _seenBy(ion), {ion.user.id});
    stdout.writeln('✓ contul șters nu mai are date și nu se mai poate intra în el; datele celorlalți sunt neatinse');
  }, timeout: const Timeout(Duration(minutes: 3)));
}
