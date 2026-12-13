import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/messages.dart';
import '../core/tests.dart';
import '../services/history_stats.dart';
import 'db/app_database.dart';
import 'db/models.dart';
import 'medication_repository.dart';
import 'medications.dart';
import 'motor_state.dart';

/// Un pacient al medicului.
class ClinicPatient {
  const ClinicPatient({
    required this.id,
    required this.name,
    required this.age,
    required this.diagnosis,
    this.threshold = 60,
    this.local = false,
  });
  final String id;
  final String name;
  final int age;
  final String diagnosis;
  final int threshold;

  /// Datele vin de pe acest telefon (Ion Popescu), nu din clinica demo.
  final bool local;

  String get initials => name.split(' ').where((w) => w.isNotEmpty).take(2).map((w) => w[0]).join().toUpperCase();

  /// „68 ani · boala Parkinson”; vârsta 0 înseamnă necunoscută.
  String get details => [
    if (age > 0) tr('{0} ani', [age]),
    if (diagnosis.isNotEmpty) diagnosis,
  ].join(' · ');

  /// „Ion Popescu, 68 ani” sau doar numele, dacă vârsta nu e cunoscută.
  String get nameAndAge => age > 0 ? tr('{0}, {1} ani', [name, age]) : name;
}

/// Tot ce are medicul despre un pacient într-un interval.
class PatientRecord {
  const PatientRecord({
    required this.patient,
    required this.samples,
    required this.sessions,
    required this.tapping,
    required this.meds,
    required this.intakes,
    this.spirals = const [],
    this.voices = const [],
    this.motorStates = const [],
  });
  final ClinicPatient patient;

  /// Eșantioanele intervalului (nu neapărat câte unul pe secundă la pacienții demo).
  final List<SampleRecord> samples;
  final List<SessionRecord> sessions;

  /// Atingeri pe secundă la testele de tapping, în ordine cronologică.
  final List<double> tapping;

  /// Scorurile 0–100 de la testele de spirală și voce AI, în ordine cronologică.
  final List<double> spirals;
  final List<double> voices;

  /// Stările ON / OFF / Mișcări involuntare raportate de pacient (cele mai noi primele).
  final List<MotorStateEntry> motorStates;
  final List<Medication> meds;
  final List<Intake> intakes;

  List<SampleRecord> between(DateTime from, DateTime to) => [
    for (final s in samples)
      if (!s.at.isBefore(from) && s.at.isBefore(to)) s,
  ];
}

/// Unde citește medicul: [DemoClinic] fără server, `SupabaseClinic` cu server.
abstract class ClinicRepository {
  Future<List<ClinicPatient>> patients();
  Future<PatientRecord> record(String patientId, {required DateTime from, required DateTime to});

  /// Datele necesare cardurilor listei. Serverul poate citi întregul grup în
  /// aceleași cereri, fără rezultatele detaliate ale testelor fiecărui pacient.
  Future<List<PatientSummary>> summaries({required DateTime now}) async {
    final from = DateTime(now.year, now.month, now.day - 20);
    final to = DateTime(now.year, now.month, now.day + 1);
    return Future.wait([
      for (final patient in await patients()) record(patient.id, from: from, to: to).then((record) => summarize(record, now: now)),
    ]);
  }

  /// Medicul își poate adăuga pacienți după cod (doar cu serverul).
  bool get canLink => false;

  /// Adaugă pacientul cu [code] (ex. „K7P-3QX”); eroare cu mesaj în română dacă nu merge.
  Future<void> linkPatient(String code) => throw ClinicException(tr('Pacienții se adaugă doar cu serverul pornit.'));
}

/// Eroare cu mesaj gata de afișat.
class ClinicException implements Exception {
  const ClinicException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Rezumatul de pe cardul pacientului: tendința pe 7 zile și de ce trebuie urmărit.
class PatientSummary {
  const PatientSummary({
    required this.patient,
    required this.daily,
    required this.mean7,
    required this.delta7,
    required this.alertsToday,
    required this.adherence7,
    required this.lastData,
    required this.reasons,
  });
  final ClinicPatient patient;

  /// Media pe zi în ultimele 14 zile (null = fără date).
  final List<double?> daily;
  final double? mean7;
  final int? delta7;
  final int alertsToday;
  final int? adherence7;
  final DateTime? lastData;
  final List<String> reasons;

