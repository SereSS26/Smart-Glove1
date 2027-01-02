import 'dart:math' show min;

import '../l10n/messages.dart';
import '../core/format.dart';
import '../data/db/models.dart';
import 'insight.dart';

/// Perioada din Istoric.
enum Period { day, week, month }

/// Intervalul unei perioade: [start, end), plus eticheta afișată.
class PeriodRange {
  const PeriodRange(this.start, this.end, this.label);
  final DateTime start;
  final DateTime end;
  final String label;

  bool contains(DateTime t) => !t.isBefore(start) && t.isBefore(end);
  int get days => DateTime.utc(end.year, end.month, end.day).difference(DateTime.utc(start.year, start.month, start.day)).inDays;
}

DateTime _day(DateTime t) => DateTime(t.year, t.month, t.day);

/// Intervalul perioadei [p], mutat cu [offset] perioade înapoi (0 = cea de acum).
/// Săptămâna începe lunea; luna e luna calendaristică.
PeriodRange rangeFor(Period p, int offset, DateTime now) {
  final today = _day(now);
  switch (p) {
    case Period.day:
      final d = DateTime(today.year, today.month, today.day - offset);
      final label = offset == 0
          ? tr('Azi · {0}', [Fmt.dayMonth(d)])
          : (offset == 1 ? tr('Ieri · {0}', [Fmt.dayMonth(d)]) : Fmt.weekdayDate(d));
      return PeriodRange(d, DateTime(d.year, d.month, d.day + 1), label);
    case Period.week:
      final monday = DateTime(today.year, today.month, today.day - (today.weekday - 1) - 7 * offset);
      final sunday = DateTime(monday.year, monday.month, monday.day + 6);
      return PeriodRange(monday, DateTime(monday.year, monday.month, monday.day + 7), Fmt.dayRange(monday, sunday));
    case Period.month:
      final m = DateTime(today.year, today.month - offset);
      return PeriodRange(m, DateTime(m.year, m.month + 1), Fmt.monthYear(m));
  }
}

/// O bară din grafic: eticheta, media (null = fără date) și dacă e „acum”.
class StatBar {
  const StatBar(this.label, this.value, {this.highlight = false, this.dose = false, this.detail});

  /// Ce scrie sub bară; gol când nu e loc pentru toate.
  final String label;

  /// Ora sau ziua întreagă.
  final String? detail;
  final double? value;
  final bool highlight;

  /// O doză luată în acel interval (marcaj sub bară).
  final bool dose;
}

/// O zi din calendarul lunii: ziua, media ei (null = fără date), dacă e azi și dacă e în viitor.
class DayCell {
  const DayCell(this.day, this.value, {this.today = false, this.future = false});
  final int day;
  final double? value;
  final bool today;
  final bool future;
}

/// Tot ce arată Istoricul pentru o perioadă.
class PeriodStats {
  const PeriodStats({
    required this.range,
    required this.mean,
    this.previousMean,
    required this.deltaPercent,
    required this.overThreshold,
    required this.peak,
    required this.sessions,
    required this.testDays,
    required this.bars,
    required this.cells,
    required this.leadingBlanks,
  });

  final PeriodRange range;

  /// Media indicelui pe toate secundele înregistrate; null = fără date.
  final double? mean;

  /// Media perioadei la fel de lungi de dinainte.
  final double? previousMean;

  /// Diferența față de perioada anterioară, în procente (minus = mai puțin tremor = mai bine).
  final int? deltaPercent;

  /// Cât din timpul înregistrat a fost peste prag, în procente.
  final double? overThreshold;
  final int? peak;
  final int sessions;

  /// În câte zile s-a făcut cel puțin un test.
  final int testDays;
  final List<StatBar> bars;

  /// Calendarul lunii (doar la [Period.month]) și câte căsuțe goale îl preced (luni = prima coloană).
  final List<DayCell> cells;
  final int leadingBlanks;
}

double? _mean(Iterable<num> xs) {
  var s = 0.0, n = 0;
  for (final x in xs) {
    s += x;
    n++;
  }
  return n == 0 ? null : s / n;
}

