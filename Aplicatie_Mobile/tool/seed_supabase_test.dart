import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:manusa_app/core/tests.dart';
import 'package:manusa_app/data/db/app_database.dart';
import 'package:manusa_app/data/demo_clinic.dart';
import 'package:manusa_app/data/db/models.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supabase/supabase.dart';
import 'package:uuid/uuid.dart';

/// Pune pe server conturile demo: medicul, Ion Popescu și cei 4 pacienți fictivi, toți legați de medic,
/// cu 90 de zile de date pentru pacienții fictivi (aceleași ca în clinica demo din aplicație).
/// Datele lui Ion vin de pe telefon (Setări › Adaugă date demo → sincronizare).
///
/// Nu e un test propriu-zis și nu rulează cu `flutter test`. Se pornește manual, după ce în Dashboard
/// e oprit „Confirm email” (Authentication › Sign In / Providers › Email):
///   flutter test tool/seed_supabase_test.dart --dart-define-from-file=config/supabase.json
/// Poate fi rulat de mai multe ori: conturile existente se refolosesc, datele fictive se refac.
///
/// Rolul de medic nu se poate da din aplicație. Dacă lipsește, scriptul afișează comanda SQL de rulat.
const _url = String.fromEnvironment('SUPABASE_URL');
const _key = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');

const _doctor = (email: 'medic@manusa.ro', password: 'medic123', name: 'Dr. Andreea Pavel', details: 'Neurolog');
const _ion = (email: 'pacient@manusa.ro', password: 'pacient123', name: 'Ion Popescu', age: 68, diagnosis: 'boala Parkinson');
const _demoPassword = 'demo12345';

String _emailOf(String name) {
  const plain = {'ă': 'a', 'â': 'a', 'î': 'i', 'ș': 's', 'ş': 's', 'ț': 't', 'ţ': 't'};
  final ascii = name.toLowerCase().split('').map((c) => plain[c] ?? c).join();
  return '${ascii.replaceAll(' ', '.')}@demo.manusa.ro';
}

