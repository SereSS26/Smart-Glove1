import 'dart:math' as math;
import 'dart:ui' show Offset;

/// Un punct atins pe ecran în timpul testului Spiralei lui Arhimede.
class SpiralSample {
  const SpiralSample({required this.position, required this.timeMs});

  final Offset position;
  final int timeMs;
}

/// Rezultatul analizei matematice a spiralei desenate de pacient.
class SpiralAnalysisResult {
  const SpiralAnalysisResult({
    required this.tremorIndex,
    required this.radialErrorPct,
    required this.oscillationPct,
    required this.tremorFreqHz,
    required this.speedCv,
    required this.coveragePct,
    required this.durationSec,
    required this.traceErrors,
  });

  /// Indice calibrat 0–100 (0 = trasare perfect lină, 100 = tremor / deviație severă).
  final int tremorIndex;

  /// Eroarea radială RMS față de spirala ideală r(θ) = a·θ (% din raza maximă).
  final double radialErrorPct;

  /// Oscilația radială de înaltă frecvență (tremor la desenare, % din raza maximă).
  final double oscillationPct;

  /// Frecvența dominantă estimată a oscilațiilor din trasare (Hz), 0 dacă e lină.
  final double tremorFreqHz;

  /// Coeficientul de variație al vitezei de trasare (0 = ritm constant).
  final double speedCv;

  /// Cât din cele 2,5 ture ale spiralei a fost parcurs (0–100 %).
  final double coveragePct;
  final double durationSec;

  /// Seria de erori radiale eșantionate (pentru istoric/grafic).
  final List<double> traceErrors;

  Map<String, num> toMetrics() => {
    'radial_err_pct': double.parse(radialErrorPct.toStringAsFixed(1)),
    'osc_pct': double.parse(oscillationPct.toStringAsFixed(2)),
    'freq': double.parse(tremorFreqHz.toStringAsFixed(2)),
    'speed_cv': double.parse(speedCv.toStringAsFixed(2)),
    'coverage_pct': coveragePct.round(),
    'duration_sec': double.parse(durationSec.toStringAsFixed(1)),
  };
}

/// Motor de analiză matematică pentru Testul Spiralei lui Arhimede: r(θ) = maxRadius · θ / maxTheta.
abstract final class SpiralAnalyzer {
  static const double turns = 2.5;
  static const double maxTheta = turns * 2 * math.pi;

  /// Punctele spiralei ideale pentru desenare pe canvas.
  static List<Offset> idealSpiral(Offset center, double maxRadius, {int steps = 220}) {
    final pts = <Offset>[];
    for (var i = 0; i <= steps; i++) {
      final theta = maxTheta * i / steps;
      final r = maxRadius * theta / maxTheta;
      pts.add(Offset(center.dx + r * math.cos(theta), center.dy + r * math.sin(theta)));
    }
    return pts;
  }

