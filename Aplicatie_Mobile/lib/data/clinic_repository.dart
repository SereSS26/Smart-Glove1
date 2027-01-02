import '../l10n/messages.dart';
import '../core/format.dart';
import '../core/tests.dart';
import '../services/history_stats.dart';
import '../services/voice/voice_analysis.dart';
import 'db/app_database.dart';
import 'db/models.dart';
import 'medication_repository.dart';
import 'medications.dart';
import 'motor_state.dart';
import 'safety_event.dart';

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

  /// „68 de ani · boala Parkinson”; vârsta 0 înseamnă necunoscută.
  String get details => [
    if (age > 0) tr('{0} ani', [age]),
    if (diagnosis.isNotEmpty) tr(diagnosis),
  ].join(' · ');

  /// „Ion Popescu, 68 de ani” sau doar numele, dacă vârsta nu e cunoscută.
  String get nameAndAge => age > 0 ? tr('{0}, {1} ani', [latin(name), age]) : name;
}

/// Rezultatul unui test, cu data lui.
typedef TestPoint = ({DateTime at, double value});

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
    this.safetyEvents = const [],
    this.simulated = false,
  });
  final ClinicPatient patient;

  /// Nu există date reale în interval: se arată cele din modul demonstrativ, marcate ca atare.
  final bool simulated;

  /// Eșantioanele intervalului (nu neapărat câte unul pe secundă la pacienții demo).
  final List<SampleRecord> samples;
  final List<SessionRecord> sessions;

  /// Atingeri pe secundă la testele de tapping, în ordine cronologică.
  final List<TestPoint> tapping;

  /// Scorurile 0–100 de la testele de spirală și voce, în ordine cronologică.
  final List<TestPoint> spirals;
  final List<TestPoint> voices;

  /// Stările ON / OFF / Mișcări involuntare raportate de pacient (cele mai noi primele).
  final List<MotorStateEntry> motorStates;

  /// Impacturile semnalate de mănușă, cele mai noi primele.
  final List<SafetyEvent> safetyEvents;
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

  /// Rezultatele testelor dintr-o sesiune de pe server (vezi [SessionRecord.remoteId]).
  Future<List<TestResultRecord>> sessionResults(String sessionId) async => const [];

  /// Medicul își poate adăuga pacienți după cod (doar cu serverul).
  bool get canLink => false;

  /// Adaugă pacientul cu [code] (ex. „K7P-3QX”); eroare cu mesaj în română dacă nu merge.
  Future<void> linkPatient(String code) => throw ClinicException(tr('Pacienții se adaugă doar cu serverul pornit.'));

  /// Notează în jurnalul de acces că s-a făcut un raport despre pacient.
  Future<void> logExport(String patientId) async {}
}

/// Eroare cu mesaj gata de afișat.
class ClinicException implements Exception {
  const ClinicException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// De ce merită un pacient atenție, de la cel mai important la cel mai puțin.
enum RiskFlag { impact, overThreshold, worsening, lowAdherence, silent }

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
    required this.risks,
  });
  final ClinicPatient patient;

  /// Media pe zi în ultimele 14 zile (null = fără date).
  final List<double?> daily;
  final double? mean7;
  final int? delta7;
  final int alertsToday;
  final int? adherence7;
  final DateTime? lastData;

  /// Fiecare motiv, cu explicația lui gata de afișat.
  final Map<RiskFlag, String> risks;

  Iterable<String> get reasons => risks.values;
  bool get needsAttention => risks.isNotEmpty;

  /// Pentru ordonare: întâi cei cu motivul cel mai important, apoi cei cu mai multe motive.
  int get priority => risks.isEmpty ? 1000 : risks.keys.map((r) => r.index).reduce((a, b) => a < b ? a : b) * 10 - risks.length;
}

