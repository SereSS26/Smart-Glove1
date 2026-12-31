import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:manusa_app/core/contract.dart';
import 'package:manusa_app/data/db/models.dart';
import 'package:manusa_app/data/medications.dart';
import 'package:manusa_app/services/dose_curve.dart';

final now = DateTime(2026, 12, 20, 22);

/// Câteva minute cu mănușa pe mână, la [hours] ore după fiecare doză de la 8 și 14. [worn] = cât de des e purtată la
/// orele acelea (1 = de fiecare dată).
({List<SampleRecord> samples, List<Intake> intakes}) weeks({
  required double Function(double hours) level,
  List<double> hours = const [0.3, 1.4, 2.4, 3.4, 4.4, 5.3],
  int days = 14,
  double noise = 0,
  int seed = 1,
  Duration every = const Duration(seconds: 10),
  bool taken = true,
  double worn = 1,
}) {
  final random = Random(seed);
  double gauss() => sqrt(-2 * log(1 - random.nextDouble())) * cos(2 * pi * random.nextDouble());
  final samples = <SampleRecord>[], intakes = <Intake>[];
  for (var d = 0; d < days; d++) {
    for (final hour in [8, 14]) {
      final dose = DateTime(now.year, now.month, now.day - d, hour);
      intakes.add(Intake(medId: 1, scheduledAt: dose, status: taken ? IntakeStatus.taken : IntakeStatus.skipped, at: dose));
      for (final h in hours) {
        if (worn < 1 && random.nextDouble() > worn) continue;
        final start = dose.add(Duration(seconds: (h * 3600).round()));
        final value = level(h) + noise * gauss();
        for (var s = Duration.zero; s < const Duration(minutes: 4); s += every) {
          samples.add(
            SampleRecord(
              at: start.add(s),
              frequency: 5,
              rms: 1,
              index: value.round().clamp(0, 100),
              state: HandState.rest,
              fingers: const [],
            ),
          );
        }
      }
    }
  }
  return (samples: samples, intakes: intakes);
}

DoseCurve curve(({List<SampleRecord> samples, List<Intake> intakes}) data) =>
    DoseCurve.of(samples: data.samples, intakes: data.intakes, now: now);

/// Efect bun între o oră și trei ore, apoi tremorul revine.
double wearsOff(double h) => h < 1 ? 48 : (h < 3 ? 30 : 52);

void main() {
  test('mediile pe ore, cu fiecare doză la fel de importantă', () {
    final c = curve(weeks(level: wearsOff));
    expect(c.hours.map((h) => h!.mean.round()), [48, 30, 30, 52, 52, 52]);
    expect(c.hours.first!.doses, 28);
    expect(c.before!.mean, 52, reason: 'ora dinaintea dozei de la 14');
    expect(c.doses, 28);
  });

  test('spune după câte ore scade efectul și în câte zile', () {
    final c = curve(weeks(level: wearsOff, noise: 4));
    expect(c.rise, 3);
    expect(c.days, 14);
    expect(c.rising, greaterThanOrEqualTo(12));
    expect(c.finding, 'În ${c.rising} din 14 zile, indicele crește din nou la cam 3 ore după doză.');
  });

  test('datele pe minut ale medicului dau aceeași curbă ca cele pe secundă', () {
    final seconds = curve(weeks(level: wearsOff)), minutes = curve(weeks(level: wearsOff, every: const Duration(minutes: 1)));
    expect(minutes.hours.map((h) => h!.mean), seconds.hours.map((h) => h!.mean));
    expect(minutes.rise, seconds.rise);
  });

  test('fără legătură cu doza nu inventează una', () {
    // 200 de pacienți simulați la care indicele variază la întâmplare, cât variază de la o purtare la alta.
    var found = 0;
    for (var seed = 0; seed < 200; seed++) {
      if (curve(weeks(level: (_) => 42, noise: 6, seed: seed)).rise != null) found++;
    }
    expect(found, lessThanOrEqualTo(4), reason: '$found din 200');
    expect(curve(weeks(level: (_) => 42)).finding, 'Indicele rămâne cam la fel în orele de după doză.');
  });

  test('găsește scăderea efectului și când măsurătorile variază', () {
    var found = 0;
    for (var seed = 0; seed < 100; seed++) {
      final rise = curve(weeks(level: wearsOff, noise: 6, seed: seed)).rise;
      if (rise == 3 || rise == 4) found++;
    }
    expect(found, greaterThanOrEqualTo(95), reason: '$found din 100');
  });

  test('ora rămâne cea bună și când mănușa e purtată doar o dată din două', () {
    var exact = 0;
    for (var seed = 0; seed < 100; seed++) {
      if (curve(weeks(level: wearsOff, noise: 6, seed: seed, worn: 0.5)).rise == 3) exact++;
    }
    expect(exact, greaterThanOrEqualTo(95), reason: '$exact din 100');
  });

  test('cu puține măsurători cere altele, fără concluzii', () {
    for (final data in [
      // Dimineața și seara: între două și cinci ore după doză nu s-a măsurat nimic, deci ora nu se știe.
      weeks(level: wearsOff, hours: const [1.4, 2.4, 5.3]),
      weeks(level: wearsOff, days: 3),
      weeks(level: wearsOff, hours: const [1.4]),
      weeks(level: wearsOff, taken: false),
      (samples: <SampleRecord>[], intakes: <Intake>[]),
    ]) {
      final c = curve(data);
      expect(c.rise, isNull);
      expect(c.finding, startsWith('Prea puține măsurători'));
    }
  });

  test('două medicamente luate împreună sunt o singură doză, iar cele vechi nu intră', () {
    final data = weeks(level: wearsOff);
    final both = [
      ...data.intakes,
      for (final i in data.intakes)
        Intake(medId: 2, scheduledAt: i.scheduledAt, status: IntakeStatus.taken, at: i.at!.add(const Duration(minutes: 10))),
    ];
    expect(DoseCurve.of(samples: data.samples, intakes: both, now: now).doses, 28);
    final later = DoseCurve.of(samples: data.samples, intakes: data.intakes, now: now.add(const Duration(days: 10)));
    expect(later.doses, 8);
  });
}
