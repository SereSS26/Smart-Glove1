import '../../data/medications.dart';
import 'command_parser.dart';
import 'spoken_text.dart';

/// Ce doză din programul de azi se potrivește cu ce a spus omul. Nimic nu se bifează de aici.
sealed class DoseMatch {
  const DoseMatch();
}

/// Medicamentele de la aceeași oră: mai trebuie un „da”.
class DoseFound extends DoseMatch {
  const DoseFound(this.doses, {this.early});
  final List<PlanEntry> doses;

  /// Cât mai e până la ora din program, când e prea devreme ca să fie de la sine înțeles.
  final Duration? early;
}

/// Doza era deja bifată.
class DoseDone extends DoseMatch {
  const DoseDone(this.doses);
  final List<PlanEntry> doses;
}

/// Nu e clar care: se alege dintre dozele nebifate, pe ore.
class DoseChoice extends DoseMatch {
  const DoseChoice(this.slots, {this.unknown = ''});
  final List<List<PlanEntry>> slots;

  /// Numele rostit, când nu e printre medicamentele de azi.
  final String unknown;
}

class NoDoseToday extends DoseMatch {
  const NoDoseToday();
}

/// Dozele zilei, grupate după oră.
List<List<PlanEntry>> doseSlots(Iterable<PlanEntry> doses) {
  final byTime = <DateTime, List<PlanEntry>>{};
  for (final d in doses) {
    (byTime[d.at] ??= []).add(d);
  }
  return [for (final at in byTime.keys.toList()..sort()) byTime[at]!];
}

DoseMatch findDose(TakeDose said, List<PlanEntry> plan, DateTime now) {
  final doses = plan.where((e) => e.isDose).toList();
  if (doses.isEmpty) return const NoDoseToday();
  // O doză sărită se poate bifa totuși; una luată, nu.
  bool open(PlanEntry e) => e.status != PlanStatus.done;
  DoseMatch choose([String unknown = '']) {
    final slots = doseSlots(doses.where(open));
    return slots.isEmpty ? DoseDone(doses) : DoseChoice(slots, unknown: unknown);
  }

  final names = namesIn(said.heard, doses.map((e) => e.med!.name));
  if (names.isEmpty && said.name.isNotEmpty) return choose(said.name);
  var fits = names.isEmpty ? doses : doses.where((e) => names.contains(e.med!.name)).toList();
  if (said.time case final time?) {
    // „Pastila de la opt” poate fi programată la 8:15, iar „cea de la două” e la 14:00.
    Duration away(PlanEntry e) {
      final at = atTime(e.at, time), apart = e.at.difference(at).abs();
      final later = e.at.difference(at.add(const Duration(hours: 12))).abs();
      return said.part == null && later < apart ? later : apart;
    }

    final near = fits.where((e) => away(e) <= const Duration(minutes: 60)).toList()..sort((a, b) => away(a).compareTo(away(b)));
    fits = near.where((e) => away(e) == away(near.first)).toList();
  } else if (said.part case final part?) {
    fits = fits.where((e) => part.contains(e.at.hour)).toList();
  }
  if (fits.isEmpty) return choose();
  final left = fits.where(open).toList();
  if (left.isEmpty) return DoseDone(fits);
  // Ultima doză la care i-a venit ora; dacă n-a venit niciuneia, următoarea.
  final slots = doseSlots(left);
  final slot = slots.lastWhere((s) => !now.isBefore(s.first.at.subtract(dueBefore)), orElse: () => slots.first);
  final wait = slot.first.at.difference(now);
  return DoseFound(slot, early: wait > dueBefore ? wait : null);
}

/// Ce urmează de luat: dozele la care le-a venit ora și nu sunt bifate, apoi următoarea din program.
({List<PlanEntry> now, List<PlanEntry> next}) nextDoses(List<PlanEntry> plan) {
  final doses = plan.where((e) => e.isDose).toList();
  final upcoming = doseSlots(doses.where((e) => e.status == PlanStatus.upcoming));
  return (
    now: doses.where((e) => e.status == PlanStatus.due || e.status == PlanStatus.missed || e.status == PlanStatus.snoozed).toList(),
    next: upcoming.isEmpty ? const [] : upcoming.first,
  );
}