/// De ce e un pacient „de urmărit”: impact, peste prag azi, tremor în creștere, aderență mică, fără date.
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
  // Testele cu telefonul (voce, spirală) nu au eșantioane, dar arată și ele că pacientul se măsoară.
  DateTime? last;
  for (final at in r.samples.map((s) => s.at).followedBy(r.sessions.map((s) => s.startedAt))) {
    if (last == null || at.isAfter(last)) last = at;
  }
  final silentDays = last == null ? 0 : daysBetween(last, today);
  final impact = r.safetyEvents.where((e) => !e.at.isBefore(weekAgo)).firstOrNull;
  return PatientSummary(
    patient: r.patient,
    daily: dailyMeans(r.samples, days: 14, now: now),
    mean7: stats.mean,
    delta7: stats.deltaPercent,
    alertsToday: alertsToday,
    adherence7: adh,
    lastData: last,
    risks: {
      if (impact != null) RiskFlag.impact: tr('impact {0}: {1}', [Fmt.dayAndTime(impact.at, now: now), impact.outcome.label]),
      if (alertsToday >= 2) RiskFlag.overThreshold: tr('peste prag de {0} ori azi', [alertsToday]),
      if ((stats.deltaPercent ?? 0) >= 10) RiskFlag.worsening: tr('tremor în creștere: +{0} % în 7 zile', [stats.deltaPercent]),
      if (adh != null && adh < 85) RiskFlag.lowAdherence: tr('aderență {0} %', [adh]),
      if (last == null)
        RiskFlag.silent: tr('fără date încă')
      else if (silentDays >= 3)
        RiskFlag.silent: tr('fără date de {0} zile', [silentDays]),
    },
  );
}

/// Pacientul modului demonstrativ: sesiunile, testele și medicamentele lui Ion Popescu, de pe acest telefon.
const localPatient = ClinicPatient(id: AppDatabase.localPatient, name: 'Ion Popescu', age: 68, diagnosis: 'boala Parkinson', local: true);

/// Cu mănușa și pe ecran se atinge altfel, deci cele două teste de tapping nu se amestecă: rămâne cel făcut ultima dată.
List<TestPoint> latestTapping({required List<TestPoint> glove, required List<TestPoint> screen}) =>
    glove.isEmpty || (screen.isNotEmpty && screen.last.at.isAfter(glove.last.at)) ? screen : glove;

/// Datele de pe acest telefon ale contului [patient], în forma pe care o vede și medicul.
/// Fără [simulated], întâi cele reale; dacă nu are, cele demonstrative.
Future<PatientRecord> localRecord(
  AppDatabase db, {
  ClinicPatient patient = localPatient,
  required DateTime from,
  required DateTime to,
  int threshold = 60,
  bool? simulated,
}) async {
  final id = patient.id;
  var demo = simulated ?? false;
  var samples = await db.samplesBetween(from, to, simulated: demo, userId: id);
  if (simulated == null && samples.isEmpty) {
    samples = await db.samplesBetween(from, to, simulated: true, userId: id);
    demo = samples.isNotEmpty;
  }
  Future<List<TestPoint>> points(TestKind test) async => [
    for (final r in (await db.resultsOf(test.id, simulated: demo, limit: 400, userId: id)).reversed)
      if (!r.startedAt.isBefore(from) && r.startedAt.isBefore(to) && (!test.isVoice || VoiceAnalysis.isComparable(r.metrics)))
        (at: r.startedAt, value: r.value),
  ];
  final repo = MedicationRepository(db.raw, userId: id);
  final sessions = (await db.sessions(
    simulated: demo,
    since: from,
    limit: 1000,
    userId: id,
  )).where((s) => s.startedAt.isBefore(to)).toList();
  return PatientRecord(
    patient: ClinicPatient(id: id, name: patient.name, age: patient.age, diagnosis: patient.diagnosis, threshold: threshold, local: true),
    // Doar teste făcute cu telefonul: date adevărate, chiar dacă mănușa nu e conectată.
    simulated: demo && (sessions.isEmpty || sessions.any((s) => s.simulated)),
    samples: samples,
    sessions: sessions,
    tapping: latestTapping(glove: await points(TestKind.tappingGlove), screen: await points(TestKind.tappingScreen)),
    spirals: await points(TestKind.spiral),
    voices: await points(TestKind.voice),
    motorStates: await db.motorStates(from: from, to: to, limit: 1000, userId: id),
    safetyEvents: await db.safetyEvents(simulated: demo, from: from, to: to, userId: id),
    meds: await repo.medications(),
    intakes: await repo.intakesBetween(from, to),
  );
}
