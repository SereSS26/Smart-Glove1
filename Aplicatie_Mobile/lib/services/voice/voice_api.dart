import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'voice_analysis.dart';

/// Serverul nu a putut analiza. [code] e cel de la server (vezi `voice_server/README.md`) sau `offline`.
class VoiceApiException implements Exception {
  const VoiceApiException(this.code);
  final String code;

  static const _recordingCodes = {
    'empty',
    'corrupt',
    'too_short',
    'too_long',
    'silence',
    'no_voice',
    'voice_too_short',
    'not_sustained',
    'clipped',
    'noisy',
  };

  /// Înregistrarea trebuie refăcută. Altfel problema e la server, iar telefonul poate analiza singur.
  bool get isRecordingProblem => _recordingCodes.contains(code);

  @override
  String toString() => 'VoiceApiException($code)';
}

/// Adresa serverului vocal din configurarea aplicației. Acceptă doar HTTPS; la dezvoltare și
/// adrese locale (calculatorul programatorului). Orice altceva înseamnă „fără server”.
Uri? voiceServerUri(String raw, {required bool debug}) {
  final uri = Uri.tryParse(raw.trim());
  if (uri == null || uri.host.isEmpty) return null;
  final local = RegExp(r'^(localhost|127\.|10\.|192\.168\.|172\.(1[6-9]|2\d|3[01])\.)').hasMatch(uri.host);
  if (!uri.isScheme('https') && !(debug && local && uri.isScheme('http'))) return null;
  return uri.replace(path: uri.path.replaceAll(RegExp(r'/+$'), ''));
}

/// Clientul serverului de analiză vocală (`voice_server/app.py`).
class VoiceApi {
  VoiceApi({required this.server, required this.accessToken, http.Client? client}) : _client = client ?? http.Client();

  final Uri server;

  /// Tokenul contului; cu `refresh` se cere unul nou, după ce serverul l-a refuzat pe cel vechi.
  final Future<String?> Function({bool refresh}) accessToken;
  final http.Client _client;

  /// Un server gratuit adormit pornește în aproximativ un minut.
  static const coldStart = Duration(seconds: 60);

  Uri _at(String path) => server.replace(path: '${server.path}/$path');

  /// Trezește serverul și spune dacă e pregătit. Reîncearcă până la [patience].
  Future<bool> wake({Duration patience = coldStart}) async {
    final clock = Stopwatch()..start();
    for (var pause = const Duration(seconds: 1); ; pause *= 2) {
      final left = patience - clock.elapsed;
      if (left <= Duration.zero) return false;
      try {
        final reply = await _client.get(_at('health')).timeout(left);
        if (reply.statusCode == 200) return (jsonDecode(reply.body) as Map)['status'] == 'ok';
        if (reply.statusCode < 500) return false;
      } catch (_) {
        // Fără internet sau server în curs de pornire: se mai încearcă.
      }
      if (clock.elapsed + pause >= patience) return false;
      await Future<void>.delayed(pause);
    }
  }

  Future<VoiceAnalysis> analyze(Uint8List wav, {Duration patience = coldStart}) async {
    final clock = Stopwatch()..start();
    var refreshed = false;
    for (var pause = const Duration(seconds: 1); ; pause *= 2) {
      final token = await accessToken(refresh: refreshed);
      if (token == null) throw const VoiceApiException('sign_in_required');
      final http.Response reply;
      try {
        final request = http.MultipartRequest('POST', _at('analyze-voice'))
          ..headers['Authorization'] = 'Bearer $token'
          ..files.add(http.MultipartFile.fromBytes('file', wav, filename: 'voice.wav'));
        final left = patience - clock.elapsed;
        reply = await _client.send(request).then(http.Response.fromStream).timeout(left > Duration.zero ? left : Duration.zero);
      } catch (_) {
        throw const VoiceApiException('offline');
      }
      if (reply.statusCode == 200) {
        try {
          return VoiceAnalysis.fromServer(jsonDecode(reply.body) as Map<String, dynamic>);
        } catch (_) {
          throw const VoiceApiException('server_error'); // Altă versiune de server sau un răspuns străin.
        }
      }
      if (reply.statusCode == 401 && !refreshed) {
        refreshed = true;
        continue;
      }
      // 502–504: serverul încă pornește. 503 cu cod e un răspuns al lui: e plin, se mai încearcă o dată.
      final retry = reply.statusCode >= 502 && reply.statusCode <= 504 && clock.elapsed + pause < patience;
      if (!retry) throw VoiceApiException(_code(reply));
      await Future<void>.delayed(pause);
    }
  }

  static String _code(http.Response reply) {
    try {
      return (jsonDecode(reply.body) as Map<String, dynamic>)['code'] as String;
    } catch (_) {
      return 'server_error';
    }
  }

  void close() => _client.close();
}
