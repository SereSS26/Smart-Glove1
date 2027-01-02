import 'package:supabase_flutter/supabase_flutter.dart' as sb;

import '../l10n/messages.dart';
import '../auth/supabase_auth.dart' show authMessage;
import '../core/contract.dart';
import '../core/tests.dart';
import '../services/voice/voice_measures.dart' show voiceIndexVersion;
import 'clinic_repository.dart';
import 'db/models.dart';
import 'medications.dart';
import 'motor_state.dart';
import 'safety_event.dart';

/// Ce vede medicul, citit de pe server. Regulile din bază (RLS) îi arată doar pacienții legați de el.
class SupabaseClinic extends ClinicRepository {
  SupabaseClinic(this._client);

  final sb.SupabaseClient _client;

  /// Serverul dă cel mult 1.000 de rânduri pe cerere; listele lungi se citesc pe pagini.
  static const _page = 1000;

  @override
  bool get canLink => true;

  sb.PostgrestFilterBuilder<sb.PostgrestList> _linked() => _client.rpc<sb.PostgrestList>('linked_patients');

  @override
  Future<List<ClinicPatient>> patients() async => (await _all(() => _linked().order('id'))).map(patientFromServer).toList();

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
      final (minutes, sessions, meds, intakes, impacts) = await (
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
        _all(
          () => _client
              .from('safety_events')
              .select('user_id, recorded_at, outcome')
              .inFilter('user_id', ids)
              .eq('simulated', false)
              .gte('recorded_at', from)
              .lt('recorded_at', to)
              .order('recorded_at', ascending: false),
        ),
      ).wait;
      final impactGroups = _byUser(impacts);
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
        final selectedSessions = (sessionGroups[patient.id] ?? const []).where((row) => simulated || row['simulated'] != true);
        out.add(
          summarize(
            PatientRecord(
              patient: patient,
              samples: selected.map(sampleFromServer).toList(),
              sessions: [for (final (i, row) in selectedSessions.indexed) sessionFromServer(row, i + 1)],
              tapping: const [],
              simulated: simulated,
              safetyEvents: [
                for (final row in impactGroups[patient.id] ?? const [])
                  SafetyEvent(at: _local(row['recorded_at']), outcome: SafetyOutcome.byId(row['outcome'])),
              ],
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
    final Map<String, dynamic> reply;
    try {
      reply = await _client.rpc<Map<String, dynamic>>('link_patient', params: {'patient_code': code});
    } catch (e) {
      throw ClinicException(authMessage(e));
    }
    switch (reply['status']) {
      case 'linked':
        return;
      case 'already_linked':
        throw ClinicException(tr('Pacientul e deja în lista ta.'));
      case 'code_not_found':
        throw ClinicException(tr('Nu există niciun pacient cu acest cod. Verifică-l în Setările pacientului.'));
      case 'rate_limited':
        throw ClinicException(tr('Prea multe încercări. Mai încearcă peste câteva minute.'));
      default:
        throw ClinicException(tr('Doar conturile de medic verificate pot adăuga pacienți.'));
    }
  }

  @override
  Future<void> logExport(String patientId) async {
    try {
      await _client.rpc<void>('log_report_export', params: {'patient': patientId});
    } catch (_) {
      // Fără internet, raportul se poate face oricum din datele deja citite.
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

    final (linked, real, meds, intakes) = await (
      _linked().eq('id', patientId),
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

    if (linked.isEmpty) throw ClinicException(tr('Pacientul ți-a oprit accesul la date.'));
    final patient = patientFromServer(linked.first);

    // Ca pe telefon: întâi datele reale; dacă nu sunt, cele simulate (modul Demo), lângă testele făcute cu telefonul.
    var samples = real;
    var simulated = false;
    if (samples.isEmpty) {
      samples = await minutes(true);
      simulated = samples.isNotEmpty;
    }
    final shown = [false, if (simulated) true];
    final (sessions, tests, motorStates, safetyEvents) = await (
      _all(
        () => _client
            .from('sessions')
            .select('*, test_results(test)')
            .eq('user_id', patientId)
            .inFilter('simulated', shown)
            .not('ended_at', 'is', null)
            .gte('started_at', f)
            .lt('started_at', t)
            .order('started_at', ascending: false)
            .order('id'),
      ),
      _client
          .from('test_results')
          .select('test, value, started_at, metrics')
          .eq('user_id', patientId)
          .inFilter('test', [TestKind.tappingGlove.id, TestKind.tappingScreen.id, TestKind.spiral.id, TestKind.voice.id])
          .inFilter('simulated', shown)
          .gte('started_at', f)
          .lt('started_at', t)
          .order('started_at', ascending: false)
          .limit(400),
      _motorStates(patientId, f, t),
      _safetyEvents(patientId, f, t),
    ).wait;

    List<TestPoint> points(TestKind test) => [
      for (final row in tests.reversed)
        if (row['test'] == test.id && (!test.isVoice || (row['metrics'] as Map?)?['index_version'] == voiceIndexVersion))
          (at: _local(row['started_at']), value: (row['value'] as num).toDouble()),
    ];

    // Pe telefon, dozele se leagă de medicamente prin id-uri întregi; păstrăm aceeași formă.
    final medIds = <String, int>{};
    final medList = <Medication>[];
    for (final m in meds) {
      final id = medIds.length + 1;
      medIds[m['id'] as String] = id;
      medList.add(medicationFromServer(m, id));
    }
    return PatientRecord(
      patient: patient,
      simulated: simulated,
      samples: samples.map(sampleFromServer).toList(),
      sessions: [for (final (i, s) in sessions.indexed) sessionFromServer(s, i + 1)],
      tapping: latestTapping(glove: points(TestKind.tappingGlove), screen: points(TestKind.tappingScreen)),
      spirals: points(TestKind.spiral),
      voices: points(TestKind.voice),
      motorStates: motorStates,
      safetyEvents: safetyEvents,
      meds: medList,
      intakes: [
        for (final i in intakes)
          if (medIds[i['med_id']] case final id?) intakeFromServer(i, id),
      ],
    );
  }

  @override
  Future<List<TestResultRecord>> sessionResults(String sessionId) async =>
      (await _client
              .from('test_results')
              .select('test, started_at, ended_at, value, metrics, trace')
              .eq('session_id', sessionId)
              .order('started_at'))
          .map(TestResultRecord.fromServer)
          .toList();

  Future<List<MotorStateEntry>> _motorStates(String patientId, String from, String to) async {
    final rows = await _all(
      () => _client
          .from('motor_states')
          .select('recorded_at, kind')
          .eq('user_id', patientId)
          .gte('recorded_at', from)
          .lt('recorded_at', to)
          .order('recorded_at', ascending: false),
    );
    return [
      for (final row in rows)
        if (MotorStateKind.byId(row['kind'] as String) case final kind?) MotorStateEntry(at: _local(row['recorded_at']), kind: kind),
    ];
  }

  Future<List<SafetyEvent>> _safetyEvents(String patientId, String from, String to) async {
    final rows = await _all(
      () => _client
          .from('safety_events')
          .select('recorded_at, outcome')
          .eq('user_id', patientId)
          .eq('simulated', false)
          .gte('recorded_at', from)
          .lt('recorded_at', to)
          .order('recorded_at', ascending: false),
    );
    return [for (final row in rows) SafetyEvent(at: _local(row['recorded_at']), outcome: SafetyOutcome.byId(row['outcome']))];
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

ClinicPatient patientFromServer(Map<String, dynamic> r) => ClinicPatient(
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
  remoteId: r['id'] as String,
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
  test: r['kind'] == SessionKind.test.name
      ? TestKind.byId(((r['test_results'] as List?)?.firstOrNull as Map?)?['test'] as String? ?? '')
      : null,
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
