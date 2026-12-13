import 'package:supabase_flutter/supabase_flutter.dart' as sb;

import '../l10n/messages.dart';
import '../auth/supabase_auth.dart' show authMessage;
import '../core/contract.dart';
import '../core/tests.dart';
import 'clinic_repository.dart';
import 'db/models.dart';
import 'medications.dart';
import 'motor_state.dart';

/// Ce vede medicul, citit de pe server. Regulile din bază (RLS) îi arată doar pacienții legați de el.
class SupabaseClinic extends ClinicRepository {
  SupabaseClinic(this._client);

  final sb.SupabaseClient _client;

  /// Serverul dă cel mult 1.000 de rânduri pe cerere; listele lungi se citesc pe pagini.
  static const _page = 1000;

  @override
  bool get canLink => true;

  @override
  Future<List<ClinicPatient>> patients() async {
    final rows = await _all(
      () =>
          _client.from('profiles').select('id, full_name, age, diagnosis, threshold').eq('role', 'patient').order('full_name').order('id'),
    );
    return rows.map(patientFromProfile).toList();
  }

  @override
  Future<List<PatientSummary>> summaries({required DateTime now}) async {
    final linked = await patients();
    if (linked.isEmpty) return [];
    final from = DateTime(now.year, now.month, now.day - 20).toUtc().toIso8601String();
    final to = DateTime(now.year, now.month, now.day + 1).toUtc().toIso8601String();
    final out = <PatientSummary>[];
    // Grupuri limitate păstrează URL-urile scurte și nu pornesc zeci de cereri
    // simultane. RLS se aplică în continuare fiecărui rând returnat.
    for (var start = 0; start < linked.length; start += 50) {
      final group = linked.skip(start).take(50).toList();
      final ids = group.map((patient) => patient.id).toList();
      final (minutes, sessions, meds, intakes) = await (
        _all(
          () => _client
              .from('minute_samples')
              .select('user_id, minute, freq, rms, idx, state, f1, f2, f3, f4, f5, simulated')
              .inFilter('user_id', ids)
              .gte('minute', from)
              .lt('minute', to)
              .order('user_id')
              .order('minute')
              .order('session_id'),
        ),
        _all(
          () => _client
              .from('sessions')
              .select()
              .inFilter('user_id', ids)
              .not('ended_at', 'is', null)
              .gte('started_at', from)
              .lt('started_at', to)
              .order('user_id')
              .order('started_at')
              .order('id'),
        ),
        _all(() => _client.from('medications').select().inFilter('user_id', ids).eq('active', true).order('user_id').order('id')),
        _all(
          () => _client
              .from('intakes')
              .select()
              .inFilter('user_id', ids)
              .gte('scheduled_at', from)
              .lt('scheduled_at', to)
              .order('user_id')
              .order('scheduled_at')
              .order('med_id'),
        ),
      ).wait;
      final minuteGroups = _byUser(minutes);
      final sessionGroups = _byUser(sessions);
      final medicationGroups = _byUser(meds);
      final intakeGroups = _byUser(intakes);
      for (final patient in group) {
        final allSamples = minuteGroups[patient.id] ?? const [];
        final real = allSamples.where((row) => row['simulated'] != true).toList();
        final simulated = real.isEmpty && allSamples.any((row) => row['simulated'] == true);
        final selected = simulated ? allSamples : real;
        final medIds = <String, int>{};
        final medications = <Medication>[];
        for (final row in medicationGroups[patient.id] ?? const []) {
          final id = medIds.length + 1;
          medIds[row['id'] as String] = id;
          medications.add(medicationFromServer(row, id));
        }
        final selectedSessions = (sessionGroups[patient.id] ?? const []).where((row) => row['simulated'] == simulated);
        out.add(
          summarize(
            PatientRecord(
              patient: patient,
              samples: selected.map(sampleFromServer).toList(),
              sessions: [for (final (i, row) in selectedSessions.indexed) sessionFromServer(row, i + 1)],
              tapping: const [],
              meds: medications,
              intakes: [
                for (final row in intakeGroups[patient.id] ?? const [])
                  if (medIds[row['med_id']] case final id?) intakeFromServer(row, id),
              ],
            ),
            now: now,
          ),
        );
      }
    }
    return out;
  }

