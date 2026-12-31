import 'dart:math';
import 'dart:typed_data';

import 'voice_measures.dart';

/// O înregistrare care nu se poate măsura cinstit. [code] e același ca la server.
class VoiceRefused implements Exception {
  const VoiceRefused(this.code);
  final String code;

  @override
  String toString() => 'VoiceRefused($code)';
}

/// Ce se poate măsura direct pe telefon, fără internet.
class PhoneVoiceMeasures {
  const PhoneVoiceMeasures({
    required this.seconds,
    required this.f0,
    required this.pitchSwing,
    required this.pitchRate,
    required this.pitchRegularity,
    required this.loudnessSwing,
    required this.loudnessRate,
    required this.loudnessRegularity,
    required this.entropy,
    required this.hnr,
    required this.voiced,
    required this.movement,
    required this.clipping,
    required this.snr,
  });

  final double seconds, f0;
  final double pitchSwing, pitchRate, pitchRegularity;
  final double loudnessSwing, loudnessRate, loudnessRegularity;
  final double entropy, hnr, voiced, movement, clipping;
  final double? snr;
}

/// Varianta de pe telefon a analizei din `voice_server/features.py`: aceiași pași și aceleași limite.
/// Lipsesc măsurile clinice (jitter, shimmer, CPPS), care cer Praat și nu intră în indice.
///
/// [x] e sunet mono, 16 kHz, între −1 și 1. Durează sub o secundă pe un telefon obișnuit, deci se
/// rulează în `compute`.
PhoneVoiceMeasures measureVoice(Float64List x) {
  if (x.length < sampleRate) throw const VoiceRefused('too_short');
  if (x.length > 15 * sampleRate) throw const VoiceRefused('too_long');
  final mean = x.reduce((a, b) => a + b) / x.length;
  final raw = Float64List.fromList([for (final v in x) v - mean]);
  if (_peak(raw, 0, raw.length) < 0.003) throw const VoiceRefused('silence');
  final hp = _highPass(raw);

  // Prima trecere caută orice voce; a doua caută doar în jurul tonului acestei persoane,
  // ca să nu confunde octavele la voci joase sau înalte.
  final first = _Pitch.track(hp, floor: 60, ceiling: 500);
  final all = [
    for (final f in first.f0)
      if (f > 0) f,
  ]..sort();
  if (all.length < 0.3 * _contourHz) throw const VoiceRefused('no_voice');
  final floor = max(50.0, 0.75 * _percentile(all, 25));
  final ceiling = max(min(600.0, 1.5 * _percentile(all, 75)), 1.6 * floor);
  final track = _Pitch.track(hp, floor: floor, ceiling: ceiling);
  final f0 = track.f0;

  final joined = [for (final f in f0) f > 0];
  for (final (a, b) in _runs([for (final v in joined) !v])) {
    if (a > 0 && b < f0.length && b - a <= 0.15 * _contourHz) joined.fillRange(a, b, true); // o întrerupere scurtă
  }
  final runs = _runs(joined);
  if (runs.isEmpty) throw const VoiceRefused('no_voice');
  final (a, b) = runs.reduce((p, q) => q.$2 - q.$1 > p.$2 - p.$1 ? q : p);

  // Începutul și sfârșitul oricărei voci sunt instabile.
  const edge = _contourHz ~/ 5;
  final from = a + edge, to = b - edge;
  final seconds = (to - from) / _contourHz;
  if (seconds < _minSeconds) {
    final spans = _runs([for (final f in f0) f > 0]).where((r) => r.$2 - r.$1 >= 0.1 * _contourHz).length;
    final enough = f0.where((f) => f > 0).length >= _minSeconds * _contourHz;
    throw VoiceRefused(enough && spans >= 3 ? 'not_sustained' : 'voice_too_short');
  }
  final core = f0.sublist(from, to);
  final start = (track.time(from) * sampleRate).toInt(), end = (track.time(to - 1) * sampleRate).toInt();
  final voiced = core.where((f) => f > 0).length / core.length;
  final movement = _movement(Float64List.sublistView(hp, start, end));
  if (voiced < 0.85 || movement > 7.5) throw const VoiceRefused('not_sustained');
  final clipping = _clipping(Float64List.sublistView(raw, start, end));
  if (clipping > 0.01) throw const VoiceRefused('clipped');

  final (semitones, median) = _semitones(core);
  final pitch = _tremor([for (final s in semitones) (pow(2, s / 12) - 1) * 100]);
  final loudness = _tremor(_loudness(Float64List.sublistView(hp, start, end), median));

  final strengths = [
    for (var i = from; i < to; i++)
      if (f0[i] > 0) track.strength[i],
  ]..sort();
  final r = _percentile(strengths, 50).clamp(1e-6, 1 - 1e-6);
  final hnr = 10 * log(r / (1 - r)) / ln10;
  // Mai strict decât la server, care are și o a doua verificare (CPPS).
  if (hnr < 7.5) throw const VoiceRefused('noisy');

  return PhoneVoiceMeasures(
    seconds: seconds,
    f0: median,
    pitchSwing: pitch.swing,
    pitchRate: pitch.rate,
    pitchRegularity: pitch.regularity,
    loudnessSwing: loudness.swing,
    loudnessRate: loudness.rate,
    loudnessRegularity: loudness.regularity,
    entropy: _entropy(semitones),
    hnr: hnr,
    voiced: voiced,
    movement: movement,
    clipping: clipping,
    snr: _signalToNoise(
      hp,
      voiceFrom: track.time(from),
      voiceTo: track.time(to - 1),
      quietBefore: track.time(a),
      quietAfter: track.time(b - 1),
    ),
  );
}

