import '../../data/medications.dart';
import '../../data/medicine_catalog.dart';
import '../../data/motor_state.dart';
import '../../data/prescription_parser.dart';
import 'lexicon.dart';
import 'spoken_text.dart';

/// Ce a cerut omul, din propoziția auzită. Regulile rulează pe telefon, fără internet; aici nu se schimbă nimic,
/// deci o greșeală de înțelegere se vede la citirea înapoi, nu în date.
sealed class SpokenCommand {
  const SpokenCommand();
}

/// „Am luat doza de dimineață.”
class TakeDose extends SpokenCommand {
  const TakeDose({this.part, this.time, this.heard = '', this.name = ''});

  final DayPart? part;
  final String? time;

  /// Toată propoziția: în ea se caută medicamentele din program.
  final String heard;

  /// Ce pare a fi numele medicamentului, dacă s-a spus vreunul.
  final String name;
}

/// „Nu am luat doza.”
class DoseNotTaken extends SpokenCommand {
  const DoseNotTaken();
}

/// „Adaugă Levodopa 250 miligrame, la 8 și la 20.” Lipsurile rămân în [ParsedMed.uncertain].
class AddMedicine extends SpokenCommand {
  const AddMedicine(this.med, {this.alike = const []});

  final ParsedMed med;

  /// Medicamentele din listă care seamănă cu numele auzit, cel mai apropiat primul.
  final List<String> alike;
}

/// Schimbarea și ștergerea se fac numai de pe ecran.
class ChangeMedicine extends SpokenCommand {
  const ChangeMedicine();
}

/// „Mă simt rigid.”
class NoteState extends SpokenCommand {
  const NoteState([this.kind]);

  /// Null = „notează cum mă simt”, deci starea se întreabă.
  final MotorStateKind? kind;
}

/// „Tremur”: poate fi o stare de notat sau un test de făcut, deci se întreabă.
class Shaking extends SpokenCommand {
  const Shaking();
}

enum SpokenTest { tremor, tapping, voice, spiral }

/// „Începe testul de tremor.” Fără nume, se deschide lista de teste.
class OpenTest extends SpokenCommand {
  const OpenTest([this.test]);
  final SpokenTest? test;
}

enum SpokenPage { today, medicines, report, visit }

class OpenPage extends SpokenCommand {
  const OpenPage(this.page);
  final SpokenPage page;
}

/// „Ce am de luat?”
class NextDose extends SpokenCommand {
  const NextDose();
}

/// „Pot să mai iau una?” Aplicația nu răspunde; trimite la medic sau la farmacist.
class DoseAdvice extends SpokenCommand {
  const DoseAdvice({this.tooMuch = false});

  /// A luat deja prea mult: se arată și 112.
  final bool tooMuch;
}

class CallForHelp extends SpokenCommand {
  const CallForHelp();
}

/// „Notează o întrebare pentru medic: …”
class NoteQuestion extends SpokenCommand {
  const NoteQuestion(this.text);
  final String text;
}

class ListCommands extends SpokenCommand {
  const ListCommands();
}

class CancelCommand extends SpokenCommand {
  const CancelCommand();
}

class NotUnderstood extends SpokenCommand {
  const NotUnderstood();
}

/// Găsește comanda din [heard]. [medicines] sunt numele din lista omului.
SpokenCommand parseCommand(String heard, {required String language, Iterable<String> medicines = const []}) {
  final lexicon = Lexicon.of(language);
  final command = _parse(heard, lexicon, medicines);
  if (command is! NotUnderstood && !(command is OpenTest && command.test == null)) return command;
  final repaired = repairWords(foldSpeech(heard), lexicon);
  final again = repaired == null ? command : _parse(repaired, lexicon, medicines);
  return again is NotUnderstood ? command : again;
}

/// Da, nu sau neclar. „Nu, nu e bună” e nu; „da, nu, stai” e neclar.
bool? parseYesNo(String heard, {required String language}) {
  final lexicon = Lexicon.of(language), text = foldSpeech(heard);
  List<Match> of(Cue cue) => lexicon.cues[cue]!.allMatches(text).toList();
  final yes = of(Cue.yes), no = of(Cue.no);
  // „没错” conține un cuvânt de negare, iar „不对” unul de confirmare: rămâne potrivirea mai lungă.
  bool inside(Match a, List<Match> others) => others.any((b) => b.start <= a.start && b.end >= a.end && b.end - b.start > a.end - a.start);
  final agrees = yes.any((m) => !inside(m, no)), denies = no.any((m) => !inside(m, yes));
  return agrees == denies ? null : agrees;
}

