import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import 'on_device_voice.dart' show sampleRate;

enum VoiceLevel { quiet, good, loud }

/// O înregistrare ținută doar în memorie: mono, 16 kHz, 16 biți.
class VoiceClip {
  const VoiceClip(this.pcm);

  final Int16List pcm;

  double get seconds => pcm.length / sampleRate;

  Float64List get samples => Float64List.fromList([for (final v in pcm) v / 32768]);

  Uint8List toWav() {
    final bytes = ByteData(44 + pcm.length * 2);
    void text(int at, String s) {
      for (var i = 0; i < s.length; i++) {
        bytes.setUint8(at + i, s.codeUnitAt(i));
      }
    }

    text(0, 'RIFF');
    bytes.setUint32(4, 36 + pcm.length * 2, Endian.little);
    text(8, 'WAVEfmt ');
    bytes
      ..setUint32(16, 16, Endian.little)
      ..setUint16(20, 1, Endian.little)
      ..setUint16(22, 1, Endian.little)
      ..setUint32(24, sampleRate, Endian.little)
      ..setUint32(28, sampleRate * 2, Endian.little)
      ..setUint16(32, 2, Endian.little)
      ..setUint16(34, 16, Endian.little);
    text(36, 'data');
    bytes.setUint32(40, pcm.length * 2, Endian.little);
    for (var i = 0; i < pcm.length; i++) {
      bytes.setInt16(44 + i * 2, pcm[i], Endian.little);
    }
    return bytes.buffer.asUint8List();
  }

  /// Cât de tare se aude: tăria medie în dB față de maxim și cel mai înalt vârf (0–1).
  static (double, double) loudness(Int16List pcm) {
    if (pcm.isEmpty) return (-96, 0);
    var sum = 0.0, peak = 0;
    for (final v in pcm) {
      sum += v * v;
      peak = max(peak, v.abs());
    }
    return (10 * log(sum / pcm.length / (32768 * 32768) + 1e-10) / ln10, peak / 32768);
  }

  /// Pe telefoane reale, un „Aaaa” obișnuit are între −27 și −8 dB.
  static VoiceLevel levelOf(double db, double peak) =>
      peak >= 0.98 || db > -5 ? VoiceLevel.loud : (db < -32 ? VoiceLevel.quiet : VoiceLevel.good);
}

/// Microfonul, fără reducerea zgomotului și fără reglarea automată a volumului: acelea ar schimba
/// exact ce măsurăm. Sunetul nu ajunge pe disc.
class VoiceRecorder {
  final _recorder = AudioRecorder();
  final _bytes = BytesBuilder(copy: true);
  StreamSubscription<Uint8List>? _sub;

  static const _config = RecordConfig(
    encoder: AudioEncoder.pcm16bits,
    sampleRate: sampleRate,
    numChannels: 1,
    // Sursa pe care Android o lasă neprelucrată.
    androidConfig: AndroidRecordConfig(audioSource: AndroidAudioSource.voiceRecognition, manageBluetooth: false),
    iosConfig: IosRecordConfig(categoryOptions: [IosAudioCategoryOption.defaultToSpeaker]),
  );

  /// Cere permisiunea dacă e nevoie.
  Future<bool> allowed() => _recorder.hasPermission();

  /// [onLevel] primește tăria în dB și vârful fiecărei bucăți de sunet.
  Future<void> start(void Function(double db, double peak) onLevel) async {
    _bytes.clear();
    final stream = await _recorder.startStream(_config);
    _sub = stream.listen((chunk) {
      _bytes.add(chunk);
      final (db, peak) = VoiceClip.loudness(_pcm(chunk));
      onLevel(db, peak);
    });
  }

  Future<VoiceClip> stop() async {
    await _recorder.stop();
    await _sub?.cancel();
    _sub = null;
    return VoiceClip(_pcm(_bytes.takeBytes()));
  }

  static Int16List _pcm(Uint8List bytes) {
    final data = ByteData.sublistView(bytes);
    return Int16List.fromList([for (var i = 0; i + 1 < bytes.length; i += 2) data.getInt16(i, Endian.little)]);
  }

  Future<void> dispose() async {
    await _sub?.cancel();
    _bytes.clear();
    await _recorder.dispose();
  }
}

/// Redă înregistrarea înainte de analiză. iOS cere un fișier: se scrie în folderul temporar și se
/// șterge imediat ce redarea se termină.
class VoicePlayer {
  final _player = AudioPlayer();
  File? _file;
  bool _started = false;

  Stream<bool> get playing => _player.onPlayerStateChanged.map((s) => s == PlayerState.playing);

  Future<void> play(VoiceClip clip) async {
    await stop();
    _started = true;
    final wav = clip.toWav();
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) {
      final file = _file = File(p.join((await getTemporaryDirectory()).path, 'voice_preview.wav'));
      await file.writeAsBytes(wav, flush: true);
      unawaited(_player.onPlayerComplete.first.then((_) => _delete(), onError: (_) {}));
      await _player.play(DeviceFileSource(file.path));
    } else {
      await _player.play(BytesSource(wav, mimeType: 'audio/wav'));
    }
  }

  Future<void> stop() async {
    if (_started) await _player.stop();
    await _delete();
  }

  Future<void> _delete() async {
    final file = _file;
    _file = null;
    try {
      await file?.delete();
    } on FileSystemException {
      // Deja șters.
    }
  }

  Future<void> dispose() async {
    await _delete();
    await _player.dispose();
  }
}