const sampleRate = 16000;
const _contourHz = 100;
const _hop = sampleRate ~/ _contourHz;
const _minSeconds = 2.0;

double _peak(Float64List x, int from, int to) {
  var peak = 0.0;
  for (var i = from; i < to; i++) {
    peak = max(peak, x[i].abs());
  }
  return peak;
}

double _percentile(List<double> sorted, double p) {
  final at = (sorted.length - 1) * p / 100;
  final low = at.floor(), high = at.ceil();
  return sorted[low] + (sorted[high] - sorted[low]) * (at - low);
}

List<(int, int)> _runs(List<bool> mask) {
  final out = <(int, int)>[];
  int? start;
  for (var i = 0; i <= mask.length; i++) {
    final on = i < mask.length && mask[i];
    if (on) {
      start ??= i;
    } else if (start != null) {
      out.add((start, i));
      start = null;
    }
  }
  return out;
}

/// Filtru trece-sus la 55 Hz, dus-întors: scoate huruitul fără să miște semnalul în timp.
Float64List _highPass(Float64List x) {
  final k = tan(pi * 55 / sampleRate);
  final norm = 1 / (1 + sqrt2 * k + k * k);
  final a1 = 2 * (k * k - 1) * norm, a2 = (1 - sqrt2 * k + k * k) * norm;
  void pass(Float64List y) {
    var x1 = y[0], x2 = y[0], y1 = 0.0, y2 = 0.0;
    for (var i = 0; i < y.length; i++) {
      final v = y[i];
      final out = norm * (v - 2 * x1 + x2) - a1 * y1 - a2 * y2;
      x2 = x1;
      x1 = v;
      y2 = y1;
      y1 = out;
      y[i] = out;
    }
  }

  final y = Float64List.fromList(x);
  pass(y);
  final back = Float64List.fromList(y.reversed.toList());
  pass(back);
  return Float64List.fromList(back.reversed.toList());
}