/// Ce vrea omul la „Ești bine?”.
enum HelpAnswer { ambulance, call, message, fine }

/// Null = neclar, deci butoanele rămân pe ecran. Un simplu „nu” nu sună pe nimeni.
HelpAnswer? parseHelpAnswer(String heard, {required String language}) {
  final lexicon = Lexicon.of(language), text = foldSpeech(heard);
  if (lexicon.has(Cue.ambulance, text)) return HelpAnswer.ambulance;
  if (lexicon.has(Cue.send, text)) return HelpAnswer.message;
  if (lexicon.has(Cue.call, text)) return HelpAnswer.call;
  if (lexicon.has(Cue.help, text)) return null;
  final fine = _plainly(lexicon, Cue.on, text) || lexicon.has(Cue.cancel, text) || parseYesNo(heard, language: language) == true;
  return fine ? HelpAnswer.fine : null;
}

/// Orele dintr-un răspuns scurt: „la opt și la douăzeci”. [clear] ca la [inDayOrder].
({List<String> times, bool clear}) parseTimes(String heard, {required String language}) {
  final lexicon = Lexicon.of(language), digits = withDigits(foldSpeech(heard), lexicon);
  final found = spokenTimes(digits, lexicon);
  if (found.isNotEmpty) return inDayOrder(found);
  // Răspunsul poate fi doar un număr: „opt”.
  final alone = RegExp(r'^\D*(\d{1,2})(?::([0-5]\d))?\D*$').firstMatch(digits);
  final hour = int.tryParse(alone?[1] ?? '');
  if (hour == null || hour > 23) return (times: const [], clear: false);
  return inDayOrder([(start: 0, end: 0, time: hm(hour, int.tryParse(alone![2] ?? '') ?? 0), sure: hour > 12)]);
}

/// Înlocuiește cuvintele care seamănă cu unul din comenzi („toza” → „doza”). Null dacă nu e nimic de îndreptat.
String? repairWords(String folded, Lexicon lexicon) {
  var changed = false;
  final words = folded
      .split(RegExp(r'\s+'))
      .map((word) {
        final number = lexicon.numbers.containsKey(lexicon.numberAliases[word] ?? word);
        if (word.length < 4 || number || lexicon.fillers.contains(word) || lexicon.vocabulary.contains(word)) return word;
        String? best;
        var score = word.length < 6 ? 0.74 : 0.7;
        for (final known in lexicon.vocabulary) {
          final s = similarity(word, known);
          if (s >= score && known.length > 3) {
            best = known;
            score = s + 0.001;
          }
        }
        if (best == null) return word;
        changed = true;
        return best;
      })
      .join(' ');
  return changed ? words : null;
}

/// Cuvintele apar și nu sunt negate: „nu mai sunt rigid” nu notează nimic.
bool _plainly(Lexicon l, Cue cue, String text) {
  final found = l.cues[cue]!.firstMatch(text);
  return found != null && !l.has(Cue.not, text.replaceRange(found.start, found.end, ' ' * (found.end - found.start)));
}

SpokenCommand _parse(String heard, Lexicon l, Iterable<String> medicines) {
  final original = plainMarks(heard);
  // „Bună dimineața, am luat doza”: salutul nu e o parte a zilei.
  final text = foldSpeech(heard).replaceAllMapped(l.cues[Cue.greeting]!, (m) => ' ' * m[0]!.length);
  bool has(Cue cue) => l.has(cue, text);
  bool plainly(Cue cue) => _plainly(l, cue, text);

  if (text.trim().isEmpty) return const NotUnderstood();
  if (l.cues[Cue.question]!.firstMatch(text) case final found?) {
    return NoteQuestion(_question(original, found.start, found.end));
  }
  if (has(Cue.commands)) return const ListCommands();
  if (has(Cue.help)) return const CallForHelp();
  if (has(Cue.tooMuch)) return const DoseAdvice(tooMuch: true);
  if (has(Cue.add)) return _medicine(heard, text, l, medicines);
  if (has(Cue.next)) return const NextDose();
  if (has(Cue.advice)) return const DoseAdvice();
  if (has(Cue.change)) return const ChangeMedicine();
  final state = switch (null) {
    _ when plainly(Cue.dyskinesia) => MotorStateKind.dyskinesia,
    _ when plainly(Cue.off) => MotorStateKind.off,
    _ when plainly(Cue.on) => MotorStateKind.on,
    _ => null,
  };
  if (has(Cue.state)) return NoteState(state);
  if (has(Cue.notTaken)) return const DoseNotTaken();
  if (has(Cue.take)) return whichDose(heard, l);
  if (state != null) return NoteState(state);
  if (has(Cue.report)) return const OpenPage(SpokenPage.report);
  if (has(Cue.visit)) return const OpenPage(SpokenPage.visit);
  if (has(Cue.test)) {
    if (has(Cue.voice)) return const OpenTest(SpokenTest.voice);
    if (has(Cue.spiral)) return const OpenTest(SpokenTest.spiral);
    if (has(Cue.tapping)) return const OpenTest(SpokenTest.tapping);
    if (has(Cue.tremor)) return const OpenTest(SpokenTest.tremor);
  }
  if (plainly(Cue.shaking)) return const Shaking();
  if (has(Cue.today)) return const OpenPage(SpokenPage.today);
  if (has(Cue.medicines)) return const OpenPage(SpokenPage.medicines);
  if (has(Cue.cancel)) return const CancelCommand();
  if (has(Cue.test)) return const OpenTest();
  return const NotUnderstood();
}

