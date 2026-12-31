import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:manusa_app/core/contract.dart';
import 'package:manusa_app/data/db/models.dart';
import 'package:manusa_app/services/history_stats.dart';

double? _mean(Iterable<SampleRecord> samples) {
  final values = samples.map((sample) => sample.index).toList();
  return values.isEmpty ? null : values.reduce((a, b) => a + b) / values.length;
}

bool _sameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;

void main() {
  setUpAll(() => initializeDateFormatting('ro'));
  final now = DateTime(2026, 12, 5, 12);
  final samples = [
    for (var day = -200; day <= 2; day++)
      for (var minute = 0; minute <= (day + 200) % 13; minute++)
        SampleRecord(
          at: DateTime(now.year, now.month, now.day + day, 6 + minute % 18, minute),
          frequency: 5,
          rms: 4,
          index: (day + 200 + minute * 7) % 101,
          state: HandState.rest,
          fingers: const [20, 50],
        ),
  ].reversed.toList();
  final sessions = [
    for (var day = -100; day <= 2; day++)
      SessionRecord(
        id: day + 100,
        startedAt: DateTime(now.year, now.month, now.day + day, 9),
        endedAt: DateTime(now.year, now.month, now.day + day, 9, 1),
        activity: HandState.rest,
        note: '',
        avgFrequency: 5,
        avgIndex: 40,
        maxIndex: 60,
        alertCount: 0,
        simulated: false,
        kind: day.isEven ? SessionKind.test : SessionKind.free,
      ),
  ];

  void checkMetrics(PeriodStats stats, List<SampleRecord> previous) {
    final current = samples.where((sample) => stats.range.contains(sample.at)).toList();
    final mean = _mean(current);
    final prev = _mean(previous);
    expect(stats.mean, mean);
    expect(stats.deltaPercent, mean == null || prev == null || prev == 0 ? null : ((mean - prev) / prev * 100).round());
    expect(stats.peak, current.isEmpty ? null : current.map((sample) => sample.index).reduce(math.max));
    expect(stats.overThreshold, current.isEmpty ? null : 100 * current.where((sample) => sample.index > 60).length / current.length);
    expect(stats.sessions, sessions.where((session) => stats.range.contains(session.startedAt)).length);
    expect(stats.testDays, sessions.where((session) => stats.range.contains(session.startedAt) && session.kind != SessionKind.free).length);
  }

  for (final period in Period.values) {
    test('statistici ${period.name}: valori și bare identice cu agregarea directă pe date neordonate', () {
      final range = rangeFor(period, 0, now);
      final prev = rangeFor(period, 1, now);
      final previous = samples.where((sample) => prev.contains(sample.at)).toList();
      final result = computeStats(
        period: period,
        range: range,
        samples: samples,
        previous: previous,
        sessions: sessions,
        threshold: 60,
        now: now,
      );
      checkMetrics(result, previous);
      final current = samples.where((sample) => range.contains(sample.at));
      for (var i = 0; i < result.bars.length; i++) {
        final expected = period == Period.day
            ? current.where((sample) => sample.at.hour == i + 6)
            : current.where((sample) => _sameDay(sample.at, DateTime(range.start.year, range.start.month, range.start.day + i)));
        expect(result.bars[i].value, _mean(expected), reason: 'bara $i');
      }
    });
  }
  for (final days in [7, 30, 90]) {
    test('statistici $days zile: media barelor săptămânale rămâne ponderată după eșantioane', () {
      final start = DateTime(now.year, now.month, now.day - days + 1);
      final previous = samples.where((sample) => sample.at.isBefore(start)).toList();
      final result = rollingStats(days: days, samples: samples, previous: previous, sessions: sessions, threshold: 60, now: now);
      checkMetrics(result, previous);
      for (var i = 0; i < result.bars.length; i++) {
        final from = DateTime(start.year, start.month, start.day + (days > 31 ? i * 7 : i));
        final to = DateTime(from.year, from.month, from.day + (days > 31 ? 7 : 1));
        final values = samples.where((sample) => result.range.contains(sample.at) && !sample.at.isBefore(from) && sample.at.isBefore(to));
        expect(result.bars[i].value, _mean(values), reason: 'bara $i');
      }
      expect(result.cells.last.value, _mean(samples.where((sample) => _sameDay(sample.at, now))));
    });
  }
}