/// Transformata Fourier rapidă, pentru lungimi puteri ale lui 2.
class _Fft {
  _Fft(this.size) : _cos = Float64List(size ~/ 2), _sin = Float64List(size ~/ 2), _swap = Int32List(size) {
    for (var i = 0; i < size ~/ 2; i++) {
      _cos[i] = cos(2 * pi * i / size);
      _sin[i] = sin(2 * pi * i / size);
    }
    for (var i = 1, j = 0; i < size; i++) {
      var bit = size >> 1;
      for (; j & bit != 0; bit >>= 1) {
        j ^= bit;
      }
      j ^= bit;
      _swap[i] = j;
    }
  }

  final int size;
  final Float64List _cos, _sin;
  final Int32List _swap;

  void run(Float64List re, Float64List im) {
    for (var i = 1; i < size; i++) {
      final j = _swap[i];
      if (i < j) {
        final r = re[i], m = im[i];
        re[i] = re[j];
        im[i] = im[j];
        re[j] = r;
        im[j] = m;
      }
    }
    for (var half = 1; half < size; half <<= 1) {
      final step = size ~/ (2 * half);
      for (var block = 0; block < size; block += 2 * half) {
        for (var k = 0; k < half; k++) {
          final c = _cos[k * step], s = _sin[k * step];
          final p = block + k, q = p + half;
          final tr = re[q] * c + im[q] * s, ti = im[q] * c - re[q] * s;
          re[q] = re[p] - tr;
          im[q] = im[p] - ti;
          re[p] += tr;
          im[p] += ti;
        }
      }
    }
  }
}

/// Urmărirea tonului prin autocorelație (Boersma, 1993), ca „To Pitch (ac)” din Praat.
class _Pitch {
  _Pitch(this.f0, this.strength, this._t0);

  final Float64List f0;
  final Float64List strength;
  final double _t0;

  double time(int frame) => _t0 + frame / _contourHz;

  static const _voicing = 0.45, _silence = 0.03, _octaveCost = 0.01, _octaveJump = 0.35, _voicedUnvoiced = 0.14;

  static _Pitch track(Float64List x, {required double floor, required double ceiling}) {
    final period = (sampleRate / floor).floor();
    final half = (3 * sampleRate / floor).floor() ~/ 2 - 1;
    final size = 2 * half;
    final minLag = max(2, (sampleRate / ceiling).floor());
    final maxLag = size ~/ 3 + 2;
    final duration = x.length / sampleRate;
    final frames = ((duration - 3 / floor) * _contourHz).floor() + 1;
    final t0 = duration / 2 - frames / _contourHz / 2 + 0.5 / _contourHz;

    var n = 1;
    while (n < 1.5 * size) {
      n *= 2;
    }
    final fft = _Fft(n);
    final re = Float64List(n), im = Float64List(n);
    void correlate() {
      fft.run(re, im);
      for (var i = 0; i < n; i++) {
        re[i] = re[i] * re[i] + im[i] * im[i];
        im[i] = 0;
      }
      fft.run(re, im); // Spectrul de putere e par, deci transformata directă și cea inversă coincid.
    }

    final window = Float64List(size);
    for (var i = 0; i < size; i++) {
      window[i] = 0.5 - 0.5 * cos((i + 1) * 2 * pi / (size + 1));
      re[i] = window[i];
    }
    correlate();
    final windowR = Float64List.fromList([for (var i = 0; i <= half; i++) re[i] / re[0]]);

    final globalPeak = _peak(x, 0, x.length);
    final r = Float64List(half + 1);
    final candidates = <List<(double, double)>>[];
    final loud = Float64List(frames);
    for (var frame = 0; frame < frames; frame++) {
      final left = ((t0 + frame / _contourHz) * sampleRate - 0.5).floor();
      final right = left + 1;
      var mean = 0.0;
      for (var i = max(0, right - period); i <= min(x.length - 1, left + period); i++) {
        mean += x[i];
      }
      mean /= 2 * period;
      re.fillRange(0, n, 0);
      im.fillRange(0, n, 0);
      for (var j = 0; j < size; j++) {
        final i = right - half + j;
        if (i >= 0 && i < x.length) re[j] = (x[i] - mean) * window[j];
      }
      loud[frame] = min(1, _peak(re, max(0, half - period ~/ 2 - 1), min(size, half + period ~/ 2 + 1)) / globalPeak);
      correlate();
      final found = <(double, double)>[(0, 0)];
      candidates.add(found);
      if (re[0] <= 0) continue;
      r[0] = 1;
      for (var i = 1; i <= half; i++) {
        r[i] = re[i] / (re[0] * windowR[i]);
      }
      for (var i = max(2, minLag - 1); i < maxLag && i < half; i++) {
        if (r[i] > 0.5 * _voicing && r[i] > r[i - 1] && r[i] >= r[i + 1]) {
          final (lag, value) = _refine(r, i);
          found.add((sampleRate / lag, value > 1 ? 1 / value : value));
        }
      }
      if (found.length > 15) {
        double local((double, double) c) => c.$2 - _octaveCost * _log2(floor / c.$1);
        found.replaceRange(1, found.length, (found.sublist(1)..sort((p, q) => local(q).compareTo(local(p)))).take(14));
      }
    }
    return _path(candidates, loud, ceiling, t0);
  }