  @override
  Future<void> linkPatient(String code) async {
    if (code.replaceAll(RegExp('[^A-Za-z0-9]'), '').length != 6) {
      throw ClinicException(tr('Codul are 6 caractere, ca „K7P-3QX”.'));
    }
    try {
      await _client.rpc<dynamic>('link_patient', params: {'code': code});
    } on sb.PostgrestException catch (e) {
      throw ClinicException(switch (e.message) {
        'code_not_found' => tr('Nu există niciun pacient cu acest cod. Verifică-l în Setările pacientului.'),
        'not_doctor' => tr('Doar conturile de medic pot adăuga pacienți.'),
        'rate_limited' => tr('Prea multe încercări. Mai încearcă peste câteva minute.'),
        _ => tr('Nu a mers: {0}', [e.message]),
      });
    } on ClinicException {
      rethrow;
    } catch (e) {
      throw ClinicException(authMessage(e));
    }
  }

  @override
  Future<PatientRecord> record(String patientId, {required DateTime from, required DateTime to}) async {
    final f = from.toUtc().toIso8601String();
    final t = to.toUtc().toIso8601String();

    Future<List<Map<String, dynamic>>> minutes(bool simulated) => _all(
      () => _client
          .from('minute_samples')
          .select('minute, freq, rms, idx, state, f1, f2, f3, f4, f5')
          .eq('user_id', patientId)
          .eq('simulated', simulated)
          .gte('minute', f)
          .lt('minute', t)
          .order('minute')
          .order('session_id'),
    );

    final (profile, real, meds, intakes) = await (
      _client.from('profiles').select('id, full_name, age, diagnosis, threshold').eq('id', patientId).single(),
      minutes(false),
      _client.from('medications').select().eq('user_id', patientId).eq('active', true).order('name'),
      _all(
        () => _client
            .from('intakes')
            .select()
            .eq('user_id', patientId)
            .gte('scheduled_at', f)
            .lt('scheduled_at', t)
            .order('scheduled_at')
            .order('med_id'),
      ),
    ).wait;

    // Ca pe telefon: întâi datele reale; dacă nu sunt, cele simulate (modul Demo).
    var samples = real;
    var simulated = false;
    if (samples.isEmpty) {
      samples = await minutes(true);
      simulated = samples.isNotEmpty;
    }
    final (sessions, tests, motorStates) = await (
      _all(
        () => _client
            .from('sessions')
            .select()
            .eq('user_id', patientId)
            .eq('simulated', simulated)
            .not('ended_at', 'is', null)
            .gte('started_at', f)
            .lt('started_at', t)
            .order('started_at', ascending: false)
            .order('id'),
      ),
      _client
          .from('test_results')
          .select('test, value')
          .eq('user_id', patientId)
          .inFilter('test', [TestKind.tappingGlove.id, TestKind.spiral.id, TestKind.voice.id])
          .eq('simulated', simulated)
          .gte('started_at', f)
          .lt('started_at', t)
          .order('started_at', ascending: false)
          .limit(90),
      _fetchMotorStates(patientId, f, t),
    ).wait;

    final tapping = <double>[];
    final spirals = <double>[];
    final voices = <double>[];
    for (final row in tests.reversed) {
      final val = (row['value'] as num?)?.toDouble();
      if (val == null) continue;
      final testId = row['test'] as String?;
      if (testId == null || testId == TestKind.tappingGlove.id) {
        tapping.add(val);
      } else if (testId == TestKind.spiral.id) {
        spirals.add(val);
      } else if (testId == TestKind.voice.id) {
        voices.add(val);
      }
    }

    // Pe telefon, dozele se leagă de medicamente prin id-uri întregi; păstrăm aceeași formă.
    final medIds = <String, int>{};
    final medList = <Medication>[];
    for (final m in meds) {
      final id = medIds.length + 1;
      medIds[m['id'] as String] = id;
      medList.add(medicationFromServer(m, id));
    }
    return PatientRecord(
      patient: patientFromProfile(profile),
      samples: samples.map(sampleFromServer).toList(),
      sessions: [for (final (i, s) in sessions.indexed) sessionFromServer(s, i + 1)],
      tapping: tapping.length > 30 ? tapping.sublist(tapping.length - 30) : tapping,
      spirals: spirals.length > 30 ? spirals.sublist(spirals.length - 30) : spirals,
      voices: voices.length > 30 ? voices.sublist(voices.length - 30) : voices,
      motorStates: motorStates,
      meds: medList,
      intakes: [
        for (final i in intakes)
          if (medIds[i['med_id']] case final id?) intakeFromServer(i, id),
      ],
    );
  }

