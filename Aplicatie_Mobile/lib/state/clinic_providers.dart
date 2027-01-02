import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;

import '../core/backend.dart';
import '../core/format.dart';
import '../data/care_team.dart';
import '../data/clinic_repository.dart';
import '../data/db/models.dart';
import '../data/demo_clinic.dart';
import '../data/medications.dart';
import '../data/supabase_clinic.dart';
import '../services/history_stats.dart';
import '../services/insight.dart';
import 'providers.dart';
import 'reminder_providers.dart';

/// Medicul vede pacienții legați de el, citiți de pe server; modul demonstrativ are clinica lui inventată.
final clinicProvider = Provider<ClinicRepository>((ref) {
  final online = Backend.enabled && ref.watch(authProvider.select((user) => user != null && !user.isDemo));
  return online
      ? SupabaseClinic(Supabase.instance.client)
      : DemoClinic(ref.watch(databaseProvider), threshold: ref.watch(settingsProvider.select((s) => s.alertThreshold)));
});

/// Medicii pacientului (doar pentru conturile de pe server).
final careTeamProvider = Provider<CareTeam?>(
  (ref) => Backend.enabled && ref.watch(authProvider.select((user) => user != null && user.isPatient && !user.isDemo))
      ? CareTeam(Supabase.instance.client)
      : null,
);

final myDoctorsProvider = FutureProvider.autoDispose<List<CareDoctor>>((ref) async {
  ref.watch(authProvider);
  final team = ref.watch(careTeamProvider);
  return team == null ? const <CareDoctor>[] : team.doctors();
});

/// Lista pacienților medicului (partajată între Pacienți și Rapoarte).
final clinicPatientsProvider = FutureProvider.autoDispose<List<ClinicPatient>>((ref) {
  ref.watch(authProvider);
  return ref.watch(clinicProvider).patients();
});

/// Cardurile din lista medicului, cei de urmărit primii.
final patientSummariesProvider = FutureProvider.autoDispose<List<PatientSummary>>((ref) async {
  // O sesiune nouă sau o doză bifată pe telefon apare imediat la Ion Popescu.
  ref.watch(authProvider);
  ref.watch(historyProvider);
  ref.watch(medsVersionProvider);
  final clinic = ref.watch(clinicProvider);
  final now = DateTime.now();
  final out = await clinic.summaries(now: now);
  return out..sort(
    (a, b) => a.priority != b.priority ? a.priority.compareTo(b.priority) : Fmt.plain(a.patient.name).compareTo(Fmt.plain(b.patient.name)),
  );
});

/// Ce vede medicul la un pacient pe ultimele [days] zile.
class PatientDetail {
  const PatientDetail({required this.record, required this.stats, required this.adherence, required this.insights, required this.days});
  final PatientRecord record;
  final PeriodStats stats;
  final int? adherence;
  final List<Insight> insights;
  final int days;
}

Future<PatientDetail> loadPatientDetail(ClinicRepository clinic, String id, int days, {DateTime? now}) async {
  final t = now ?? DateTime.now();
  final today = DateTime(t.year, t.month, t.day);
  final start = DateTime(today.year, today.month, today.day - days + 1);
  final prevStart = DateTime(start.year, start.month, start.day - days);
  final end = DateTime(today.year, today.month, today.day + 1);
  final r = await clinic.record(id, from: prevStart, to: end);
  final current = r.between(start, end);
  final stats = rollingStats(
    days: days,
    samples: current,
    previous: r.between(prevStart, start),
    sessions: r.sessions,
    threshold: r.patient.threshold,
    now: t,
  );
  return PatientDetail(
    record: r,
    stats: stats,
    adherence: adherence(meds: r.meds, intakes: r.intakes, from: start, to: end, now: t),
    insights: [?morningEveningInsight(current), ?afterDoseInsight(current, r.intakes)],
    days: days,
  );
}

/// Rezultatele testelor dintr-o sesiune citită de pe server.
final sessionResultsProvider = FutureProvider.autoDispose.family<List<TestResultRecord>, String>(
  (ref, sessionId) => ref.watch(clinicProvider).sessionResults(sessionId),
);

final patientDetailProvider = FutureProvider.autoDispose.family<PatientDetail, (String, int)>((ref, key) async {
  ref.watch(historyProvider);
  ref.watch(medsVersionProvider);
  return loadPatientDetail(ref.watch(clinicProvider), key.$1, key.$2);
});
