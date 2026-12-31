import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/assistant/speech_input.dart';
import '../services/feedback.dart';
import 'providers.dart';

/// Dictarea folosită de asistent; se oprește odată cu ecranul lui.
final speechInputProvider = Provider.autoDispose<SpeechInput>((ref) {
  final speech = PhoneSpeech();
  ref.onDispose(speech.cancel);
  return speech;
});

/// Acordul pentru dictare: null = omul nu a fost întrebat încă. Ține de cont, ca la testul vocal.
class DictationConsent extends Notifier<bool?> {
  late String _key;

  @override
  bool? build() {
    _key = 'assistant.dictation.${ref.watch(authProvider.select((user) => user?.id))}';
    return ref.watch(prefsProvider).getBool(_key);
  }

  Future<void> set(bool allowed) async {
    state = allowed;
    await ref.read(prefsProvider).setBool(_key, allowed);
  }
}

final dictationConsentProvider = NotifierProvider<DictationConsent, bool?>(DictationConsent.new);

/// Asistentul răspunde și cu voce; se oprește din ecranul lui.
final assistantSpeaksProvider = NotifierProvider<PrefToggle, bool>(() => PrefToggle('assistantSpeaks', true));

final assistantVoiceProvider = Provider.autoDispose<VoiceGuide>((ref) {
  final voice = VoiceGuide(ref.watch(assistantSpeaksProvider));
  ref.onDispose(voice.stop);
  return voice;
});