  Future<List<MotorStateEntry>> _fetchMotorStates(String patientId, String fromIso, String toIso) async {
    try {
      final rows = await _client
          .from('motor_states')
          .select('recorded_at, kind')
          .eq('user_id', patientId)
          .gte('recorded_at', fromIso)
          .lt('recorded_at', toIso)
          .order('recorded_at', ascending: false)
          .limit(200);
      final out = <MotorStateEntry>[];
      for (final row in rows) {
        final kind = MotorStateKind.byId(row['kind'] as String? ?? '');
        final rawAt = row['recorded_at'] as String?;
        if (kind == null || rawAt == null) continue;
        final at = DateTime.tryParse(rawAt)?.toLocal();
        if (at != null) out.add(MotorStateEntry(at: at, kind: kind));
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  Future<List<Map<String, dynamic>>> _all(sb.PostgrestTransformBuilder<sb.PostgrestList> Function() query) async {
    final out = <Map<String, dynamic>>[];
    for (var start = 0; ; start += _page) {
      final rows = await query().range(start, start + _page - 1);
      out.addAll(rows);
      if (rows.length < _page) return out;
    }
  }
}

Map<String, List<Map<String, dynamic>>> _byUser(List<Map<String, dynamic>> rows) {
  final groups = <String, List<Map<String, dynamic>>>{};
  for (final row in rows) {
    groups.putIfAbsent(row['user_id'] as String, () => []).add(row);
  }
  return groups;
}

DateTime _local(Object? iso) => DateTime.parse(iso! as String).toLocal();

ClinicPatient patientFromProfile(Map<String, dynamic> r) => ClinicPatient(
  id: r['id'] as String,
  name: (r['full_name'] as String? ?? '').trim().isEmpty ? tr('Pacient fără nume') : (r['full_name'] as String).trim(),
  age: r['age'] as int? ?? 0,
  diagnosis: (r['diagnosis'] as String? ?? '').trim(),
  threshold: r['threshold'] as int? ?? 60,
);

SampleRecord sampleFromServer(Map<String, dynamic> r) => SampleRecord(
  at: _local(r['minute']),
  frequency: (r['freq'] as num).toDouble(),
  rms: (r['rms'] as num).toDouble(),
  index: r['idx'] as int,
  state: HandState.fromCode(r['state'] as int),
  fingers: [for (var i = 1; i <= GloveContract.fingerCount; i++) r['f$i'] as int?],
);

SessionRecord sessionFromServer(Map<String, dynamic> r, int id) => SessionRecord(
  id: id,
  startedAt: _local(r['started_at']),
  endedAt: r['ended_at'] == null ? null : _local(r['ended_at']),
  activity: HandState.fromCode(r['activity'] as int),
  note: r['note'] as String? ?? '',
  avgFrequency: (r['avg_freq'] as num?)?.toDouble(),
  avgIndex: r['avg_index'] as int,
  maxIndex: r['max_index'] as int,
  alertCount: r['alert_count'] as int,
  simulated: r['simulated'] as bool,
  kind: SessionKind.values.asNameMap()[r['kind']] ?? SessionKind.free,
);

Medication medicationFromServer(Map<String, dynamic> r, int id) => Medication(
  id: id,
  userId: r['user_id'] as String,
  name: r['name'] as String,
  strength: r['strength'] as String? ?? '',
  form: MedForm.byName(r['form'] as String?),
  dose: (r['dose'] as num).toDouble(),
  times: sortTimes((r['times'] as List).cast<String>()),
  stock: (r['stock'] as num).toDouble(),
  packSize: r['pack_size'] as int,
  warnDays: r['warn_days'] as int,
  color: r['color'] as int,
  note: r['note'] as String? ?? '',
  active: r['active'] as bool,
  createdAt: _local(r['created_at']),
);

Intake intakeFromServer(Map<String, dynamic> r, int medId) => Intake(
  medId: medId,
  scheduledAt: _local(r['scheduled_at']),
  status: IntakeStatus.values.asNameMap()[r['status']] ?? IntakeStatus.skipped,
  at: r['taken_at'] == null ? null : _local(r['taken_at']),
);