  /// Analizează punctele desenate în raport cu centrul [center] și raza maximă [maxRadius].
  /// Întoarce `null` dacă trasarea este prea scurtă (atingere accidentală).
  static SpiralAnalysisResult? analyze(List<SpiralSample> samples, {required Offset center, required double maxRadius}) {
    if (samples.length < 18 || maxRadius <= 10) return null;

    final durationMs = (samples.last.timeMs - samples.first.timeMs).clamp(1, 1 << 30);
    final durationSec = durationMs / 1000.0;
    if (durationSec < 0.8) return null;

    // 1. Conversie în coordonate polare și unghiul total parcurs.
    final radii = <double>[];
    final thetas = <double>[];
    final times = <double>[];
    double? prevRawAngle;
    var turned = 0.0;
    var turnedInside = 0.0;

    for (final s in samples) {
      final dx = s.position.dx - center.dx;
      final dy = s.position.dy - center.dy;
      final r = math.sqrt(dx * dx + dy * dy);
      var rawAngle = math.atan2(dy, dx);
      if (rawAngle < 0) rawAngle += 2 * math.pi;
      // Lângă centru, un tremur de câțiva pixeli întoarce unghiul cu jumătate de tură. Rotirea se numără
      // de unde linia iese de acolo; partea dinăuntru e cât are spirala ideală până la aceeași rază.
      if (r >= maxRadius * 0.12) {
        if (prevRawAngle == null) {
          if (radii.isNotEmpty) turnedInside = maxTheta * r / maxRadius;
        } else {
          var delta = rawAngle - prevRawAngle;
          if (delta > math.pi) delta -= 2 * math.pi;
          if (delta < -math.pi) delta += 2 * math.pi;
          turned += delta;
        }
        prevRawAngle = rawAngle;
      }
      radii.add(r);
      thetas.add(rawAngle);
      times.add((s.timeMs - samples.first.timeMs) / 1000.0);
    }

    // Sensul desenului nu contează.
    final coveragePct = ((turned.abs() + turnedInside) / maxTheta * 100.0).clamp(0.0, 100.0);
    if (coveragePct < 20.0) return null;

    // 2. Eroarea radială față de r_ideal(θ) = maxRadius · θ / maxTheta (pe cel mai apropiat braț al spiralei).
    final radialResiduals = <double>[];
    final absErrors = <double>[];
    for (var i = 0; i < radii.length; i++) {
      final r = radii[i];
      // Căutăm cel mai apropiat braț al spiralei (tura k = 0, 1, 2) pentru unghiul curent. Spirala pornește
      // din centru, deci niciun punct nu e mai departe de ea decât raza lui.
      var bestResidual = r;
      for (var turn = 0; turn <= 3; turn++) {
        final candTheta = thetas[i] + turn * 2 * math.pi;
        if (candTheta > maxTheta + 0.5) continue;
        final idealR = maxRadius * (candTheta / maxTheta);
        final diff = r - idealR;
        if (diff.abs() < bestResidual.abs()) bestResidual = diff;
      }
      final errNorm = bestResidual / maxRadius;
      radialResiduals.add(errNorm);
      absErrors.add(errNorm.abs() * 100.0);
    }

    final mse = radialResiduals.map((e) => e * e).reduce((a, b) => a + b) / radialResiduals.length;
    final radialErrorPct = math.sqrt(mse) * 100.0;

    // 3. Re-eșantionare uniformă la 40 Hz (dt = 25 ms), ca analiza tremorului să fie
    // identică pe ecrane 60 Hz, 90 Hz și iPhone ProMotion 120 Hz.
    const resampleDt = 0.025;
    final resampled = <double>[];
    if (durationSec >= resampleDt * 4) {
      var j = 0;
      for (var t = 0.0; t <= durationSec + 1e-6; t += resampleDt) {
        while (j < times.length - 2 && times[j + 1] < t) {
          j++;
        }
        final t0 = times[j];
        final t1 = times[j + 1];
        final span = t1 - t0;
        final frac = span <= 1e-6 ? 0.0 : ((t - t0) / span).clamp(0.0, 1.0);
        resampled.add(radialResiduals[j] + (radialResiduals[j + 1] - radialResiduals[j]) * frac);
      }
    }
    final series = resampled.length >= 6 ? resampled : radialResiduals;

    // Oscilația de înaltă frecvență (tremor la desenare): diferența de ordinul 2 pe seria uniformă 40 Hz.
    final highFreq = <double>[];
    for (var i = 1; i < series.length - 1; i++) {
      final d2 = series[i] - 0.5 * (series[i - 1] + series[i + 1]);
      highFreq.add(d2);
    }
    final oscRms = highFreq.isEmpty ? 0.0 : math.sqrt(highFreq.map((e) => e * e).reduce((a, b) => a + b) / highFreq.length);
    final oscillationPct = oscRms * 100.0;

    // 4. Frecvența oscilațiilor radiale (treceri prin zero ale reziduului detrendat).
    final meanRes = series.reduce((a, b) => a + b) / series.length;
    var crossings = 0;
    var prevSign = 0;
    const deadband = 0.006; // 0.6% din rază — ignoră zgomotul de pixel
    for (final e in series) {
      final centered = e - meanRes;
      final sign = centered > deadband ? 1 : (centered < -deadband ? -1 : 0);
      if (sign != 0 && prevSign != 0 && sign != prevSign) crossings++;
      if (sign != 0) prevSign = sign;
    }
    final rawFreq = (crossings / 2.0) / durationSec;
    final tremorFreqHz = (oscillationPct >= 0.35 && rawFreq >= 2.0 && rawFreq <= 12.0) ? rawFreq : 0.0;

    // 5. Constanța vitezei de trasare (CV).
    final speeds = <double>[];
    for (var i = 1; i < samples.length; i++) {
      final dt = (samples[i].timeMs - samples[i - 1].timeMs) / 1000.0;
      if (dt < 0.008) continue;
      final dist = (samples[i].position - samples[i - 1].position).distance / maxRadius;
      speeds.add(dist / dt);
    }
    var speedCv = 0.0;
    if (speeds.length >= 5) {
      final meanV = speeds.reduce((a, b) => a + b) / speeds.length;
      if (meanV > 1e-4) {
        final varV = speeds.map((v) => (v - meanV) * (v - meanV)).reduce((a, b) => a + b) / speeds.length;
        speedCv = (math.sqrt(varV) / meanV).clamp(0.0, 2.5);
      }
    }

    // 6. Indice compozit 0–100: deviație radială + oscilație tremor + instabilitate ritm.
    final errPart = ((radialErrorPct - 2.0) / 16.0).clamp(0.0, 1.0);
    final oscPart = ((oscillationPct - 0.25) / 2.2).clamp(0.0, 1.0);
    final speedPart = ((speedCv - 0.30) / 1.1).clamp(0.0, 1.0);
    final rawScore = (0.45 * errPart + 0.40 * oscPart + 0.15 * speedPart) * 100.0;
    final tremorIndex = rawScore.round().clamp(0, 100);

    // Eșantionăm max 40 puncte pentru trace.
    final step = math.max(1, absErrors.length ~/ 40);
    final trace = [for (var i = 0; i < absErrors.length; i += step) double.parse(absErrors[i].toStringAsFixed(1))];

    return SpiralAnalysisResult(
      tremorIndex: tremorIndex,
      radialErrorPct: radialErrorPct,
      oscillationPct: oscillationPct,
      tremorFreqHz: tremorFreqHz,
      speedCv: speedCv,
      coveragePct: coveragePct,
      durationSec: durationSec,
      traceErrors: trace,
    );
  }
}