int _dayKey(DateTime day) => day.year * 10000 + day.month * 100 + day.day;

/// Păstrăm suma și numărul, nu câte o copie a tuturor indicilor pentru fiecare
/// zi. Media săptămânii rămâne ponderată după numărul de eșantioane.
class _Average {
  int total = 0;
  int count = 0;

  void add(int index) {
    total += index;
    count++;
  }

  void merge(_Average? other) {
    total += other?.total ?? 0;
    count += other?.count ?? 0;
  }

  double? get mean => count == 0 ? null : total / count;
}

class _SampleStats extends _Average {
  int over = 0;
  int? peak;
  final byDay = <int, _Average>{};
  final byHour = <int, _Average>{};

  _SampleStats(List<SampleRecord> samples, PeriodRange range, int threshold, {bool hours = false}) {
    for (final sample in samples) {
      if (!range.contains(sample.at)) continue;
      final index = sample.index;
      add(index);
      if (index > threshold) over++;
      if (peak == null || index > peak!) peak = index;
      byDay.putIfAbsent(_dayKey(sample.at), _Average.new).add(index);
      if (hours) byHour.putIfAbsent(sample.at.hour, _Average.new).add(index);
    }
  }
}

PeriodStats _statsFrom({
  required PeriodRange range,
  required _SampleStats samples,
  required List<SampleRecord> previous,
  required List<SessionRecord> sessions,
  required List<StatBar> bars,
  required List<DayCell> cells,
  required int leadingBlanks,
}) {
  final mean = samples.mean;
  final prevMean = _mean(previous.map((s) => s.index));
  final delta = mean == null || prevMean == null || prevMean == 0 ? null : ((mean - prevMean) / prevMean * 100).round();
  var sessionCount = 0;
  final testDays = <int>{};
  for (final session in sessions) {
    if (!range.contains(session.startedAt)) continue;
    sessionCount++;
    if (session.kind != SessionKind.free) testDays.add(_dayKey(session.startedAt));
  }
  return PeriodStats(
    range: range,
    mean: mean,
    previousMean: prevMean,
    deltaPercent: delta,
    overThreshold: samples.count == 0 ? null : 100 * samples.over / samples.count,
    peak: samples.peak,
    sessions: sessionCount,
    testDays: testDays.length,
    bars: bars,
    cells: cells,
    leadingBlanks: leadingBlanks,
  );
}

/// Calculează statisticile unei perioade din eșantioanele ei (unul pe secundă) și ale celei anterioare.
PeriodStats computeStats({
  required Period period,
  required PeriodRange range,
  required List<SampleRecord> samples,
  required List<SampleRecord> previous,
  required List<SessionRecord> sessions,
  required int threshold,
  required DateTime now,
  Set<int> doseHours = const {},
}) {
  final aggregate = _SampleStats(samples, range, threshold, hours: period == Period.day);

  final bars = <StatBar>[];
  final cells = <DayCell>[];
  var blanks = 0;
  final today = _day(now);
  switch (period) {
    case Period.day:
      // De la 6 dimineața; dacă s-a măsurat sau s-a luat o doză noaptea, de la ora aceea.
      for (var h = [6, ...aggregate.byHour.keys, ...doseHours].reduce(min); h <= 23; h++) {
        bars.add(
          StatBar(
            h % 3 == 0 ? '$h' : '',
            aggregate.byHour[h]?.mean,
            highlight: range.contains(now) && now.hour == h,
            dose: doseHours.contains(h),
            detail: '$h:00',
          ),
        );
      }
    case Period.week:
      final letters = Fmt.weekdayLabels(narrow: true);
      for (var d = 0; d < 7; d++) {
        final day = DateTime(range.start.year, range.start.month, range.start.day + d);
        bars.add(StatBar(letters[d], aggregate.byDay[_dayKey(day)]?.mean, highlight: day == today, detail: Fmt.weekdayDate(day)));
      }
    case Period.month:
      blanks = range.start.weekday - 1;
      for (var d = 1; d <= range.days; d++) {
        final date = DateTime(range.start.year, range.start.month, d);
        final mean = aggregate.byDay[_dayKey(date)]?.mean;
        cells.add(DayCell(d, mean, today: date == today, future: date.isAfter(today)));
        bars.add(StatBar(d % 5 == 0 ? '$d' : '', mean, highlight: date == today));
      }
  }

  return _statsFrom(
    range: range,
    samples: aggregate,
    previous: previous,
    sessions: sessions,
    bars: bars,
    cells: cells,
    leadingBlanks: blanks,
  );
}

