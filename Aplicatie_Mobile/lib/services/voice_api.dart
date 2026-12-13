import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../core/backend.dart';
import '../l10n/messages.dart';
import '../data/wifi_finder.dart';

/// Rezultatul analizei vocale întors de serverul AI.
class VoiceAnalysisResult {
  const VoiceAnalysisResult({
    required this.voiceTremorIndex,
    required this.parkinsonProbability,
    required this.severity,
    required this.jitterPct,
    required this.shimmerPct,
    required this.hnrDb,
    required this.f0Hz,
    required this.durationSec,
    required this.model,
    this.vocalTremorHz = 0.0,
    this.cppDb = 0.0,
    this.f0TremorPct = 0.0,
    this.recordingQuality = 'good',
  });

  final int voiceTremorIndex;
  final double parkinsonProbability;
  final String severity;
  final double jitterPct;
  final double shimmerPct;
  final double hnrDb;
  final double f0Hz;
  final double durationSec;
  final String model;
  final double vocalTremorHz;
  final double cppDb;
  final double f0TremorPct;
  final String recordingQuality;

  factory VoiceAnalysisResult.fromJson(Map<String, dynamic> json) {
    final m = (json['metrics'] as Map<String, dynamic>?) ?? const {};
    return VoiceAnalysisResult(
      voiceTremorIndex: (json['voice_tremor_index'] as num).round().clamp(0, 100),
      parkinsonProbability: (json['parkinson_probability'] as num).toDouble(),
      severity: (json['severity'] as String?) ?? 'Normal',
      jitterPct: (m['jitter_pct'] as num?)?.toDouble() ?? 0.0,
      shimmerPct: (m['shimmer_pct'] as num?)?.toDouble() ?? 0.0,
      hnrDb: (m['hnr_db'] as num?)?.toDouble() ?? 0.0,
      f0Hz: (m['f0_hz'] as num?)?.toDouble() ?? 0.0,
      durationSec: (m['duration_sec'] as num?)?.toDouble() ?? 0.0,
      model: (json['model'] as String?) ?? 'unknown',
      vocalTremorHz: (m['vocal_tremor_hz'] as num?)?.toDouble() ?? 0.0,
      cppDb: (m['cpp_db'] as num?)?.toDouble() ?? 0.0,
      f0TremorPct: (m['f0_tremor_pct'] as num?)?.toDouble() ?? 0.0,
      recordingQuality: (m['recording_quality'] as String?) ?? 'good',
    );
  }

  Map<String, num> toMetrics() => {
    'jitter_pct': jitterPct,
    'shimmer_pct': shimmerPct,
    'hnr_db': hnrDb,
    'f0_hz': f0Hz,
    'duration_sec': durationSec,
    'prob': parkinsonProbability,
    'vocal_tremor_hz': vocalTremorHz,
    'cpp_db': cppDb,
    'f0_tremor_pct': f0TremorPct,
  };
}

class VoiceApiException implements Exception {
  const VoiceApiException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Client HTTP pentru serverul Python de analiză vocală (`voice_server/app.py`).
class VoiceApiClient {
  const VoiceApiClient();

  String _normalize(String baseUrl) => baseUrl.trim().replaceAll(RegExp(r'/+$'), '');

  Future<bool> checkHealth(String baseUrl) async {
    final url = _normalize(baseUrl);
    if (url.isEmpty) return false;
    try {
      final resp = await http.get(Uri.parse('$url/health')).timeout(const Duration(seconds: 4));
      if (resp.statusCode != 200) return false;
      final data = jsonDecode(resp.body) as Map<String, dynamic>;
      return data['status'] == 'ok';
    } catch (_) {
      return false;
    }
  }

  /// Portul pe care pornește serverul vocal (`voice_server/start_mac.sh`).
  static const port = 8000;

  /// Găsește serverul vocal: dacă este configurat un server cloud HTTPS (`VOICE_SERVER_URL`),
  /// îl folosește exclusiv pe acesta (fără scanare HTTP necriptată în rețeaua locală).
  /// Altfel (mod dezvoltare/demo local), verifică adresa salvată și apoi rețeaua Wi-Fi locală.
  Future<String?> findServer(String current) async {
    if (Backend.hasCloudVoiceServer) {
      return await checkHealth(Backend.voiceServerUrl) ? _normalize(Backend.voiceServerUrl) : null;
    }
    if (await checkHealth(current)) return _normalize(current);
    for (final own in await WifiFinder.localIPv4()) {
      final hosts = WifiFinder.scanHosts(own);
      for (var i = 0; i < hosts.length; i += 64) {
        final open = <String>[];
        await Future.wait([
          for (final h in hosts.skip(i).take(64))
            Socket.connect(h, port, timeout: const Duration(milliseconds: 400)).then((s) {
              s.destroy();
              open.add(h);
            }, onError: (_) {}),
        ]);
        for (final h in open) {
          final url = 'http://$h:$port';
          if (await checkHealth(url)) return url;
        }
      }
    }
    return null;
  }

  Future<VoiceAnalysisResult> analyzeWav(String baseUrl, String filePath) async {
    final url = _normalize(baseUrl);
    if (url.isEmpty) {
      throw VoiceApiException(tr('Analiza vocală nu este disponibilă momentan. Verifică conexiunea Wi-Fi și încearcă din nou.'));
    }
    if (!await File(filePath).exists()) {
      throw VoiceApiException(tr('Fișierul audio nu a fost găsit.'));
    }

    final req = http.MultipartRequest('POST', Uri.parse('$url/analyze-voice'));
    if (Backend.voiceApiKey.isNotEmpty) {
      req.headers['X-API-Key'] = Backend.voiceApiKey;
    }
    req.files.add(await http.MultipartFile.fromPath('file', filePath));

    late http.StreamedResponse streamed;
    late String body;
    try {
      streamed = await req.send().timeout(const Duration(seconds: 25));
      body = await streamed.stream.bytesToString().timeout(const Duration(seconds: 15));
    } catch (_) {
      throw VoiceApiException(tr('Analiza vocală nu este disponibilă momentan. Verifică conexiunea Wi-Fi și încearcă din nou.'));
    }

    if (streamed.statusCode != 200) {
      try {
        final err = jsonDecode(body) as Map<String, dynamic>;
        throw VoiceApiException((err['detail'] as String?) ?? tr('Eroare server ({0}).', [streamed.statusCode]));
      } catch (e) {
        if (e is VoiceApiException) rethrow;
        throw VoiceApiException(tr('Eroare server ({0}).', [streamed.statusCode]));
      }
    }

    try {
      final data = jsonDecode(body) as Map<String, dynamic>;
      return VoiceAnalysisResult.fromJson(data);
    } catch (_) {
      throw VoiceApiException(tr('Răspuns invalid de la serverul vocal. Încearcă din nou.'));
    }
  }
}
