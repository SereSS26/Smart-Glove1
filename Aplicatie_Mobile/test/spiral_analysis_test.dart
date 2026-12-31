import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:manusa_app/services/spiral_analysis.dart';

const _center = Offset(150, 150);
const _maxRadius = 120.0;

/// O spirală desenată în 10 s, cu un tremur de [tremor] pixeli la 5 Hz, până la [turns] ture.
List<SpiralSample> _draw({double tremor = 0, double turns = SpiralAnalyzer.turns, bool mirrored = false, double jitter = 0}) {
  final random = math.Random(1);
  return [
    for (var i = 0; i <= 600; i++)
      () {
        final theta = turns * 2 * math.pi * i / 600;
        final r = _maxRadius * theta / SpiralAnalyzer.maxTheta + tremor * math.sin(2 * math.pi * 5 * i / 60);
        final noise = Offset(random.nextDouble() - 0.5, random.nextDouble() - 0.5) * 2 * jitter;
        return SpiralSample(
          position: _center + Offset.fromDirection(mirrored ? -theta : theta, r) + noise,
          timeMs: (i * 1000 / 60).round(),
        );
      }(),
  ];
}

SpiralAnalysisResult? _analyze(List<SpiralSample> samples) => SpiralAnalyzer.analyze(samples, center: _center, maxRadius: _maxRadius);

void main() {
  test('spirala trasată exact pe linie are indicele aproape zero și toată lungimea', () {
    final result = _analyze(_draw())!;
    expect(result.tremorIndex, lessThan(5));
    expect(result.radialErrorPct, lessThan(0.5));
    expect(result.coveragePct, greaterThan(98));
  });

  test('un tremur mai mare dă un indice mai mare și frecvența lui', () {
    final mild = _analyze(_draw(tremor: 2))!, strong = _analyze(_draw(tremor: 6))!;
    expect(mild.tremorIndex, greaterThan(_analyze(_draw())!.tremorIndex));
    expect(strong.tremorIndex, greaterThan(mild.tremorIndex + 10));
    expect(strong.tremorFreqHz, closeTo(5, 0.6));
  });

  test('tremurul din jurul centrului nu încurcă numărarea turelor', () {
    for (var jitter = 1.0; jitter <= 8; jitter++) {
      expect(_analyze(_draw(jitter: jitter))!.coveragePct, greaterThan(90), reason: 'zgomot de $jitter px');
    }
  });

  test('punctul de pornire din centru nu e socotit abatere, oricare ar fi unghiul lui', () {
    final samples = [
      for (var i = 0; i < 60; i++) SpiralSample(position: _center + Offset.fromDirection(i * 2.4, 1), timeMs: i * 16),
      for (final s in _draw()) SpiralSample(position: s.position, timeMs: s.timeMs + 1000),
    ];
    expect(_analyze(samples)!.radialErrorPct, lessThan(1));
  });

  test('o linie dreaptă, o atingere scurtă sau mai puțin de jumătate de tură nu se analizează', () {
    final line = [for (var i = 0; i < 100; i++) SpiralSample(position: _center + Offset(i * 1.2, 0), timeMs: i * 20)];
    expect(_analyze(line), isNull);
    expect(_analyze(_draw().take(10).toList()), isNull);
    expect(_analyze(_draw(turns: 0.4)), isNull);
    expect(_analyze(_draw(turns: 1)), isNotNull);
  });

  test('sensul desenului nu contează la lungime', () {
    expect(_analyze(_draw(mirrored: true))!.coveragePct, greaterThan(90));
  });
}
