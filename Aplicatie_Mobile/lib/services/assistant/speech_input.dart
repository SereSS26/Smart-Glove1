import 'dart:async';

import 'package:flutter/foundation.dart' show ValueChanged;
import 'package:flutter/services.dart' show PlatformException;
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../feedback.dart';

/// De ce nu a ieșit un text dintr-o ascultare.
enum SpeechIssue {
  /// Nu s-a auzit nimic.
  silence,

  /// Omul nu a dat acces la microfon sau la dictare.
  blocked,

  /// Telefonul ori browserul nu are dictare în limba aleasă.
  unavailable,

  /// Dictarea are nevoie de internet.
  offline,

  /// Microfonul e ocupat sau dictarea s-a oprit singură.
  failed;

  /// Codurile dictării de pe Android, iPhone și din browser.
  static SpeechIssue of(String code) {
    final c = code.toLowerCase();
    bool any(List<String> parts) => parts.any(c.contains);
    if (any(['no_match', 'no-speech', 'speech_timeout', 'error_retry'])) return silence;
    const missing = ['language', 'not supported', 'not_supported', 'not_installed', 'disabled', 'service-not-allowed'];
    if (any(missing)) return unavailable;
    if (any(['permission', 'not-allowed', 'not_authorized'])) return blocked;
    if (any(['network', 'server'])) return offline;
    return failed;
  }
}

/// Ce a înțeles dictarea, întâi varianta preferată, sau de ce nu a înțeles nimic.
typedef Speech = ({List<String> heard, SpeechIssue? issue});

/// Vocea devine text cu dictarea telefonului (Apple, Google sau browserul). Aplicația nu păstrează înregistrarea.
abstract interface class SpeechInput {
  /// Ascultă până la liniște și întoarce tot ce s-a spus. [dictation] lasă loc unei fraze mai lungi.
  Future<Speech> listen({
    required String language,
    required ValueChanged<String> onText,
    required ValueChanged<double> onLevel,
    bool dictation = false,
  });

  /// Omul a terminat: se oprește și întoarce ce s-a auzit până acum.
  Future<void> finish();

  /// Se oprește și aruncă tot.
  Future<void> cancel();
}

class PhoneSpeech implements SpeechInput {
  final _speech = SpeechToText();
  Completer<Speech>? _turn;
  List<String> _heard = const [];
  ValueChanged<String>? _onText;
  Timer? _late;

  /// Cât se așteaptă primul cuvânt, apoi câtă liniște înseamnă că omul a terminat.
  static const _firstWord = Duration(seconds: 7);
  static const _silence = Duration(seconds: 3);

  @override
  Future<Speech> listen({
    required String language,
    required ValueChanged<String> onText,
    required ValueChanged<double> onLevel,
    bool dictation = false,
  }) async {
    await cancel();
    final turn = _turn = Completer<Speech>();
    _heard = const [];
    _onText = onText;
    try {
      final ready = await _speech.initialize(
        onError: (e) => _end(turn, SpeechIssue.of(e.errorMsg)),
        onStatus: (status) => _status(turn, status),
        finalTimeout: const Duration(seconds: 1),
        options: [SpeechToText.androidNoBluetooth],
      );
      if (!ready) {
        _end(turn, await _speech.hasPermission ? SpeechIssue.unavailable : SpeechIssue.blocked);
      } else if (!turn.isCompleted) {
        // `initialize` păstrează ascultătorii primei chemări.
        _speech
          ..errorListener = ((e) => _end(turn, SpeechIssue.of(e.errorMsg)))
          ..statusListener = (status) => _status(turn, status);
        await _speech.listen(
          onResult: (r) => _result(turn, r),
          onSoundLevelChange: (level) => onLevel(_relative(level)),
          listenOptions: SpeechListenOptions(
            localeId: speechTag(language),
            // Pe iPhone, modul „confirmation” așteaptă doar „da” sau „nu”; o comandă e o propoziție întreagă.
            listenMode: ListenMode.dictation,
            autoPunctuation: dictation,
            cancelOnError: true,
            pauseFor: _firstWord,
            listenFor: Duration(seconds: dictation ? 60 : 30),
          ),
        );
      }
    } on PlatformException catch (_) {
      _end(turn, SpeechIssue.unavailable); // Android fără niciun serviciu de dictare.
    } catch (_) {
      _end(turn, SpeechIssue.failed);
    }
    return turn.future;
  }

  void _result(Completer<Speech> turn, SpeechRecognitionResult result) {
    if (turn != _turn) return;
    final heard = [
      for (final a in result.alternates)
        if (a.recognizedWords.trim().isNotEmpty) a.recognizedWords.trim(),
    ];
    if (heard.isNotEmpty) {
      if (_heard.isEmpty && _speech.isListening) _speech.changePauseFor(_silence);
      _heard = heard;
      _onText?.call(heard.first);
    }
    if (result.finalResult) _end(turn);
  }

  void _status(Completer<Speech> turn, String status) {
    if (status == SpeechToText.doneStatus) _end(turn);
    // Unele telefoane tac după oprire: rezultatul final nu se așteaptă la nesfârșit.
    if (status == SpeechToText.notListeningStatus && turn == _turn) {
      _late?.cancel();
      _late = Timer(const Duration(seconds: 2), () => _end(turn));
    }
  }

  void _end(Completer<Speech> turn, [SpeechIssue? issue]) {
    if (turn.isCompleted) return;
    _late?.cancel();
    turn.complete((heard: _heard, issue: _heard.isEmpty ? issue ?? SpeechIssue.silence : null));
  }

  /// Nivelul sunetului diferă de la un telefon la altul: se compară cu cel mai încet și cel mai tare de până acum.
  double _low = double.infinity, _high = double.negativeInfinity;
  double _relative(double level) {
    if (!level.isFinite) return 0;
    if (level < _low) _low = level;
    if (level > _high) _high = level;
    final range = _high - _low;
    return range < 3 ? 0 : ((level - _low) / range).clamp(0, 1);
  }

  @override
  Future<void> finish() => _quietly(_speech.stop);

  @override
  Future<void> cancel() async {
    final turn = _turn;
    if (turn == null || turn.isCompleted) return;
    _heard = const [];
    _end(turn);
    await _quietly(_speech.cancel);
  }

  Future<void> _quietly(Future<void> Function() stop) async {
    try {
      await stop();
    } catch (_) {
      // Dictarea se oprise deja.
    }
  }
}
