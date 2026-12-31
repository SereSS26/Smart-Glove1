import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tts/flutter_tts.dart';

import '../l10n/messages.dart';
import '../state/providers.dart';

/// Vibrația scurtă la apăsare (confirmă apăsarea când mâna tremură). Se oprește din Setări › Aspect.
/// Semnalele testelor (3-2-1, final) nu depind de ea: acolo vibrația e informație, nu decor.
abstract final class Haptics {
  static bool enabled = true;

  static void selection() {
    if (enabled) HapticFeedback.selectionClick();
  }

  static void light() {
    if (enabled) HapticFeedback.lightImpact();
  }

  static void medium() {
    if (enabled) HapticFeedback.mediumImpact();
  }
}

/// Alege cea mai naturală voce disponibilă pe dispozitiv (Premium / Enhanced / Neural / Network)
/// pentru limba activă, evitând vocile robotice compacte.
Map<String, String>? pickBestHumanVoice(List<dynamic> rawVoices, String languageCode) {
  final lang = languageCode.toLowerCase();
  const warmNames = [
    'ioana',
    'samantha',
    'ava',
    'zoe',
    'allison',
    'amelie',
    'thomas',
    'anna',
    'petra',
    'tunde',
    'mariska',
    'kyoko',
    'o-ren',
    'tingting',
    'majed',
    'maged',
  ];
  const roboticHints = ['compact', 'eloquence', 'espeak', 'novelty', 'zarvox', 'trinoids', 'whisper', 'albert', 'bad news'];

  Map<String, String>? best;
  var bestScore = -10000;

  for (final item in rawVoices) {
    if (item is! Map) continue;
    final name = (item['name'] ?? '').toString();
    final locale = (item['locale'] ?? '').toString();
    final id = (item['identifier'] ?? '').toString();
    if (name.isEmpty || locale.isEmpty) continue;
    final normLocale = locale.toLowerCase().replaceAll('_', '-');
    if (normLocale != lang && !normLocale.startsWith('$lang-')) continue;

    final hay = '$name $id ${item['quality'] ?? ''}'.toLowerCase();
    var score = 0;
    if (hay.contains('premium') || hay.contains('siri')) score += 100;
    if (hay.contains('enhanced') || hay.contains('neural') || hay.contains('wavenet') || hay.contains('natural') || hay.contains('studio')) {
      score += 75;
    }
    if (hay.contains('network')) score += 45;
    if (warmNames.any(hay.contains)) score += 25;
    if (roboticHints.any(hay.contains)) score -= 50;
    if (normLocale == '$lang-$lang' || normLocale == 'en-us' || normLocale == 'zh-cn') score += 5;

    if (score > bestScore) {
      bestScore = score;
      best = {'name': name, 'locale': locale};
    }
  }
  return best;
}

const _languageTags = {
  'zh': 'zh-CN',
  'en': 'en-US',
  'ar': 'ar-SA',
  'ja': 'ja-JP',
  'hu': 'hu-HU',
  'fr': 'fr-FR',
  'de': 'de-DE',
  'ro': 'ro-RO',
};

/// Codul limbii pentru vocea telefonului și pentru dictare.
String speechTag(String language) => _languageTags[language] ?? 'ro-RO';

/// Citește cu voce caldă și naturală instrucțiunile testelor (opțional, din Setări) și răspunsurile asistentului.
class VoiceGuide {
  VoiceGuide(this.enabled);
  final bool enabled;
  FlutterTts? _tts;
  final Map<String, Map<String, String>?> _voiceCache = {};
  String? _activeLang;

  /// Adaugă pauze naturale de respirație pentru un ritm uman, mai puțin robotic.
  static String humanizeText(String text) =>
      text.replaceAll(' · ', ', ').replaceAll(':', ', ').replaceAll(RegExp(r'\s+'), ' ').trim();

  Future<void> _configureLanguage(String lang) async {
    if (_activeLang == lang) return;
    final tts = _tts!;
    await tts.setLanguage(speechTag(lang));
    if (!_voiceCache.containsKey(lang)) {
      try {
        final voices = await tts.getVoices;
        _voiceCache[lang] = voices is List ? pickBestHumanVoice(voices, lang) : null;
      } catch (_) {
        _voiceCache[lang] = null;
      }
    }
    final picked = _voiceCache[lang];
    if (picked != null) {
      try {
        await tts.setVoice(picked);
      } catch (_) {}
    }
    _activeLang = lang;
  }

  /// Cu [wait], se termină după ultimul cuvânt, ca asistentul să nu se audă pe el însuși.
  Future<void> say(String text, {bool wait = false}) async {
    if (!enabled) return;
    final spoken = humanizeText(text);
    if (spoken.isEmpty) return;
    try {
      if (_tts == null) {
        _tts = FlutterTts();
        if (defaultTargetPlatform == TargetPlatform.iOS) {
          // Modul spokenAudio oferă un timbru clar, cald și plin prin difuzorul principal pe iPhone.
          await _tts!.setSharedInstance(true);
          await _tts!.setIosAudioCategory(
            IosTextToSpeechAudioCategory.playback,
            [
              IosTextToSpeechAudioCategoryOptions.defaultToSpeaker,
              IosTextToSpeechAudioCategoryOptions.allowBluetooth,
              IosTextToSpeechAudioCategoryOptions.allowBluetoothA2DP,
              IosTextToSpeechAudioCategoryOptions.duckOthers,
            ],
            IosTextToSpeechAudioMode.spokenAudio,
          );
          await _tts!.setSpeechRate(0.47);
        } else {
          await _tts!.setSpeechRate(0.49);
        }
        await _tts!.setPitch(1.02);
        await _tts!.setVolume(1.0);
      }
      await _tts!.stop();
      await _configureLanguage(UiMessages.language);
      await _tts!.awaitSpeakCompletion(wait);
      // O voce care nu anunță că a terminat nu ține ecranul pe loc.
      await _tts!.speak(spoken).timeout(Duration(milliseconds: 3000 + spoken.length * 130), onTimeout: () {});
    } catch (_) {
      // Fără voce (telefon fără limba instalată sau teste): instrucțiunile rămân pe ecran.
    }
  }

  Future<void> stop() async {
    try {
      await _tts?.stop();
    } catch (_) {}
  }
}

/// Un comutator salvat în preferințe.
class PrefToggle extends Notifier<bool> {
  PrefToggle(this.key, this.fallback);
  final String key;
  final bool fallback;

  @override
  bool build() => ref.watch(prefsProvider).getBool(key) ?? fallback;

  Future<void> set(bool v) async {
    state = v;
    await ref.read(prefsProvider).setBool(key, v);
  }
}

final hapticsProvider = NotifierProvider<PrefToggle, bool>(() => PrefToggle('haptics', true));
final voiceGuideEnabledProvider = NotifierProvider<PrefToggle, bool>(() => PrefToggle('voiceGuide', false));
final voiceGuideProvider = Provider.autoDispose<VoiceGuide>((ref) {
  final v = VoiceGuide(ref.watch(voiceGuideEnabledProvider));
  ref.onDispose(v.stop);
  return v;
});
