// ignore_for_file: avoid_print

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:manusa_app/data/clinic_repository.dart';
import 'package:manusa_app/data/supabase_clinic.dart';
import 'package:supabase/supabase.dart' as sb;

/// Varianta generică a listei, care citește câte o fișă completă pentru fiecare.
class _RecordSummaries extends ClinicRepository {
  _RecordSummaries(this.source);
  final SupabaseClinic source;
  @override
  Future<List<ClinicPatient>> patients() => source.patients();
  @override
  Future<PatientRecord> record(String id, {required DateTime from, required DateTime to}) => source.record(id, from: from, to: to);
}

class _Server {
  _Server({int patientCount = 5}) {
    final today = DateTime(now.year, now.month, now.day);
    String time(DateTime at) => at.toUtc().toIso8601String();
    for (var p = 0; p < patientCount; p++) {
      final id = 'patient-$p';
      profiles.add({'id': id, 'full_name': 'Pacient $p', 'age': 60 + p, 'diagnosis': '', 'threshold': 60});
      if (p > 4) continue;
      for (final simulated in [false, true]) {
        final count = p == 3 && !simulated ? 1200 : ((p == 0 || p == 1 && simulated) ? 3 : 0);
        for (var i = 0; i < count; i++) {
          minutes.add({
            'user_id': id,
            'minute': time(today.subtract(Duration(minutes: i + 1))),
            'freq': 5,
            'rms': 3,
            'idx': simulated ? 85 : 30 + i % 30,
            'state': 0,
            'f1': 40,
            'f2': 50,
            'simulated': simulated,
          });
        }
        sessions.add({
          'id': '$id-$simulated',
          'user_id': id,
          'started_at': time(today.add(const Duration(hours: 8))),
          'ended_at': time(today.add(const Duration(hours: 8, minutes: 1))),
          'activity': 0,
          'kind': 'assessment',
          'note': '',
          'avg_freq': 5,
          'avg_index': 40,
          'max_index': 70,
          'alert_count': 2,
          'simulated': simulated,
        });
      }
      medications.add({
        'id': 'med-$id',
        'user_id': id,
        'name': 'Medicament de test',
        'strength': '',
        'form': 'tablet',
        'dose': 1,
        'times': ['08:00'],
        'stock': 10,
        'pack_size': 30,
        'warn_days': 5,
        'color': 1,
        'note': '',
        'active': true,
        'created_at': time(today.subtract(const Duration(days: 20))),
      });
      intakes.add({
        'user_id': id,
        'med_id': 'med-$id',
        'scheduled_at': time(today.add(const Duration(hours: 8))),
        'status': 'taken',
        'taken_at': time(today.add(const Duration(hours: 8))),
      });
    }
    client = sb.SupabaseClient('https://example.supabase.co', 'sb_publishable_test', httpClient: MockClient(_request));
    clinic = SupabaseClinic(client);
  }
  final now = DateTime(2026, 12, 5, 12);
  final profiles = <Map<String, dynamic>>[];
  final minutes = <Map<String, dynamic>>[];
  final sessions = <Map<String, dynamic>>[];
  final medications = <Map<String, dynamic>>[];
  final intakes = <Map<String, dynamic>>[];
  final requests = <Uri>[];
  late final sb.SupabaseClient client;
  late final SupabaseClinic clinic;

  Future<http.Response> _request(http.Request req) async {
    requests.add(req.url);
    final q = req.url.queryParameters;
    final table = req.url.pathSegments.last;
    var rows = switch (table) {
      'linked_patients' => profiles,
      'minute_samples' => minutes,
      'sessions' => sessions,
      'medications' => medications,
      'intakes' => intakes,
      _ => <Map<String, dynamic>>[],
    };
    final key = table == 'linked_patients' ? 'id' : 'user_id';
    if (q[key] case final filter?) {
      final ids = filter.startsWith('eq.')
          ? {filter.substring(3)}
          : filter.substring(4, filter.length - 1).replaceAll('"', '').split(',').toSet();
      rows = rows.where((row) => ids.contains(row[key])).toList();
    }
    if (q['simulated'] case final String simulated) {
      rows = rows.where((row) => simulated.contains('${row['simulated']}')).toList();
    }
    final offset = int.parse(q['offset'] ?? '0');
    final limit = int.parse(q['limit'] ?? '1000');
    final body = rows.skip(offset).take(limit).toList();
    return http.Response.bytes(
      utf8.encode(jsonEncode(body)),
      200,
      request: req,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
  }
}

Map<String, Object?> _values(PatientSummary summary) => {
  'mean': summary.mean7,
  'delta': summary.delta7,
  'daily': summary.daily,
  'alerts': summary.alertsToday,
  'adherence': summary.adherence7,
  'last': summary.lastData,
  'reasons': summary.reasons,
};

void main() {
  test('lista grupată produce aceleași rezumate, cu date reale/demo și paginare, în mai puține cereri', () async {
    final server = _Server();
    addTearDown(server.client.dispose);
    final baseline = await _RecordSummaries(server.clinic).summaries(now: server.now);
    final oldRequests = server.requests.length;
    server.requests.clear();
    final batched = await server.clinic.summaries(now: server.now);
    expect(batched, hasLength(5));
    for (var i = 0; i < baseline.length; i++) {
      expect(_values(batched[i]), _values(baseline[i]), reason: 'Pacient $i');
    }
    expect(batched[0].mean7, 31); // valorile demo 85 nu înlocuiesc valorile reale
    expect(batched[1].mean7, 85); // fallback demo, dacă nu există date reale
    expect(batched[2].mean7, isNull);
    expect(server.requests.where((uri) => uri.path.endsWith('test_results')), isEmpty);
    expect(server.requests.where((uri) => uri.path.endsWith('linked_patients')), hasLength(1));
    expect(server.requests.where((uri) => uri.path.endsWith('minute_samples')), hasLength(2));
    expect(server.requests.length, 7);
    expect(server.requests.length, lessThan(oldRequests ~/ 3));
    print('PROFILE doctor_5_patients old_requests=$oldRequests grouped_requests=${server.requests.length}');
  });

  test('lista pacienților nu se oprește la limita primei pagini', () async {
    final server = _Server(patientCount: 1500);
    addTearDown(server.client.dispose);
    expect(await server.clinic.patients(), hasLength(1500));
    expect(server.requests.map((uri) => uri.queryParameters['offset']), ['0', '1000']);
  });

  test('grupurile sunt limitate la 50 de pacienți și nu interoghează alte conturi', () async {
    final server = _Server(patientCount: 51);
    addTearDown(server.client.dispose);
    final summaries = await server.clinic.summaries(now: server.now);
    expect(summaries, hasLength(51));
    final meds = server.requests.where((uri) => uri.path.endsWith('medications')).toList();
    expect(meds, hasLength(2));
    expect(meds[0].queryParameters['user_id']!.substring(4).split(','), hasLength(50));
    expect(meds[1].queryParameters['user_id']!.replaceAll('"', ''), 'in.(patient-50)');
  });
}
