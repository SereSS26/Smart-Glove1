import 'dart:math';

/// Versiunea scării 0–100. Două teste se compară doar dacă au aceeași versiune.
const voiceIndexVersion = 3;

/// Cât de puternic e indicele față de voci sănătoase înregistrate cu telefonul.
enum VoiceBand {
  usual,
  raised,
  high;

  static VoiceBand of(num index) => index <= 30 ? usual : (index <= 50 ? raised : high);
}

/// Din măsuri în puncte, la fel ca `voice_server/scoring.py` (scara e explicată în `EVALUATION.md`):
/// 10 e o voce sănătoasă obișnuită, 30 e marginea a 95 % dintre ele.
abstract final class VoiceScale {
  static double pitch(double swingPct) => _points(swingPct, const [0.2, 0.6, 1.5, 4, 8], log: true);
  static double loudness(double swingPct) => _points(swingPct, const [1.5, 5, 20, 40, 70], log: true);
  static double steadiness(double entropy) => _points(entropy, const [0.35, 0.48, 0.75, 0.9, 1], log: false);

  static int index({required double pitch, required double loudness, required double steadiness}) =>
      (0.5 * max(pitch, loudness) + 0.3 * min(pitch, loudness) + 0.2 * steadiness).round();

  /// Cea mai mică diferență mai mare decât cea dintre două înregistrări la rând ale aceleiași voci.
  static int noticeableChange(num baseline) => baseline.clamp(8, 30).round();

  static const _scores = [0.0, 10.0, 30.0, 70.0, 100.0];

  static double _points(double value, List<double> scale, {required bool log}) {
    double at(double v) => log ? _ln(max(v, 1e-3)) : v;
    final x = at(value);
    if (x <= at(scale.first)) return _scores.first;
    for (var i = 1; i < scale.length; i++) {
      final a = at(scale[i - 1]), b = at(scale[i]);
      if (x <= b) return _scores[i - 1] + (_scores[i] - _scores[i - 1]) * (x - a) / (b - a);
    }
    return _scores.last;
  }

  static double _ln(double v) => log(v);
}