/// Doza pomenită în [heard]. Se folosește și la „Ce doză ai luat?”, unde nu se mai spune „am luat”.
TakeDose whichDose(String heard, Lexicon l) {
  final text = foldSpeech(heard).replaceAllMapped(l.cues[Cue.greeting]!, (m) => ' ' * m[0]!.length);
  final repaired = repairWords(text, l) ?? text, digits = withDigits(repaired, l);
  var rest = repaired;
  for (final pattern in [...l.parts.values, l.cues[Cue.take]!, l.cues[Cue.schedule]!]) {
    rest = rest.replaceAll(pattern, ' | ');
  }
  final name = _nameIn(withDigits(rest, l), l);
  return TakeDose(
    part: (spokenParts(text, l).firstOrNull ?? spokenParts(repaired, l).firstOrNull),
    time: spokenTimes(digits, l).firstOrNull?.time,
    heard: heard,
    // Cuvintele scurte sau din comenzi nu sunt nume de medicamente.
    name: l.cjk || name.length > 5 && l.vocabulary.every((w) => similarity(foldSpeech(name), w) < 0.6) ? name : '',
  );
}

/// Întrebarea, cu diacriticele ei: ce urmează după „notează o întrebare” sau, în limbile în care comanda vine la
/// urmă, ce e înainte.
String _question(String original, int start, int end) {
  String clean(String s) => s.replaceAll(RegExp(r'^[\s:,.;–—、，。：\-]+|[\s:,;–—、，：\-]+$'), '');
  final after = clean(original.substring(end)), before = clean(original.substring(0, start));
  final text = after.length > 2 ? after : (before.length > 2 ? before : '');
  return text.isEmpty ? '' : '${text[0].toUpperCase()}${text.substring(1)}';
}

/// Răspunsul la „Cum se numește medicamentul?”: numele și, dacă s-au spus, miligramele și orele.
AddMedicine parseMedicine(String heard, {required String language, Iterable<String> medicines = const []}) =>
    _medicine(heard, foldSpeech(heard), Lexicon.of(language), medicines);

/// Doza numită ca răspuns la „Ce doză ai luat?”.
TakeDose parseDose(String heard, {required String language}) => whichDose(heard, Lexicon.of(language));

