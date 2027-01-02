import '../data/clinic_repository.dart';
import '../data/db/models.dart';
import '../data/medications.dart';
import '../data/motor_state.dart';
import '../data/safety_event.dart';
import '../l10n/messages.dart';
import 'dose_curve.dart';
import 'period_days.dart';

/// O măsură de la ultima vizită până azi, lângă aceeași măsură din perioada dinainte, la fel de lungă.
class VisitChange {
  const VisitChange(this.label, {required this.now, required this.before, this.decimals = 0, this.lowerIsBetter = true});

  final String label;
  final double now;
  final double? before;
  final int decimals;
  final bool lowerIsBetter;

  /// Diferența în procente; null = nu există cu ce compara.
  int? get percent => switch (before) {
    final b? when b > 0 => ((now - b) / b * 100).round(),
    _ => null,
  };
}

/// Dozele sărite ale unui medicament. [often] = ora la care se sar cele mai multe, dacă iese în evidență.
typedef MissedDoses = ({Medication med, int missed, int scheduled, String? often});

/// Pagina de dinaintea consultației, numai din reguli: ce s-a schimbat, dozele, episoadele. Nu dă sfaturi.
class VisitSummary {
  VisitSummary._({
    required this.record,
    required this.since,
    required this.now,
    required this.changes,
    required this.doses,
    required this.missed,
    required this.added,
    required this.curve,
    required this.motor,
    required this.alerts,
    required this.impacts,
  });

  /// Când nu se știe data ultimei vizite.
  static const usualDays = 30;

  final PatientRecord record;
  final DateTime since, now;
  final List<VisitChange> changes;

  /// Doze programate în perioadă, cu tot cu cele luate.
  final int doses;
  final List<MissedDoses> missed;

  /// Medicamentele adăugate în listă după ultima vizită.
  final List<Medication> added;
  final DoseCurve curve;
  final MotorStateSummary motor;
  final List<SessionRecord> alerts;
  final List<SafetyEvent> impacts;

  int get days => daysBetween(since, now) + 1;
  int get missedTotal => missed.fold(0, (sum, m) => sum + m.missed);
  int? get adherence => doses == 0 ? null : (100 * (doses - missedTotal) / doses).round();

  /// De unde trebuie citite datele: perioada de dinaintea ultimei vizite, la fel de lungă.
  static DateTime loadFrom(DateTime since, DateTime now) {
    return DateTime(since.year, since.month, since.day - daysBetween(since, now) - 1);
  }

  static VisitSummary of(PatientRecord record, {required DateTime since, required DateTime now}) {
    final start = dayOf(since), before = loadFrom(since, now);
    bool recent(DateTime at) => !at.isBefore(start) && !at.isAfter(now);
    double? mean(Iterable<num> values) {
      var sum = 0.0, n = 0;
      for (final v in values) {
        sum += v;
        n++;
      }
      return n == 0 ? null : sum / n;
    }

    VisitChange? points(String label, List<TestPoint> list, {int decimals = 0, bool lowerIsBetter = true}) {
      final now = mean(list.where((p) => recent(p.at)).map((p) => p.value));
      if (now == null) return null;
      final old = mean(list.where((p) => !p.at.isBefore(before) && p.at.isBefore(start)).map((p) => p.value));
      return VisitChange(label, now: now, before: old, decimals: decimals, lowerIsBetter: lowerIsBetter);
    }

    final tremor = mean(record.samples.where((s) => recent(s.at)).map((s) => s.index));
    final doses = pastDoses(meds: record.meds, intakes: record.intakes, from: start, to: now, now: now.subtract(missedAfter)).toList();
    return VisitSummary._(
      record: record,
      since: start,
      now: now,
      changes: [
        if (tremor != null)
          VisitChange(
            tr('Indicele de tremor'),
            now: tremor,
            before: mean(record.samples.where((s) => !s.at.isBefore(before) && s.at.isBefore(start)).map((s) => s.index)),
          ),
        ?points(tr('Viteza la tapping'), record.tapping, decimals: 1, lowerIsBetter: false),
        ?points(tr('Spirala (0–100)'), record.spirals),
        ?points(tr('Tremorul vocal (0–100)'), record.voices),
      ],
      doses: doses.length,
      missed: [
        for (final m in record.meds.where((m) => m.active))
          if (doses.where((d) => d.med.id == m.id).toList() case final own when own.any((d) => !d.taken))
            (med: m, missed: own.where((d) => !d.taken).length, scheduled: own.length, often: _often(own.where((d) => !d.taken))),
      ],
      // Cele cu doze notate înainte de vizită erau deja în listă: doar li s-au schimbat orele.
      added: [
        for (final m in record.meds)
          if (recent(m.createdAt) && !record.intakes.any((i) => i.medId == m.id && i.scheduledAt.isBefore(start))) m,
      ],
      curve: DoseCurve.of(samples: record.samples, intakes: record.intakes, now: now),
      motor: MotorStateSummary.of(record.motorStates, from: start, to: now),
      alerts: alertEpisodes(record.sessions.where((s) => recent(s.startedAt)).toList()),
      impacts: record.safetyEvents.where((e) => recent(e.at)).toList(),
    );
  }

  /// Ora la care s-au sărit cel puțin două doze și cel puțin jumătate din ele; la un medicament luat o dată pe zi
  /// nu spune nimic nou.
  static String? _often(Iterable<({Medication med, DateTime at, bool taken})> missed) {
    final byTime = <String, int>{};
    for (final d in missed) {
      final time = hm(d.at.hour, d.at.minute);
      byTime[time] = (byTime[time] ?? 0) + 1;
    }
    final (time, count) = byTime.entries.fold(('', 0), (best, e) => e.value > best.$2 ? (e.key, e.value) : best);
    return missed.first.med.times.length > 1 && count >= 2 && count * 2 >= missed.length ? time : null;
  }
}
