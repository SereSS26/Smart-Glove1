import '../../core/format.dart';
import '../../l10n/messages.dart';
import 'voice_analysis.dart';
import 'voice_measures.dart';

extension VoiceBandLabel on VoiceBand {
  String get label => switch (this) {
    VoiceBand.usual => tr('obișnuit'),
    VoiceBand.raised => tr('crescut'),
    VoiceBand.high => tr('ridicat'),
  };
}

/// Rezumatul unui test vocal salvat, pe un rând.
String voiceSummary(Map<String, num> metrics) {
  if (!VoiceAnalysis.isComparable(metrics)) return tr('măsurat cu metoda veche, nu se compară cu cele noi');
  return [
    if (metrics['tremor_hz'] case final hz?) tr('tremor la {0} Hz', [Fmt.fixed(hz, 1)]) else tr('fără tremor regulat'),
    if (metrics['quality_ok'] == 0) tr('înregistrare cu zgomot'),
    if (metrics['on_phone'] == 1) tr('estimare pe telefon'),
  ].join(' · ');
}

/// Ce nu a mers la înregistrare și ce e de făcut, în cuvinte simple.
String voiceAdvice(String code) => switch (code) {
  'silence' => tr('Nu s-a auzit nimic. Verifică să nu fie acoperit microfonul și spune „Aaaa” mai tare.'),
  'no_voice' => tr('Nu am recunoscut o voce. Spune un singur „Aaaa” lung, cu telefonul la o palmă de gură.'),
  'voice_too_short' || 'too_short' => tr('„Aaaa” a fost prea scurt. Trage aer adânc și ține sunetul până se golește cercul.'),
  'not_sustained' => tr(
    'Vocea s-a oprit sau s-a schimbat pe parcurs. Ține un singur „Aaaa”, fără cuvinte. Dacă se întâmplă de fiecare dată, spune-i medicului: testul nu se potrivește oricărei voci.',
  ),
  'clipped' => tr('Sunetul a fost prea tare și s-a distorsionat. Îndepărtează puțin telefonul.'),
  'noisy' => tr('Zgomotul din jur acoperă vocea. Mergi într-un loc mai liniștit și încearcă din nou.'),
  _ => tr('Înregistrarea nu s-a putut citi. Încearcă din nou.'),
};

/// Ce a scăzut calitatea unei înregistrări care s-a putut totuși măsura.
String voiceIssue(String issue) => switch (issue) {
  'too_loud' => tr('Vocea a fost pe alocuri prea tare pentru microfon.'),
  'short' => tr('„Aaaa” a fost cam scurt.'),
  _ => tr('E zgomot în jur, deci rezultatul e mai puțin sigur.'),
};