  bool get needsAttention => reasons.isNotEmpty;
}

/// De ce e un pacient „de urmărit”: peste prag azi, tremor în creștere, aderență mică, fără date.
PatientSummary summarize(PatientRecord r, {required DateTime now}) {
  final today = DateTime(now.year, now.month, now.day);
  final weekAgo = DateTime(today.year, today.month, today.day - 6);
  final prevWeek = DateTime(weekAgo.year, weekAgo.month, weekAgo.day - 7);
  final tomorrow = DateTime(today.year, today.month, today.day + 1);
  final stats = rollingStats(
    days: 7,
    samples: r.between(weekAgo, tomorrow),
    previous: r.between(prevWeek, weekAgo),
    sessions: r.sessions,
    threshold: r.patient.threshold,
    now: now,
  );
  final todaySessions = r.sessions.where((s) => !s.startedAt.isBefore(today));
  final alertsToday = todaySessions.fold<int>(0, (a, s) => a + s.alertCount);
  final adh = adherence(meds: r.meds, intakes: r.intakes, from: weekAgo, to: now, now: now);
  DateTime? last;
  for (final s in r.samples) {
    if (last == null || s.at.isAfter(last)) last = s.at;
  }
  final silentDays = last == null
      ? 0
      : DateTime.utc(today.year, today.month, today.day).difference(DateTime.utc(last.year, last.month, last.day)).inDays;
  final reasons = <String>[
    if (alertsToday >= 2) tr('peste prag de {0} ori azi', [alertsToday]),
    if ((stats.deltaPercent ?? 0) >= 10) tr('tremor în creștere: +{0} % în 7 zile', [stats.deltaPercent]),
    if (adh != null && adh < 85) tr('aderență {0} %', [adh]),
    if (last == null)
      tr('fără date încă')
    else if (silentDays >= 3)
      tr('fără date de {0} zile', [silentDays]),
  ];
  return PatientSummary(
    patient: r.patient,
    daily: dailyMeans(r.samples, days: 14, now: now),
    mean7: stats.mean,
    delta7: stats.deltaPercent,
    alertsToday: alertsToday,
    adherence7: adh,
    lastData: last,
    reasons: reasons,
  );
}

/// Pacientul de pe acest telefon: sesiunile, testele și medicamentele lui Ion Popescu.
const localPatient = ClinicPatient(id: AppDatabase.localPatient, name: 'Ion Popescu', age: 68, diagnosis: 'boala Parkinson', local: true);

/// Citește datele lui Ion din baza locală: întâi cele reale; dacă nu are, pe cele demo (simulate).
Future<PatientRecord> localRecord(
  AppDatabase db, {
  required DateTime from,
  required DateTime to,
  int threshold = 60,
  SharedPreferences? prefs,
}) async {
  const ion = AppDatabase.localPatient;
  var samples = await db.samplesBetween(from, to, simulated: false, userId: ion);
  var simulated = false;
  if (samples.isEmpty) {
    samples = await db.samplesBetween(from, to, simulated: true, userId: ion);
    simulated = samples.isNotEmpty;
  }
  final sessions = (await db.sessions(simulated: simulated, since: from, userId: ion)).where((s) => s.startedAt.isBefore(to)).toList();
  final taps = (await db.resultsOf(
    TestKind.tappingGlove.id,
    simulated: simulated,
    limit: 30,
    userId: ion,
  )).reversed.map((r) => r.value).toList();
  final spirals = (await db.resultsOf(
    TestKind.spiral.id,
    simulated: simulated,
    limit: 30,
    userId: ion,
  )).reversed.map((r) => r.value).toList();
  final voices = (await db.resultsOf(
    TestKind.voice.id,
    simulated: simulated,
    limit: 30,
    userId: ion,
  )).reversed.map((r) => r.value).toList();
  final motorStates = prefs == null
      ? const <MotorStateEntry>[]
      : MotorStateStore(prefs, userId: ion).load().where((e) => !e.at.isBefore(from) && e.at.isBefore(to)).toList();
  final repo = MedicationRepository(db.raw, userId: ion);
  return PatientRecord(
    patient: ClinicPatient(
      id: localPatient.id,
      name: localPatient.name,
      age: localPatient.age,
      diagnosis: localPatient.diagnosis,
      threshold: threshold,
      local: true,
    ),
    samples: samples,
    sessions: sessions,
    tapping: taps,
    spirals: spirals,
    voices: voices,
    motorStates: motorStates,
    meds: await repo.medications(),
    intakes: await repo.intakesBetween(from, to),
  );
}