  /// Vârful adevărat al autocorelației, între eșantioane: interpolare sinc cu fereastră, apoi parabolă.
  static (double, double) _refine(Float64List r, int i) {
    double at(double lag) {
      const depth = 24;
      final base = lag.floor();
      final frac = lag - base;
      if (frac < 1e-9) return r[base.abs()];
      var sum = 0.0;
      for (var k = base - depth + 1; k <= base + depth; k++) {
        final m = k.abs();
        if (m >= r.length) continue;
        final d = lag - k;
        sum += r[m] * sin(pi * d) / (pi * d) * (0.5 + 0.5 * cos(pi * d / depth));
      }
      return sum;
    }

    var x = i + 0.5 * (r[i + 1] - r[i - 1]) / (2 * r[i] - r[i - 1] - r[i + 1]);
    for (var h = 0.25; h > 0.02; h /= 4) {
      final a = at(x - h), b = at(x), c = at(x + h);
      final curve = 2 * b - a - c;
      if (curve <= 0) break;
      x += (0.5 * h * (c - a) / curve).clamp(-h, h);
    }
    return (x, at(x));
  }

  static double _log2(double v) => log(v) / ln2;

  /// Drumul cel mai probabil prin candidați: schimbările de octavă și întreruperile costă.
  static _Pitch _path(List<List<(double, double)>> frames, Float64List loud, double ceiling, double t0) {
    final n = frames.length;
    bool isVoiced(double f) => f > 0 && f < ceiling;
    final back = <Int32List>[];
    var previous = Float64List(0);
    for (var i = 0; i < n; i++) {
      final unvoiced = _voicing + max(0, 2 - loud[i] / (_silence / (1 + _voicing)));
      final now = Float64List(frames[i].length);
      final from = Int32List(frames[i].length);
      for (var c = 0; c < now.length; c++) {
        final (f, s) = frames[i][c];
        final own = isVoiced(f) ? s - _octaveCost * _log2(ceiling / f) : unvoiced;
        if (i == 0) {
          now[c] = own;
          continue;
        }
        var best = double.negativeInfinity;
        for (var p = 0; p < previous.length; p++) {
          final g = frames[i - 1][p].$1;
          final cost = isVoiced(f) != isVoiced(g) ? _voicedUnvoiced : (isVoiced(f) ? _octaveJump * _log2(g / f).abs() : 0.0);
          if (previous[p] - cost > best) {
            best = previous[p] - cost;
            from[c] = p;
          }
        }
        now[c] = best + own;
      }
      back.add(from);
      previous = now;
    }
    final f0 = Float64List(n), strength = Float64List(n);
    var at = 0;
    for (var c = 1; c < previous.length; c++) {
      if (previous[c] > previous[at]) at = c;
    }
    for (var i = n - 1; i >= 0; i--) {
      final (f, s) = frames[i][at];
      if (isVoiced(f)) {
        f0[i] = f;
        strength[i] = s;
      }
      at = back[i][at];
    }
    return _Pitch(f0, strength, t0);
  }
}

