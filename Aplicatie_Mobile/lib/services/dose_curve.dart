import '../data/db/models.dart';
import '../data/medications.dart';
import '../l10n/messages.dart';

/// Media indicelui într-o oră de după doză și din câte doze vine.
typedef DoseHour = ({double mean, int doses});

/// Curba dozei: tremorul la o oră, două, trei… după medicament. Arată cât ține efectul; ce e de făcut hotărăște
/// medicul, iar aplicația nu propune nicio schimbare.
class DoseCurve {
  const DoseCurve._({
    required this.hours,
    required this.before,
    required this.doses,
    required this.days,
    required this.rising,
    required this.gap,
    this.rise,
  });

  /// Câte zile din urmă intră în curbă.
  static const window = 14;

  /// Câte ore după doză se urmăresc, cel mult.
  static const _reach = 8;

  /// O oră contează dacă are măsurători în cel puțin atâtea minute, iar o bară apare de la atâtea doze în sus.
  static const _minutes = 2, _minDoses = 3;

  /// Sub atâtea zile măsurate la ore diferite nu se trage nicio concluzie.
  static const _minDays = 5;

  /// Mediile pe ore, de la prima oră; null = prea puține măsurători.
  final List<DoseHour?> hours;

  /// Media din ora dinaintea dozei.
  final DoseHour? before;

  /// Doze după care există măsurători.
  final int doses;

  /// Zilele măsurate destul ca să se vadă dacă efectul scade și, dintre ele, cele în care scade.
  final int days, rising;

  /// După câte ore crește de obicei indicele la loc; null = nu se vede așa ceva.
  final int? rise;

  /// Indicele crește, dar după ore în care nu s-a măsurat: nu se știe când a început.
  final bool gap;

  bool get hasChart => hours.nonNulls.length >= 3;

  /// Ce se vede, în cuvinte.
  String get finding {
    if (!hasChart || days < _minDays || gap) {
      return tr('Prea puține măsurători la ore diferite după doză. E nevoie de cel puțin {0} zile.', [_minDays]);
    }
    if (rise case final h?) {
      return h == 1
          ? tr('În {0} din {1} zile, indicele crește din nou la cam o oră după doză.', [rising, days])
          : tr('În {0} din {1} zile, indicele crește din nou la cam {2} ore după doză.', [rising, days, h]);
    }
    final means = [for (final h in hours.nonNulls) h.mean]..sort();
    return means.last - means.first < 8
        ? tr('Indicele rămâne cam la fel în orele de după doză.')
        : tr('Indicele se schimbă după doză, dar nu la fel în fiecare zi.');
  }

  /// [samples] și [intakes] pot fi din orice interval; se folosesc cele din ultimele [window] zile dinaintea lui [now].
  static DoseCurve of({required List<SampleRecord> samples, required List<Intake> intakes, required DateTime now}) {
    final from = DateTime(now.year, now.month, now.day - window + 1);
    final taken = [
      for (final i in intakes)
        if (i.status == IntakeStatus.taken) i.at ?? i.scheduledAt,
    ].where((t) => !t.isBefore(from) && t.isBefore(now)).toList()..sort();
    // Medicamentele luate împreună sunt o singură doză.
    final doses = <DateTime>[];
    for (final t in taken) {
      if (doses.isEmpty || t.difference(doses.last) > const Duration(minutes: 30)) doses.add(t);
    }

    final after = <(int, int), _Mean>{}, ahead = <int, _Mean>{};
    for (final s in samples) {
      // Ultima doză luată înainte de măsurătoare (căutare binară).
      var lo = 0, hi = doses.length;
      while (lo < hi) {
        final mid = (lo + hi) >> 1;
        doses[mid].isAfter(s.at) ? hi = mid : lo = mid + 1;
      }
      if (lo < doses.length && doses[lo].difference(s.at) <= const Duration(hours: 1)) (ahead[lo] ??= _Mean()).add(s);
      if (lo == 0) continue;
      final hour = s.at.difference(doses[lo - 1]).inHours;
      if (hour < _reach) (after[(lo - 1, hour)] ??= _Mean()).add(s);
    }
    after.removeWhere((_, m) => m.minutes < _minutes);
    ahead.removeWhere((_, m) => m.minutes < _minutes);

    // Fiecare doză cântărește la fel, oricât de mult a fost purtată mănușa după ea.
    DoseHour? average(Iterable<_Mean> means) {
      final values = [for (final m in means) m.value];
      return values.length < _minDoses ? null : (mean: values.reduce((a, b) => a + b) / values.length, doses: values.length);
    }

    final hours = [
      for (var h = 0; h < _reach; h++)
        average([
          for (final MapEntry(:key, :value) in after.entries)
            if (key.$2 == h) value,
        ]),
    ];
    while (hours.isNotEmpty && hours.last == null) {
      hours.removeLast();
    }

    var measured = 0, rising = 0;
    final byDay = <DateTime, Map<int, List<double>>>{};
    for (final MapEntry(key: (dose, hour), value: mean) in after.entries) {
      ((byDay[dayOf(doses[dose])] ??= {})[hour] ??= []).add(mean.value);
    }
    for (final day in byDay.values) {
      final means = {for (final h in day.keys.toList()..sort()) h: day[h]!.reduce((a, b) => a + b) / day[h]!.length};
      if (means.length < 3) continue;
      measured++;
      if (_riseIn(means) != null) rising++;
    }
    // Ora se citește din media tuturor dozelor: într-o singură zi lipsesc mereu câteva ore, iar creșterea ar părea târzie.
    final rise = _riseIn({
      for (final (h, hour) in hours.indexed)
        if (hour != null) h: hour.mean,
    });
    // Se spune doar ce se repetă: în cel puțin jumătate din zile și în media tuturor dozelor.
    final repeats = measured >= _minDays && rising * 2 >= measured;
    // Cine măsoară numai dimineața și seara vede diferența, nu și ora la care a început.
    final gap = repeats && rise != null && hours[rise - 1] == null;
    return DoseCurve._(
      hours: hours,
      before: average(ahead.values),
      doses: {for (final (dose, _) in after.keys) dose}.length,
      days: measured,
      rising: rising,
      gap: gap,
      rise: repeats && !gap ? rise : null,
    );
  }

  /// Ora de la care indicele urcă peste minimul de după doză și rămâne sus până la doza următoare.
  static int? _riseIn(Map<int, double> means) {
    if (means.length < 2) return null;
    final order = means.keys.toList();
    final low = order.take(order.length - 1).reduce((a, b) => means[b]! < means[a]! ? b : a);
    final limit = means[low]! + (means[low]! * 0.25 > 8 ? means[low]! * 0.25 : 8);
    int? from;
    for (final h in order.where((h) => h > low)) {
      if (means[h]! < limit) {
        from = null;
      } else {
        from ??= h;
      }
    }
    return from;
  }
}

class _Mean {
  double _sum = 0;
  int _count = 0;
  final _minutes = <int>{};

  void add(SampleRecord s) {
    _sum += s.index;
    _count++;
    _minutes.add(s.at.millisecondsSinceEpoch ~/ Duration.millisecondsPerMinute);
  }

  double get value => _sum / _count;
  int get minutes => _minutes.length;
}