void main() {
  test('conturile demo pe Supabase', () async {
    if (_url.isEmpty || _key.isEmpty) fail('Pornește cu --dart-define-from-file=config/supabase.json');
    final client = SupabaseClient(_url, _key, authOptions: const AuthClientOptions(authFlowType: AuthFlowType.implicit));

    Future<Map<String, dynamic>> enter(String email, String password, Map<String, dynamic> meta) async {
      try {
        await client.auth.signInWithPassword(email: email, password: password);
      } on AuthException catch (e) {
        if (e.code != 'invalid_credentials') rethrow;
        final res = await client.auth.signUp(email: email, password: password, data: meta);
        if (res.session == null) {
          fail('Contul $email s-a creat, dar așteaptă confirmarea pe e-mail. Oprește „Confirm email” în Dashboard și rulează din nou.');
        }
      }
      final me = client.auth.currentUser!.id;
      return client.from('profiles').select().eq('id', me).single();
    }

    // Generatorul clinicii demo; baza de pe telefon nu e folosită pentru pacienții fictivi.
    sqfliteFfiInit();
    final db = await AppDatabase.open(inMemoryDatabasePath, factory: databaseFactoryFfi);
    final clinic = DemoClinic(db);
    final now = DateTime.now();
    final from = DateTime(now.year, now.month, now.day - 89);
    final to = DateTime(now.year, now.month, now.day + 1);
    const uuid = Uuid();
    String ts(DateTime t) => t.toUtc().toIso8601String();

    final codes = <String, String>{};

    // Ion Popescu: doar contul (datele vin de pe telefon).
    final ion = await enter(_ion.email, _ion.password, {'full_name': _ion.name, 'age': '${_ion.age}', 'diagnosis': _ion.diagnosis});
    codes[_ion.name] = ion['patient_code'] as String;
    stdout.writeln('✓ ${_ion.email} (${ion['patient_code']})');

    for (final p in DemoClinic.demoPatients) {
      final email = _emailOf(p.name);
      final profile = await enter(email, _demoPassword, {'full_name': p.name, 'age': '${p.age}', 'diagnosis': p.diagnosis});
      final me = profile['id'] as String;
      codes[p.name] = profile['patient_code'] as String;

      // Datele vechi se șterg (sesiunile și medicamentele trag după ele restul).
      await client.from('sessions').delete().eq('user_id', me);
      await client.from('medications').delete().eq('user_id', me);

      final r = await clinic.record(p.id, from: from, to: to);
      final chronological = [...r.sessions]..sort((a, b) => a.startedAt.compareTo(b.startedAt));
      final sessions = <Map<String, Object?>>[];
      final minutes = <Map<String, Object?>>[];
      final mornings = <(String, DateTime)>[];
      for (final s in chronological) {
        final id = uuid.v4();
        sessions.add({
          'id': id,
          'user_id': me,
          'started_at': ts(s.startedAt),
          'ended_at': ts(s.endedAt!),
          'activity': s.activity.code,
          'kind': s.kind.name,
          'note': s.note,
          'avg_freq': s.avgFrequency,
          'avg_index': s.avgIndex,
          'max_index': s.maxIndex,
          'alert_count': s.alertCount,
          'simulated': false,
        });
        if (s.startedAt.hour < 12) mornings.add((id, s.startedAt));
        // Eșantioanele sesiunii, adunate pe minute.
        final byMinute = <int, List<SampleRecord>>{};
        for (final x in r.samples) {
          if (x.at.isBefore(s.startedAt) || !x.at.isBefore(s.endedAt!)) continue;
          byMinute.putIfAbsent(x.at.millisecondsSinceEpoch ~/ 60000, () => []).add(x);
        }
        for (final MapEntry(key: m, value: xs) in byMinute.entries) {
          final idx = xs.map((x) => x.index);
          minutes.add({
            'session_id': id,
            'user_id': me,
            'minute': ts(DateTime.fromMillisecondsSinceEpoch(m * 60000)),
            'freq': xs.map((x) => x.frequency).reduce((a, b) => a + b) / xs.length,
            'rms': xs.map((x) => x.rms).reduce((a, b) => a + b) / xs.length,
            'idx': (idx.reduce((a, b) => a + b) / xs.length).round(),
            'idx_max': idx.reduce((a, b) => a > b ? a : b),
            'state': xs.first.state.code,
            'simulated': false,
          });
        }
      }
      // Tapping-ul: câte un test după sesiunile de dimineață, cele mai recente.
      final taps = <Map<String, Object?>>[];
      final slots = mornings.length >= r.tapping.length ? mornings.sublist(mornings.length - r.tapping.length) : mornings;
      for (var i = 0; i < slots.length && i < r.tapping.length; i++) {
        final (sessionId, at) = slots[i];
        taps.add({
          'id': uuid.v4(),
          'session_id': sessionId,
          'user_id': me,
          'test': TestKind.tappingGlove.id,
          'started_at': ts(at.add(const Duration(minutes: 1))),
          'ended_at': ts(at.add(const Duration(minutes: 1, seconds: 15))),
          'value': r.tapping[r.tapping.length - slots.length + i],
          'simulated': false,
        });
      }
      final medIds = <int, String>{};
      final meds = [
        for (final m in r.meds)
          {
            'id': medIds[m.id!] = uuid.v4(),
            'user_id': me,
            'name': m.name,
            'strength': m.strength,
            'form': m.form.name,
            'dose': m.dose,
            'times': m.times,
            'stock': m.stock,
            'pack_size': m.packSize,
            'warn_days': m.warnDays,
            'color': m.color,
            'active': m.active,
            'created_at': ts(m.createdAt),
          },
      ];
      final intakes = [
        for (final i in r.intakes)
          {
            'med_id': medIds[i.medId],
            'user_id': me,
            'scheduled_at': ts(i.scheduledAt),
            'status': i.status.name,
            'taken_at': i.at == null ? null : ts(i.at!),
          },
      ];

      Future<void> put(String table, List<Map<String, Object?>> rows) async {
        for (var i = 0; i < rows.length; i += 500) {
          await client.from(table).insert(rows.sublist(i, i + 500 > rows.length ? rows.length : i + 500));
        }
      }

      await put('sessions', sessions);
      await put('minute_samples', minutes);
      await put('test_results', taps);
      await put('medications', meds);
      await put('intakes', intakes);
      stdout.writeln('✓ $email (${profile['patient_code']}): ${sessions.length} sesiuni, ${minutes.length} minute, ${taps.length} teste');
    }

    // Medicul: rolul îl dă doar administratorul; apoi își leagă toți pacienții demo.
    final doctor = await enter(_doctor.email, _doctor.password, {'full_name': _doctor.name});
    if (doctor['role'] != 'doctor') {
      fail(
        'Contul ${_doctor.email} există, dar nu are încă rolul de medic. Rulează în Supabase › SQL Editor:\n'
        "  update public.profiles set role = 'doctor', patient_code = null where email = '${_doctor.email}';\n"
        'apoi pornește din nou scriptul.',
      );
    }
    await client.from('profiles').update({'full_name': _doctor.name, 'details': _doctor.details}).eq('id', doctor['id'] as String);
    for (final MapEntry(key: name, value: code) in codes.entries) {
      await client.rpc<dynamic>('link_patient', params: {'code': code});
      stdout.writeln('✓ ${_doctor.email} îl urmărește pe $name');
    }
    await client.auth.signOut();
    await db.close();
  }, timeout: const Timeout(Duration(minutes: 5)));
}