/// Medie glisantă. La margini repetă ultima valoare ([nearest]) sau oglindește semnalul.
Float64List _smooth(List<double> x, int size, {required bool nearest}) {
  final n = x.length, half = size ~/ 2;
  int index(int i) {
    if (nearest) return i.clamp(0, n - 1);
    final m = i % (2 * n);
    return m < n ? m : 2 * n - 1 - m;
  }

  final out = Float64List(n);
  var sum = 0.0;
  for (var i = -half; i <= half; i++) {
    sum += x[index(i)];
  }
  for (var i = 0; i < n; i++) {
    out[i] = sum / size;
    sum += x[index(i + half + 1)] - x[index(i - half)];
  }
  return out;
}

Float64List _interpolate(List<double> x, List<bool> known) {
  final out = Float64List.fromList(x);
  int? last;
  for (var i = 0; i < x.length; i++) {
    if (!known[i]) continue;
    final from = last;
    for (var j = (from ?? -1) + 1; j < i; j++) {
      out[j] = from == null ? x[i] : x[from] + (x[i] - x[from]) * (j - from) / (i - from);
    }
    last = i;
  }
  for (var j = last! + 1; j < x.length; j++) {
    out[j] = x[last];
  }
  return out;
}

/// Tonul în semitonuri în jurul medianei, fără salturi de octavă și întreruperi.
(Float64List, double) _semitones(Float64List f0) {
  final voiced = [for (final f in f0) f > 0];
  final median = _percentile(
    [
      for (final f in f0)
        if (f > 0) f,
    ]..sort(),
    50,
  );
  final st = _interpolate([for (final f in f0) f > 0 ? 12 * log(f / median) / ln2 : 0], voiced);
  final good = List<bool>.filled(st.length, false);
  for (var i = 0; i < st.length; i++) {
    if (!voiced[i]) continue;
    final around = [for (var j = i - 50; j <= i + 50; j++) st[j.clamp(0, st.length - 1)]]..sort();
    // La jumătate de octavă de mediana unei secunde nu e tremor, ci o greșeală de urmărire.
    good[i] = (st[i] - around[50]).abs() <= 5;
  }
  if (good.where((g) => g).length < _contourHz / 2) throw const VoiceRefused('not_sustained');
  final clean = _interpolate(st, good);
  final center = _percentile(clean.toList()..sort(), 50);
  return (clean, median * pow(2, center / 12));
}