/// Citește medicamentul dictat. Orele și cantitatea sunt numai cele spuse; restul se cere pe ecran.
AddMedicine _medicine(String heard, String text, Lexicon l, Iterable<String> medicines) {
  // Bara ține bucățile despărțite, ca numele să nu se lipească de ce era după oră.
  const gap = ' | ';
  var rest = withDigits(text.replaceAll(l.cues[Cue.add]!, gap), l);
  final missing = <String>{'name', 'stock'};

  var strength = '';
  for (final MapEntry(key: label, value: unit) in l.strength.entries) {
    final found = RegExp('$_number(?: ?$_with ?$_number)? ?(?:$unit)(?![a-z\u0621-\u064A])').firstMatch(rest);
    if (found == null) continue;
    strength = [found[1], found[2]].nonNulls.map((n) => '${n.replaceAll('.', ',')} $label').join('/');
    rest = rest.replaceRange(found.start, found.end, gap);
    // „250 g” e aproape sigur „250 mg” auzit greșit.
    if (label == 'g' && double.parse(found[1]!.replaceAll(',', '.')) > 5) missing.add('strength');
    break;
  }
  if (strength.isEmpty) {
    // „Un miligram”, iar în arabă numărul vine după unitate.
    for (final MapEntry(key: label, value: unit) in l.strength.entries) {
      final found = RegExp('(?<![a-z\u0621-\u064A])(?:(?:${l.one}) ?(?:$unit)|(?:$unit) (?:${l.one}))(?![a-z\u0621-\u064A])')
          .firstMatch(rest);
      if (found == null) continue;
      strength = '1 $label';
      rest = rest.replaceRange(found.start, found.end, gap);
      break;
    }
  }
  rest = rest.replaceAll(l.cues[Cue.schedule]!, gap);
  final spoken = spokenTimes(rest, l);
  for (final t in spoken.reversed) {
    rest = rest.replaceRange(t.start, t.end, gap);
  }
  final (:times, :clear) = inDayOrder(spoken);
  if (times.isEmpty || !clear) missing.add('times');

  var dose = 0.0;
  var form = MedForm.tablet;
  for (final MapEntry(key: kind, value: word) in l.forms.entries) {
    final found = RegExp('(?:$_number ?|(${l.half}) ?|(?<![a-z\u0621-\u064A])(?:${l.one}) ?)(?:$word)(?![a-z\u0621-\u064A])')
        .firstMatch(rest);
    if (found == null) continue;
    form = kind;
    dose = found[2] != null ? 0.5 : double.parse((found[1] ?? '1').replaceAll(',', '.'));
    rest = rest.replaceRange(found.start, found.end, gap);
    break;
  }
  if (dose <= 0 || dose > 10) {
    dose = 0;
    missing.add('dose');
  }

  final said = _nameIn(rest, l);
  if (strength.isEmpty) {
    // „Madopar 250” sau „Sinemet 25 cu 250”: numerele de pe cutie, fără unitate. Se iau ca miligrame, dar se cer verificate.
    final bare = RegExp('(?<![\\d:.,])(\\d{2,3}|\\d[.,]\\d+)(?: ?$_with ?(\\d{2,3}))?(?![\\d:.,])').firstMatch(rest);
    if (bare != null && double.parse(bare[1]!.replaceAll(',', '.')) != 0) {
      strength = '${[bare[1], bare[2]].nonNulls.map((n) => n.replaceAll('.', ',')).join('/')} mg';
      missing.add('strength');
    }
  }
  final alike = namesIn(said, medicines);
  final known = namesIn(said, MedicineCatalog.knownParkinsonNames).firstOrNull;
  final name = alike.firstOrNull ?? known ?? said;
  if (name.isNotEmpty && foldSpeech(name).trim() == foldSpeech(said).trim()) missing.remove('name');
  return AddMedicine(
    ParsedMed(name: name, strength: strength, form: form, dose: dose, times: times, uncertain: missing, source: heard.trim()),
    alike: alike,
  );
}

const _number = r'(\d+(?:[.,]\d+)?)';

/// Ce se spune între cele două cantități ale unui medicament compus: „25 cu 250”.
const _with = '(?:/|si|cu|pe|plus|and|et|und|es|و)';

/// Primele cuvinte care nu sunt de umplutură, cel mult trei: „Madopar”, „Levodopa Carbidopa”.
String _nameIn(String rest, Lexicon l) {
  if (l.cjk) {
    // Fără spații între cuvinte: numele străin (katakana sau litere latine) ori cea mai lungă bucată rămasă.
    final foreign = RegExp('[\u30A1-\u30FA\u30FC]{3,}|[a-z]{4,}').firstMatch(rest)?.group(0);
    if (foreign != null) return _capital(foreign);
    final pieces = rest.replaceAll(RegExp('[0-9:.,|${l.fillers.where((f) => f.length == 1).join()}]'), ' ').split(RegExp(r'\s+'));
    return pieces.fold('', (best, p) => p.length > best.length ? p : best);
  }
  final name = <String>[];
  for (final word in rest.split(RegExp(r'\s+'))) {
    // Literele singure țin de nume numai după el: „vitamina D”.
    final real = (word.length > 2 || name.isNotEmpty) && word.isNotEmpty && !l.fillers.contains(word) && !RegExp(r'[\d|]').hasMatch(word);
    if (real) {
      name.add(word);
    } else if (name.isNotEmpty) {
      break;
    }
    if (name.length == 3) break;
  }
  return _capital([for (final w in name) w.length == 1 ? w.toUpperCase() : w].join(' '));
}

String _capital(String s) => s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';
