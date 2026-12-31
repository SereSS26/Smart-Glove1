import 'dart:typed_data';

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/backend.dart';
import '../core/tests.dart';
import '../services/voice/on_device_voice.dart';
import '../services/voice/voice_analysis.dart';
import '../services/voice/voice_api.dart';
import '../services/voice/voice_recorder.dart';
import 'providers.dart';

/// Serverul vocal, pentru cine e intrat în cont; null = analiza se face doar pe telefon.
final voiceApiProvider = Provider<VoiceApi?>((ref) {
  final server = Backend.voiceServer;
  if (server == null || !ref.watch(authProvider.select((user) => user != null && !user.isDemo))) return null;
  final api = VoiceApi(server: server, accessToken: ref.watch(authRepositoryProvider).accessToken);
  ref.onDispose(api.close);
  return api;
});

/// Acordul pentru trimiterea vocii la server: null = omul nu a fost întrebat încă.
/// Ține de cont, nu de telefon: cine intră după altcineva e întrebat din nou.
class VoiceUploadConsent extends Notifier<bool?> {
  late String _key;

  @override
  bool? build() {
    _key = 'voice.upload.${ref.watch(authProvider.select((user) => user?.id))}';
    return ref.watch(prefsProvider).getBool(_key);
  }

  Future<void> set(bool allowed) async {
    state = allowed;
    await ref.read(prefsProvider).setBool(_key, allowed);
  }
}

final voiceUploadConsentProvider = NotifierProvider<VoiceUploadConsent, bool?>(VoiceUploadConsent.new);

enum VoiceServerStatus {
  /// Nu e configurat, nu e acord sau e modul demonstrativ: telefonul analizează singur.
  phoneOnly,
  waking,
  online,
  offline,
}

/// Starea serverului vocal. Un server gratuit adoarme, deci se trezește când se deschide testul.
class VoiceServer extends Notifier<VoiceServerStatus> {
  int _run = 0;

  @override
  VoiceServerStatus build() {
    _run++;
    return ref.watch(voiceApiProvider) == null || ref.watch(voiceUploadConsentProvider) == false
        ? VoiceServerStatus.phoneOnly
        : VoiceServerStatus.offline;
  }

  Future<void> wake() async {
    final api = ref.read(voiceApiProvider);
    if (api == null || state == VoiceServerStatus.phoneOnly || state == VoiceServerStatus.waking) return;
    final run = ++_run;
    state = VoiceServerStatus.waking;
    final up = await api.wake();
    if (ref.mounted && run == _run) state = up ? VoiceServerStatus.online : VoiceServerStatus.offline;
  }

  void failed() => state = VoiceServerStatus.offline;
}

final voiceServerProvider = NotifierProvider.autoDispose<VoiceServer, VoiceServerStatus>(VoiceServer.new);

/// Ce a găsit telefonul într-o înregistrare: un rezultat sau motivul pentru care trebuie refăcută.
typedef PhoneVoiceCheck = ({VoiceAnalysis? analysis, String? refused});

PhoneVoiceCheck checkVoice(Float64List samples) {
  try {
    return (analysis: VoiceAnalysis.fromPhone(measureVoice(samples)), refused: null);
  } on VoiceRefused catch (e) {
    return (analysis: null, refused: e.code);
  }
}

/// Analiza de pe telefon, în afara firului interfeței.
final phoneVoiceCheckProvider = Provider<Future<PhoneVoiceCheck> Function(VoiceClip clip)>(
  (ref) =>
      (clip) => compute(checkVoice, clip.samples),
);

final voiceRecorderProvider = Provider.autoDispose<VoiceRecorder>((ref) {
  final recorder = VoiceRecorder();
  ref.onDispose(recorder.dispose);
  return recorder;
});

final voicePlayerProvider = Provider.autoDispose<VoicePlayer>((ref) {
  final player = VoicePlayer();
  ref.onDispose(player.dispose);
  return player;
});

/// Indicii vocali anteriori care se pot compara cu cel de acum, cei mai noi primii.
final voiceHistoryProvider = FutureProvider.autoDispose<List<double>>((ref) async {
  ref.watch(historyProvider);
  final simulated = ref.watch(settingsProvider.select((s) => s.demoMode));
  final results = await ref.watch(databaseProvider).resultsOf(TestKind.voice.id, simulated: simulated, limit: 8);
  return [
    for (final r in results)
      if (VoiceAnalysis.isComparable(r.metrics)) r.value,
  ];
});
