import '../core/format.dart';
import '../data/clinic_repository.dart';
import '../data/db/models.dart';
import '../data/medications.dart';
import '../data/motor_state.dart';
import '../l10n/messages.dart';

/// O zi din evoluția pacientului: ce se vede pe grafice, în PDF și în CSV. null = nemăsurat.
class DaySummary {
  DaySummary(this.day);

  final DateTime day;
  double? tremor;
  int? peak;
  double? overThreshold;

  /// Cât au stat îndoite degetul mare și arătătorul, în medie, în %.
  double? thumb;
  double? indexFinger;
  int sessions = 0;
  int alerts = 0;
  int impacts = 0;
  int dosesDue = 0;
  int dosesTaken = 0;
  double? tapping;
  double? spiral;
  double? voice;
  int on = 0;
  int off = 0;
  int dyskinesia = 0;

  double? get adherence => dosesDue == 0 ? null : 100 * dosesTaken / dosesDue;
}

/// Zilele din [from, to), una câte una, din tot ce se știe despre pacient.
List<DaySummary> summarizeDays(PatientRecord r, {required DateTime from, required DateTime to, required DateTime now}) {
  final days = <int, DaySummary>{};
  for (var d = dayOf(from); d.isBefore(to); d = DateTime(d.year, d.month, d.day + 1)) {
    days[_key(d)] = DaySummary(d);
  }

  final sums = <int, List<num>>{}; // indice, peste prag, mare, câte, arătător, câte, total
  for (final s in r.samples) {
    final day = days[_key(s.at)];
    if (day == null) continue;
    final sum = sums.putIfAbsent(_key(s.at), () => [0, 0, 0, 0, 0, 0, 0]);
    sum[0] += s.index;
    if (s.index > r.patient.threshold) sum[1]++;
    if (s.fingers.elementAtOrNull(0) case final bend?) {
      sum[2] += bend;
      sum[3]++;
    }
    if (s.fingers.elementAtOrNull(1) case final bend?) {
      sum[4] += bend;
      sum[5]++;
    }
    sum[6]++;
    if (s.index > (day.peak ?? -1)) day.peak = s.index;
  }
  for (final MapEntry(:key, value: sum) in sums.entries) {
    final day = days[key]!;
    day.tremor = sum[0] / sum[6];
    day.overThreshold = 100 * sum[1] / sum[6];
    if (sum[3] > 0) day.thumb = sum[2] / sum[3];
    if (sum[5] > 0) day.indexFinger = sum[4] / sum[5];
  }

  for (final s in r.sessions) {
    final day = days[_key(s.startedAt)];
    if (day == null) continue;
    day.sessions++;
    day.alerts += s.alertCount;
  }
  for (final e in r.safetyEvents) {
    days[_key(e.at)]?.impacts++;
  }
  for (final e in r.motorStates) {
    final day = days[_key(e.at)];
    if (day == null) continue;
    switch (e.kind) {
      case MotorStateKind.on:
        day.on++;
      case MotorStateKind.off:
        day.off++;
      case MotorStateKind.dyskinesia:
        day.dyskinesia++;
    }
  }

  final taken = {
    for (final i in r.intakes)
      if (i.status == IntakeStatus.taken) (i.medId, i.scheduledAt.millisecondsSinceEpoch),
  };
  for (final day in days.values) {
    for (final m in r.meds.where((m) => m.active)) {
      for (final t in m.times) {
        final at = atTime(day.day, t);
        if (at.isBefore(m.createdAt) || at.isAfter(now)) continue;
        day.dosesDue++;
        if (taken.contains((m.id, at.millisecondsSinceEpoch))) day.dosesTaken++;
      }
    }
  }

  void average(List<TestPoint> points, void Function(DaySummary day, double value) set) {
    final byDay = <int, List<double>>{};
    for (final p in points) {
      byDay.putIfAbsent(_key(p.at), () => []).add(p.value);
    }
    for (final MapEntry(:key, :value) in byDay.entries) {
      if (days[key] case final day?) set(day, value.reduce((a, b) => a + b) / value.length);
    }
  }

  average(r.tapping, (day, v) => day.tapping = v);
  average(r.spirals, (day, v) => day.spiral = v);
  average(r.voices, (day, v) => day.voice = v);
  return days.values.toList();
}

int _key(DateTime t) => t.year * 10000 + t.month * 100 + t.day;

/// Sesiunile cu alerte, cele mai noi primele: episoadele care merită discutate la consultație.
List<SessionRecord> alertEpisodes(List<SessionRecord> sessions) =>
    sessions.where((s) => s.alertCount > 0).toList()..sort((a, b) => b.startedAt.compareTo(a.startedAt));

/// „Azi, 20:35: tremor peste prag de 2 ori, vârf 68”, la fel pe ecran și pe hârtie.
String alertText(SessionRecord s, {required DateTime now}) {
  final at = Fmt.dayAndTime(s.startedAt, now: now);
  return s.alertCount == 1
      ? tr('{0}: tremor peste prag o dată, vârf {1}', [at, s.maxIndex])
      : tr('{0}: tremor peste prag de {1} ori, vârf {2}', [at, s.alertCount, s.maxIndex]);
}