/// Observații simple din datele tale (nu sfaturi medicale): dimineața față de seară.
Insight? morningEveningInsight(List<SampleRecord> samples) {
  final morning = _mean(samples.where((s) => s.at.hour >= 6 && s.at.hour < 12).map((s) => s.index));
  final evening = _mean(samples.where((s) => s.at.hour >= 18 && s.at.hour <= 23).map((s) => s.index));
  if (morning == null || evening == null || morning == 0) return null;
  final d = ((evening - morning) / morning * 100).round();
  return Insight(
    d.abs() < 8
        ? tr('Tremorul e cam la fel dimineața și seara.')
        : d > 0
        ? tr('Seara, tremorul e cu {0} % mai mare decât dimineața.', [d])
        : tr('Seara, tremorul e cu {0} % mai mic decât dimineața.', [-d]),
    reference: (tr('Dimineața'), morning),
    value: (tr('Seara'), evening),
  );
}

/// Statisticile ultimelor [days] zile (7, 30 sau 90), pentru medic: bare pe zile (pe săptămâni la 90)
/// și calendarul ultimelor zile (cel mult 5 săptămâni).
PeriodStats rollingStats({
  required int days,
  required List<SampleRecord> samples,
  required List<SampleRecord> previous,
  required List<SessionRecord> sessions,
  required int threshold,
  required DateTime now,
}) {
  final today = _day(now);
  final start = DateTime(today.year, today.month, today.day - days + 1);
  final range = PeriodRange(start, DateTime(today.year, today.month, today.day + 1), tr('ultimele {0} zile', [days]));
  final aggregate = _SampleStats(samples, range, threshold);
  final byDay = aggregate.byDay;
  final bars = <StatBar>[];
  if (days <= 31) {
    final letters = Fmt.weekdayLabels(narrow: true);
    for (var d = 0; d < days; d++) {
      final day = DateTime(start.year, start.month, start.day + d);
      final label = days <= 7 ? letters[day.weekday - 1] : (day.day % 5 == 0 ? '${day.day}' : '');
      bars.add(StatBar(label, byDay[_dayKey(day)]?.mean, highlight: day == today));
    }
  } else {
    for (var w = 0; w * 7 < days; w++) {
      final values = _Average();
      for (var d = w * 7; d < w * 7 + 7 && d < days; d++) {
        values.merge(byDay[_dayKey(DateTime(start.year, start.month, start.day + d))]);
      }
      bars.add(StatBar(w % 2 == 0 ? tr('S{0}', [w + 1]) : '', values.mean, highlight: (w + 1) * 7 >= days));
    }
  }
  final calDays = days < 35 ? days : 35;
  final calStart = DateTime(today.year, today.month, today.day - calDays + 1);
  final cells = [
    for (var d = 0; d < calDays; d++)
      () {
        final day = DateTime(calStart.year, calStart.month, calStart.day + d);
        return DayCell(day.day, byDay[_dayKey(day)]?.mean, today: day == today);
      }(),
  ];
  return _statsFrom(
    range: range,
    samples: aggregate,
    previous: previous,
    sessions: sessions,
    bars: bars,
    cells: cells,
    leadingBlanks: calStart.weekday - 1,
  );
}

/// Media pe fiecare zi din ultimele [days] zile (null = fără date), pentru mini-graficele medicului.
List<double?> dailyMeans(List<SampleRecord> samples, {required int days, required DateTime now}) {
  final today = _day(now);
  final byDay = <int, _Average>{};
  for (final s in samples) {
    byDay.putIfAbsent(_dayKey(s.at), _Average.new).add(s.index);
  }
  return [for (var d = days - 1; d >= 0; d--) byDay[_dayKey(DateTime(today.year, today.month, today.day - d))]?.mean];
}