/// Cât oscilează un contur între 3 și 8 Hz (vârf, în % din medie), cu ce viteză și cât de regulat.
/// Zgomotul văzut la 12–20 Hz, unde vocile nu tremură, se scade.
({double swing, double rate, double regularity}) _tremor(List<double> contour) {
  const fftSize = 1024;
  final size = min(contour.length, 256);
  final window = Float64List.fromList([for (var i = 0; i < size; i++) 0.5 - 0.5 * cos(2 * pi * i / (size - 1))]);
  final fft = _Fft(fftSize);
  final power = Float64List(fftSize ~/ 2 + 1);
  var pieces = 0;
  for (var start = 0; start + size <= contour.length; start += max(1, size ~/ 2)) {
    // Fără tendința lentă (o dreaptă).
    var sy = 0.0, sty = 0.0;
    const mid = 0.5;
    for (var i = 0; i < size; i++) {
      sy += contour[start + i];
      sty += (i - (size - 1) * mid) * contour[start + i];
    }
    final slope = sty / (size * (size * size - 1) / 12);
    final re = Float64List(fftSize), im = Float64List(fftSize);
    for (var i = 0; i < size; i++) {
      re[i] = (contour[start + i] - sy / size - slope * (i - (size - 1) * mid)) * window[i];
    }
    fft.run(re, im);
    for (var i = 0; i < power.length; i++) {
      power[i] += re[i] * re[i] + im[i] * im[i];
    }
    pieces++;
  }
  const df = _contourHz / fftSize;
  final gain = 2 / pieces / (_contourHz * window.fold(0.0, (s, w) => s + w * w));
  final psd = [for (final p in power) p * gain];
  final noise = _percentile(
    [
      for (var i = 0; i < psd.length; i++)
        if (i * df >= 12 && i * df <= 20) psd[i],
    ]..sort(),
    50,
  );
  var energy = 0.0, peak = 0;
  for (var i = 0; i < psd.length; i++) {
    psd[i] -= noise;
    if (i * df < 3 || i * df > 8) continue;
    energy += psd[i];
    if (peak == 0 || psd[i] > psd[peak]) peak = i;
  }
  if (energy <= 0) return (swing: 0, rate: 0, regularity: 0);
  final reach = max(0.8, 2 * _contourHz / size);
  var near = 0.0;
  for (var i = 0; i < psd.length; i++) {
    if (((i - peak) * df).abs() <= reach) near += psd[i];
  }
  return (swing: sqrt(2 * energy * df), rate: peak * df, regularity: min(near / energy, 1));
}

/// Tăria vocii în % față de tendința ei lentă. Fereastra cuprinde cel puțin 2,5 vibrații ale vocii.
List<double> _loudness(Float64List x, double f0) {
  final size = (max(0.032, 2.5 / f0) * sampleRate).toInt();
  final window = [for (var i = 0; i < size; i++) 0.5 - 0.5 * cos(2 * pi * i / (size - 1))];
  final total = window.reduce((a, b) => a + b);
  final envelope = <double>[];
  for (var at = 0; at < x.length; at += _hop) {
    var sum = 0.0;
    final first = at + (size - 1) ~/ 2;
    for (var k = 0; k < size; k++) {
      final i = first - k;
      if (i >= 0 && i < x.length) sum += window[k] * x[i] * x[i];
    }
    envelope.add(sqrt(max(sum / total, 1e-14)));
  }
  final inner = envelope.sublist(4, envelope.length - 4);
  final trend = _smooth(inner, _contourHz + 1, nearest: true);
  return [for (var i = 0; i < inner.length; i++) (inner[i] / max(trend[i], 1e-9) - 1) * 100];
}

/// Cât se schimbă coloritul sunetului în 250 ms. La vorbire mult, la o vocală ținută puțin.
double _movement(Float64List x) {
  const size = 512, bands = 26, coefficients = 12;
  final fft = _Fft(size);
  final window = Float64List.fromList([for (var i = 0; i < size; i++) 0.5 - 0.5 * cos(2 * pi * i / (size - 1))]);
  final top = 2595 * log(1 + 4000 / 700) / ln10;
  final edges = [for (var i = 0; i < bands + 2; i++) 700 * (pow(10, top * i / (bands + 1) / 2595) - 1)];
  final bank = [
    for (var b = 0; b < bands; b++)
      Float64List.fromList([
        for (var i = 0; i <= size ~/ 2; i++)
          max(
            0,
            min(
              (i * sampleRate / size - edges[b]) / (edges[b + 1] - edges[b]),
              (edges[b + 2] - i * sampleRate / size) / (edges[b + 2] - edges[b + 1]),
            ),
          ),
      ]),
  ];
  final frames = (x.length - size) ~/ _hop + 1;
  final colour = [for (var c = 0; c < coefficients; c++) Float64List(frames)];
  final re = Float64List(size), im = Float64List(size), mel = Float64List(bands);
  for (var frame = 0; frame < frames; frame++) {
    for (var i = 0; i < size; i++) {
      re[i] = x[frame * _hop + i] * window[i];
      im[i] = 0;
    }
    fft.run(re, im);
    for (var b = 0; b < bands; b++) {
      var sum = 0.0;
      for (var i = 0; i <= size ~/ 2; i++) {
        if (bank[b][i] > 0) sum += bank[b][i] * (re[i] * re[i] + im[i] * im[i]);
      }
      mel[b] = 10 * log(sum + 1e-12) / ln10;
    }
    for (var c = 0; c < coefficients; c++) {
      var sum = 0.0;
      for (var b = 0; b < bands; b++) {
        sum += mel[b] * cos(pi * (c + 1) * (2 * b + 1) / (2 * bands));
      }
      colour[c][frame] = sum * sqrt(2 / bands);
    }
  }
  final smooth = [for (final c in colour) _smooth(c, 7, nearest: false)];
  const lag = _contourHz ~/ 4;
  final steps = <double>[
    for (var i = lag; i < frames; i++) sqrt(smooth.fold(0.0, (s, c) => s + (c[i] - c[i - lag]) * (c[i] - c[i - lag])) / coefficients),
  ]..sort();
  return _percentile(steps, 50);
}

