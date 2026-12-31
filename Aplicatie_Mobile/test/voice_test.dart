import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:manusa_app/services/voice/on_device_voice.dart';
import 'package:manusa_app/services/voice/voice_analysis.dart';
import 'package:manusa_app/services/voice/voice_api.dart';
import 'package:manusa_app/services/voice/voice_measures.dart';
import 'package:manusa_app/services/voice/voice_recorder.dart';
import 'package:manusa_app/state/voice_providers.dart' show checkVoice;

/// Un „Aaaa” sintetic, ca în `voice_server/test_api.py`: armonicele lui /a/, jumătate de secundă de liniște la
/// capete și, la cerere, tremor al tonului ([pitch]) sau al tăriei ([loudness]), de [rate] ori pe secundă.
Float64List vowel({
  double seconds = 5,
  double f0 = 140,
  double pitch = 0,
  double loudness = 0,
  double rate = 5,
  double noise = 0.002,
  double gain = 0.5,
}) {
  final random = Random(1);
  final n = (seconds * sampleRate).toInt();
  final formants = [(730, 90, 1.0), (1090, 110, 0.6), (2440, 160, 0.25)];
  final gains = [
    for (var k = 1; k < 3800 / f0; k++) formants.fold(0.0, (s, f) => s + f.$3 / (1 + pow((k * f0 - f.$1) / f.$2, 2))) / sqrt(k),
  ];
  final voice = Float64List(n);
  var phase = 0.0, peak = 0.0, drift = 0.0;
  for (var i = 0; i < n; i++) {
    final t = i / sampleRate, swing = sin(2 * pi * rate * t);
    drift = drift * 0.9998 + (random.nextDouble() - 0.5) * 0.0002;
    phase += 2 * pi * f0 * (1 + pitch * swing + drift) / sampleRate;
    var v = 0.0;
    for (var k = 0; k < gains.length; k++) {
      v += gains[k] * sin((k + 1) * phase);
    }
    voice[i] = v * (1 + loudness * swing) * min(1, min(t, seconds - t) / 0.05);
    peak = max(peak, voice[i].abs());
  }
  const room = sampleRate ~/ 2;
  final out = Float64List(n + 2 * room);
  for (var i = 0; i < out.length; i++) {
    final inside = i >= room && i < room + n;
    out[i] = (inside ? voice[i - room] / peak * gain : 0) + noise * _normal(random);
  }
  return out;
}

double _normal(Random r) => sqrt(-2 * log(1 - r.nextDouble())) * cos(2 * pi * r.nextDouble());

Float64List _map(Float64List x, double Function(int i, double v) f) =>
    Float64List.fromList([for (var i = 0; i < x.length; i++) f(i, x[i])]);

const _answer = {
  'index_version': voiceIndexVersion,
  'index': 42,
  'components': {'pitch': 60, 'loudness': 20, 'steadiness': 10},
  'tremor_hz': 5.1,
  'quality': {'level': 'good', 'issues': <String>[]},
  'measures': {'f0_hz': 141.2, 'jitter_pct': 0.4},
};

VoiceApi _api(Future<http.Response> Function(http.Request request) answer, {Future<String?> Function({bool refresh})? token}) => VoiceApi(
  server: Uri.parse('https://voce.exemplu.ro'),
  accessToken: token ?? ({bool refresh = false}) async => refresh ? 'token-nou' : 'token-vechi',
  client: MockClient(answer),
);

/// Lasă timpul simulat să treacă până se termină [work]; întoarce rezultatul sau eroarea lui.
Future<Object?> _outcome(WidgetTester tester, Future<Object?> work) async {
  Object? outcome;
  var done = false;
  unawaited(work.then((v) => outcome = v, onError: (Object e) => outcome = e).whenComplete(() => done = true));
  for (var i = 0; i < 200 && !done; i++) {
    await tester.pump(const Duration(seconds: 1));
  }
  return outcome;
}

