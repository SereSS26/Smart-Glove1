import 'on_device_voice.dart';
import 'voice_measures.dart';

/// Rezultatul unui test vocal, de la server sau calculat pe telefon. Ambele folosesc aceeași scară.
class VoiceAnalysis {
  const VoiceAnalysis({
    required this.index,
    required this.pitch,
    required this.loudness,
    required this.steadiness,
    required this.onPhone,
    this.tremorHz,
    this.issues = const [],
    this.measures = const {},
  });

  /// 0–100: cât tremură vocea față de voci sănătoase înregistrate cu telefonul. Nu e un diagnostic.
  final int index;

  /// Din ce se compune indicele, în puncte de la 0 la 100.
  final int pitch, loudness, steadiness;

  /// Ritmul tremorului, doar când există un tremor clar și regulat.
  final double? tremorHz;

  /// Ce a scăzut calitatea înregistrării: `noisy`, `too_loud`, `short`. Gol = calitate bună.
  final List<String> issues;

  /// Măsurile acustice, cu numele de la server (vezi `voice_server/README.md`).
  final Map<String, double> measures;

  /// Calculat pe telefon, fără server. Lipsesc jitter, shimmer și CPPS.
  final bool onPhone;

  VoiceBand get band => VoiceBand.of(index);

  factory VoiceAnalysis.fromServer(Map<String, dynamic> json) {
    if (json['index_version'] != voiceIndexVersion) throw FormatException('Indice vocal versiunea ${json['index_version']}');
    final parts = json['components'] as Map<String, dynamic>;
    return VoiceAnalysis(
      index: (json['index'] as num).round().clamp(0, 100),
      pitch: (parts['pitch'] as num).round(),
      loudness: (parts['loudness'] as num).round(),
      steadiness: (parts['steadiness'] as num).round(),
      tremorHz: (json['tremor_hz'] as num?)?.toDouble(),
      issues: [for (final issue in (json['quality'] as Map<String, dynamic>)['issues'] as List) '$issue'],
      measures: {
        for (final MapEntry(:key, :value) in (json['measures'] as Map<String, dynamic>).entries)
          if (value is num) key: value.toDouble(),
      },
      onPhone: false,
    );
  }

  factory VoiceAnalysis.fromPhone(PhoneVoiceMeasures m) {
    final pitch = VoiceScale.pitch(m.pitchSwing);
    final loudness = VoiceScale.loudness(m.loudnessSwing);
    final steadiness = VoiceScale.steadiness(m.entropy);
    final snr = m.snr;
    return VoiceAnalysis(
      index: VoiceScale.index(pitch: pitch, loudness: loudness, steadiness: steadiness),
      pitch: pitch.round(),
      loudness: loudness.round(),
      steadiness: steadiness.round(),
      tremorHz: m.pitchSwing >= 1.5 && m.pitchRegularity >= 0.6
          ? m.pitchRate
          : (m.loudnessSwing >= 10 && m.loudnessRegularity >= 0.6 ? m.loudnessRate : null),
      issues: [if (m.hnr < 12 || (snr != null && snr < 12)) 'noisy', if (m.clipping > 0.001) 'too_loud', if (m.seconds < 3) 'short'],
      measures: {
        'core_seconds': m.seconds,
        'f0_hz': m.f0,
        'f0_tremor_pct': m.pitchSwing,
        'f0_tremor_hz': m.pitchRate,
        'amp_tremor_pct': m.loudnessSwing,
        'amp_tremor_hz': m.loudnessRate,
        'ppe': m.entropy,
        'hnr_db': m.hnr,
        'snr_db': ?snr,
      },
      onPhone: true,
    );
  }

  /// Ce se salvează lângă rezultat, pentru istoric și pentru medic.
  Map<String, num> toMetrics() => {
    'index_version': voiceIndexVersion,
    'on_phone': onPhone ? 1 : 0,
    'pitch_points': pitch,
    'loudness_points': loudness,
    'steadiness_points': steadiness,
    'tremor_hz': ?tremorHz,
    'quality_ok': issues.isEmpty ? 1 : 0,
    for (final key in _saved)
      if (measures[key] case final value?) key: double.parse(value.toStringAsFixed(3)),
  };

  static const _saved = [
    'core_seconds',
    'f0_hz',
    'f0_tremor_pct',
    'f0_tremor_hz',
    'amp_tremor_pct',
    'amp_tremor_hz',
    'ppe',
    'jitter_pct',
    'shimmer_pct',
    'hnr_db',
    'cpps_db',
    'snr_db',
  ];

  /// Rezultatele mai vechi foloseau altă scară, deci nu se compară cu cele de acum.
  static bool isComparable(Map<String, num> metrics) => metrics['index_version'] == voiceIndexVersion;
}

/// Testul de acum față de nivelul obișnuit al aceleiași persoane.
class VoiceComparison {
  const VoiceComparison._(this.usual, this.difference, this.tests);

  /// De la câte teste anterioare se poate vorbi de un nivel obișnuit.
  static const minTests = 3;

  /// Mediana testelor anterioare.
  final int usual;

  /// Pozitiv = vocea tremură mai mult decât de obicei.
  final int difference;
  final int tests;

  /// Mai mare decât diferența obișnuită dintre două înregistrări la rând.
  bool get noticeable => difference.abs() > VoiceScale.noticeableChange(usual);

  /// null cât timp sunt prea puține teste. [previous]: indicii comparabili, fără cel de acum.
  static VoiceComparison? of(int index, List<double> previous) {
    if (previous.length < minTests) return null;
    final sorted = [...previous]..sort();
    final middle = sorted.length ~/ 2;
    final usual = (sorted.length.isOdd ? sorted[middle] : (sorted[middle - 1] + sorted[middle]) / 2).round();
    return VoiceComparison._(usual, index - usual, previous.length);
  }
}
