import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:supabase/supabase.dart';
import 'package:uuid/uuid.dart';

/// Verifică pe serverul real regulile de acces (RLS), cu conturile demo puse de `seed_supabase_test.dart`.
/// Nu schimbă nimic din date (încercările de scriere trebuie să fie refuzate). Se pornește manual:
///   flutter test tool/rls_check_test.dart --dart-define-from-file=config/supabase.json
const _url = String.fromEnvironment('SUPABASE_URL');
const _key = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');

void main() {
  test('regulile de acces pe server', () async {
    if (_url.isEmpty || _key.isEmpty) fail('Pornește cu --dart-define-from-file=config/supabase.json');
    final client = SupabaseClient(_url, _key, authOptions: const AuthClientOptions(authFlowType: AuthFlowType.implicit));
    void ok(String what) => stdout.writeln('✓ $what');

    // Fără cont: nimic.
    try {
      await client.from('sessions').select('id').limit(1);
      fail('Un vizitator fără cont a putut citi sesiunile.');
    } on PostgrestException {
      ok('fără cont nu se citește nimic');
    }

    // Medicul vede pacienții lui, nu poate scrie în datele lor.
    await client.auth.signInWithPassword(email: 'medic@manusa.ro', password: 'medic123');
    final patients = await client.from('profiles').select('id, full_name').eq('role', 'patient');
    expect(patients, hasLength(5));
    ok('medicul își vede cei ${patients.length} pacienți');
    final ion = patients.firstWhere((p) => p['full_name'] == 'Ion Popescu')['id'] as String;
    final maria = patients.firstWhere((p) => p['full_name'] == 'Maria Ionescu')['id'] as String;
    final before = await client.from('sessions').select('id').eq('user_id', maria);
    await client.from('sessions').delete().eq('user_id', maria);
    expect(await client.from('sessions').select('id').eq('user_id', maria), hasLength(before.length));
    ok('medicul nu poate șterge sesiunile pacientului (${before.length} rămân)');
    try {
      await client.from('profiles').update({'role': 'patient'}).eq('id', client.auth.currentUser!.id);
      fail('Rolul a putut fi schimbat din aplicație.');
    } on PostgrestException {
      ok('rolul nu se poate schimba din aplicație');
    }

    // Un pacient nu vede datele altui pacient și nu scrie în numele lui.
    await client.auth.signInWithPassword(email: 'maria.ionescu@demo.manusa.ro', password: 'demo12345');
    expect(await client.from('sessions').select('id').eq('user_id', ion), isEmpty);
    expect(await client.from('profiles').select('id').eq('role', 'patient'), hasLength(1));
    ok('pacientul nu vede datele altui pacient');
    try {
      await client.from('sessions').insert({
        'id': const Uuid().v4(),
        'user_id': ion,
        'started_at': DateTime.now().toUtc().toIso8601String(),
        'activity': 0,
      });
      fail('Un pacient a scris o sesiune în numele altuia.');
    } on PostgrestException {
      ok('pacientul nu poate scrie în numele altuia');
    }
    try {
      await client.rpc<dynamic>('link_patient', params: {'code': 'AAA-AAA'});
      fail('Un pacient a putut lega alt pacient.');
    } on PostgrestException catch (e) {
      expect(e.message, 'not_doctor');
      ok('doar medicul poate adăuga pacienți');
    }
    expect(await client.from('profiles').select('full_name').eq('role', 'doctor'), hasLength(1));
    ok('pacientul își vede medicul');
    await client.auth.signOut();
  }, timeout: const Timeout(Duration(minutes: 2)));
}