void main() {
  group('analiza de pe telefon', () {
    test('o voce fără tremor are indicele mic, la orice înălțime', () {
      for (final f0 in [90.0, 140.0, 220.0, 300.0]) {
        final m = measureVoice(vowel(f0: f0));
        final result = VoiceAnalysis.fromPhone(m);
        expect(m.f0, closeTo(f0, f0 * 0.02));
        expect(result.index, lessThanOrEqualTo(10), reason: '$f0 Hz');
        expect(result.band, VoiceBand.usual);
        expect(result.tremorHz, isNull);
        expect(result.issues, isEmpty);
      }
    });

    test('tremorul tonului și al tăriei se măsoară cu ritmul lui', () {
      for (final rate in [4.0, 5.0, 6.5]) {
        final m = measureVoice(vowel(pitch: 0.04, rate: rate));
        expect(m.pitchSwing, closeTo(4, 0.6));
        expect(VoiceAnalysis.fromPhone(m).tremorHz, closeTo(rate, 0.3));
        expect(VoiceAnalysis.fromPhone(m).band, isNot(VoiceBand.usual));
      }
      final loud = measureVoice(vowel(loudness: 0.45));
      expect(loud.loudnessSwing, closeTo(45, 7));
      expect(VoiceAnalysis.fromPhone(loud).tremorHz, closeTo(5, 0.3));
    });

    test('indicele crește odată cu tremorul', () {
      final scores = [
        for (final p in [0.0, 0.01, 0.02, 0.04, 0.08]) phoneVoiceIndex(measureVoice(vowel(pitch: p, loudness: 5 * p))),
      ];
      expect(scores, [...scores]..sort());
      expect(scores.last, greaterThanOrEqualTo(70));
    });

    test('o înregistrare care nu se poate măsura cinstit primește un motiv, nu un rezultat', () {
      final random = Random(2);
      final spoken = vowel();
      for (final (name, sound, code) in [
        ('jumătate de secundă', Float64List.sublistView(spoken, 0, sampleRate ~/ 2), 'too_short'),
        ('16 secunde', Float64List(16 * sampleRate), 'too_long'),
        ('liniște', Float64List(5 * sampleRate), 'silence'),
        ('zgomot alb', Float64List.fromList([for (var i = 0; i < 5 * sampleRate; i++) 0.1 * _normal(random)]), 'no_voice'),
        ('o secundă de voce', vowel(seconds: 1), 'voice_too_short'),
        ('cuvinte separate', _map(spoken, (i, v) => i / sampleRate % 0.5 < 0.32 ? v : 0.002 * _normal(random)), 'not_sustained'),
        ('distorsionat', _map(spoken, (_, v) => (v * 8).clamp(-1, 1)), 'clipped'),
        ('foarte zgomotos', _map(vowel(noise: 0.12), (_, v) => v.clamp(-1, 1)), 'noisy'),
      ]) {
        final check = checkVoice(sound);
        expect((check.refused, check.analysis), (code, null), reason: name);
      }
    });

    test('se salvează versiunea scării și că e estimarea telefonului', () {
      final metrics = VoiceAnalysis.fromPhone(measureVoice(vowel(pitch: 0.04))).toMetrics();
      expect(metrics['index_version'], voiceIndexVersion);
      expect(metrics['on_phone'], 1);
      expect(VoiceAnalysis.isComparable(metrics), isTrue);
      expect(VoiceAnalysis.isComparable({...metrics, 'index_version': 2}), isFalse);
      expect(VoiceAnalysis.isComparable(const {}), isFalse);
    });
  });

  group('înregistrarea', () {
    test('fișierul WAV are antetul corect și exact eșantioanele înregistrate', () {
      final wav = VoiceClip(Int16List.fromList([0, 1, -1, 32767, -32768])).toWav();
      final data = ByteData.sublistView(wav);
      expect(ascii.decode(wav.sublist(0, 4)), 'RIFF');
      expect(ascii.decode(wav.sublist(8, 16)), 'WAVEfmt ');
      expect(data.getUint32(4, Endian.little), wav.length - 8);
      expect((data.getUint16(20, Endian.little), data.getUint16(22, Endian.little), data.getUint16(34, Endian.little)), (1, 1, 16));
      expect((data.getUint32(24, Endian.little), data.getUint32(28, Endian.little)), (16000, 32000));
      expect(data.getUint32(40, Endian.little), 10);
      expect([for (var i = 44; i < wav.length; i += 2) data.getInt16(i, Endian.little)], [0, 1, -1, 32767, -32768]);
    });

    test('nivelul sunetului: prea încet, potrivit, prea tare', () {
      VoiceLevel level(double amplitude) {
        final (db, peak) = VoiceClip.loudness(
          Int16List.fromList([for (var i = 0; i < 1600; i++) (amplitude * 32767 * sin(2 * pi * 140 * i / 16000)).round()]),
        );
        return VoiceClip.levelOf(db, peak);
      }

      expect(level(0.01), VoiceLevel.quiet);
      expect(level(0.2), VoiceLevel.good);
      expect(level(1), VoiceLevel.loud);
      expect(VoiceClip.loudness(Int16List(0)), (-96, 0));
    });
  });

  group('serverul', () {
    test('doar HTTPS; la dezvoltare și adrese locale', () {
      for (final debug in [true, false]) {
        expect(voiceServerUri('https://voce.onrender.com/', debug: debug).toString(), 'https://voce.onrender.com');
        expect(voiceServerUri('http://voce.onrender.com', debug: debug), isNull);
        expect(voiceServerUri('ftp://192.168.1.5', debug: debug), isNull);
        expect(voiceServerUri('', debug: debug), isNull);
      }
      expect(voiceServerUri('http://192.168.1.5:8000', debug: true)?.port, 8000);
      expect(voiceServerUri('http://192.168.1.5:8000', debug: false), isNull);
    });

    test('trimite înregistrarea cu tokenul contului și citește rezultatul', () async {
      late http.Request sent;
      final result = await _api((r) async {
        sent = r;
        return http.Response(jsonEncode(_answer), 200);
      }).analyze(VoiceClip(Int16List(16)).toWav());
      expect((sent.method, sent.url.toString()), ('POST', 'https://voce.exemplu.ro/analyze-voice'));
      expect(sent.headers['Authorization'], 'Bearer token-vechi');
      expect(latin1.decode(sent.bodyBytes), allOf(contains('name="file"'), contains('RIFF')));
      expect((result.index, result.pitch, result.tremorHz, result.onPhone), (42, 60, 5.1, false));
    });

    test('tokenul expirat se înnoiește o singură dată', () async {
      final tokens = <String?>[];
      Future<http.Response> refuse(http.Request r) async {
        tokens.add(r.headers['Authorization']);
        return http.Response('{"code":"sign_in_required"}', 401);
      }

      await expectLater(
        _api(refuse).analyze(Uint8List(8)),
        throwsA(isA<VoiceApiException>().having((e) => e.code, 'code', 'sign_in_required')),
      );
      expect(tokens, ['Bearer token-vechi', 'Bearer token-nou']);

      final accepted = await _api(
        (r) async => r.headers['Authorization'] == 'Bearer token-nou' ? http.Response(jsonEncode(_answer), 200) : http.Response('{}', 401),
      ).analyze(Uint8List(8));
      expect(accepted.index, 42);
    });

    test('fără sesiune nu se trimite nimic', () async {
      var sent = 0;
      final api = _api((_) async {
        sent++;
        return http.Response('', 200);
      }, token: ({bool refresh = false}) async => null);
      await expectLater(api.analyze(Uint8List(8)), throwsA(isA<VoiceApiException>()));
      expect(sent, 0);
    });

    test('înregistrarea refuzată se deosebește de problemele serverului', () async {
      for (final (status, body, code, recording) in [
        (422, '{"code":"clipped","detail":"x"}', 'clipped', true),
        (422, '{"code":"voice_too_short"}', 'voice_too_short', true),
        (429, '{"code":"rate_limited"}', 'rate_limited', false),
        (500, '<html>', 'server_error', false),
        (200, '{"index_version": 1}', 'server_error', false),
        (200, 'altceva', 'server_error', false),
      ]) {
        await expectLater(
          _api((_) async => http.Response(body, status)).analyze(Uint8List(8)),
          throwsA(isA<VoiceApiException>().having((e) => (e.code, e.isRecordingProblem), 'cod', (code, recording))),
        );
      }
      await expectLater(
        _api((_) async => throw http.ClientException('fără internet')).analyze(Uint8List(8)),
        throwsA(isA<VoiceApiException>().having((e) => e.code, 'code', 'offline')),
      );
    });

    testWidgets('serverul care încă pornește e așteptat, dar nu la nesfârșit', (tester) async {
      var tries = 0;
      final late = _api((_) async => ++tries < 4 ? http.Response('', 502) : http.Response(jsonEncode(_answer), 200));
      expect((await _outcome(tester, late.analyze(Uint8List(8))) as VoiceAnalysis).index, 42);
      expect(tries, 4);
      final down = _api((_) async => http.Response('', 503));
      expect(await _outcome(tester, down.analyze(Uint8List(8))), isA<VoiceApiException>());

      tries = 0;
      final asleep = _api((_) async => ++tries < 3 ? throw http.ClientException('adormit') : http.Response('{"status":"ok"}', 200));
      expect(await _outcome(tester, asleep.wake()), isTrue);
      expect(await _outcome(tester, _api((_) async => throw http.ClientException('oprit')).wake()), isFalse);
      expect(await _outcome(tester, _api((_) async => http.Response('', 404)).wake()), isFalse);
    });
  });
}