/// Cât de imprevizibil variază tonul: entropia abaterilor față de tendința lui, între 0 și 1.
double _entropy(Float64List semitones) {
  final trend = _smooth(semitones, _contourHz ~/ 2 + 1, nearest: false);
  const bins = 30;
  final histogram = List.filled(bins, 0);
  var total = 0;
  for (var i = 0; i < semitones.length; i++) {
    final v = semitones[i] - trend[i];
    if (v < -1.5 || v > 1.5) continue;
    histogram[min(bins - 1, ((v + 1.5) / 3 * bins).floor())]++;
    total++;
  }
  var sum = 0.0;
  for (final count in histogram) {
    if (count > 0) sum -= count / total * log(count / total);
  }
  return sum / log(bins);
}

/// Partea din eșantioane lipite de nivelul maxim sau de un vârf retezat mai devreme.
double _clipping(Float64List x) {
  final peak = _peak(x, 0, x.length);
  if (peak <= 0) return 0;
  var full = 0, flat = 0;
  for (var i = 0; i < x.length; i++) {
    if (x[i].abs() >= 0.985) full++;
    if (i > 0 && x[i].abs() > 0.9 * peak && (x[i] - x[i - 1]).abs() < 1e-4 * peak) flat++;
  }
  return max(full, flat) / x.length;
}

/// Vocea față de zgomotul camerei dinainte și de după ea, în dB; null dacă nu există destulă liniște.
double? _signalToNoise(
  Float64List x, {
  required double voiceFrom,
  required double voiceTo,
  required double quietBefore,
  required double quietAfter,
}) {
  const frame = sampleRate ~/ 50;
  final inside = <double>[], outside = <double>[];
  for (var i = 0; (i + 1) * frame <= x.length; i++) {
    var sum = 0.0;
    for (var j = i * frame; j < (i + 1) * frame; j++) {
      sum += x[j] * x[j];
    }
    final level = 10 * log(sum / frame + 1e-12) / ln10;
    final at = (i + 0.5) / 50;
    if (at >= voiceFrom && at <= voiceTo) inside.add(level);
    if (at < quietBefore - 0.1 || at > quietAfter + 0.15) outside.add(level);
  }
  if (outside.length < 15 || inside.isEmpty) return null;
  return _percentile(inside..sort(), 50) - _percentile(outside..sort(), 50);
}

/// Indicele de pe telefon, pe aceeași scară ca al serverului.
int phoneVoiceIndex(PhoneVoiceMeasures m) => VoiceScale.index(
  pitch: VoiceScale.pitch(m.pitchSwing),
  loudness: VoiceScale.loudness(m.loudnessSwing),
  steadiness: VoiceScale.steadiness(m.entropy),
);
