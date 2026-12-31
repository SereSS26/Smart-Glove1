import '../../data/medications.dart';
import 'lexicon.dart';

/// O parte a zilei, când omul nu spune ora: „doza de dimineață”.
enum DayPart {
  morning(4, 12, '08:00'),
  noon(12, 17, '14:00'),
  evening(17, 22, '20:00'),
  night(21, 28, '22:00');

  const DayPart(this.from, this.to, this.usual);

  /// [from, to) în ore; noaptea trece de miezul nopții.
  final int from;
  final int to;

  /// Ora propusă la un medicament nou, ca la citirea rețetei.
  final String usual;

  bool contains(int hour) => hour >= from && hour < to || hour + 24 < to;
}

const _plain = {
  'a': 'ăâàáäãå',
  'c': 'ç',
  'e': 'éèêë',
  'i': 'îíìï',
  'n': 'ñ',
  'o': 'óòôöőõ',
  's': 'șşśß',
  't': 'țţ',
  'u': 'úùûüű',
  'y': 'ýÿ',
  'ا': 'أإآٱ',
  'ه': 'ة',
  'و': 'ؤ',
  'ي': 'ىئ',
};
final _letters = {
  for (final MapEntry(:key, :value) in _plain.entries)
    for (final letter in value.split('')) letter: key,
  for (var i = 0; i < 10; i++) ...{String.fromCharCode(0x660 + i): '$i', String.fromCharCode(0xFF10 + i): '$i'},
};
final _marks = RegExp('[\u0300-\u036F\u064B-\u0652\u0640]| +(?=$_cjkLetter)|(?<=$_cjkLetter) +');
const _cjkLetter = '[\u3041-\u3096\u30A1-\u30FC\u3400-\u9FFF]';
final _digit = RegExp('[0-9\u0660-\u0669\uFF10-\uFF19]');
final _letter = RegExp('[a-z0-9\u0621-\u063A\u0641-\u064A\u3005\u3007\u3041-\u3096\u30A1-\u30FA\u30FC\u3400-\u9FFF]');

/// Fără semne combinate și fără spațiile dintre cifre și caracterele chinezești sau japoneze („8 点”). O bucată
/// găsită în textul simplificat se poate citi, cu diacritice, de aici.
String plainMarks(String text) => text.replaceAll(_marks, '');

/// Textul pentru reguli: litere mici, fără diacritice, cu spațiu în loc de punctuație. Are exact lungimea lui
/// [plainMarks], literă cu literă.
String foldSpeech(String text) {
  final source = plainMarks(text);
  final out = StringBuffer();
  bool digitAt(int i) => i >= 0 && i < source.length && _digit.hasMatch(source[i]);
  for (var i = 0; i < source.length; i++) {
    final lower = source[i].toLowerCase();
    final char = _letters[lower] ?? (lower.length == 1 ? lower : ' ');
    if (_letter.hasMatch(char)) {
      out.write(char);
    } else if (':：.,'.contains(char) && digitAt(i - 1) && digitAt(i + 1)) {
      out.write(char == '：' ? ':' : char); // 8:30 și 0,26 rămân numere
    } else {
      out.write(' ');
    }
  }
  return out.toString();
}

/// Numerele spuse în cuvinte devin cifre: „doua sute cincizeci” → „250”, „la opt si jumatate” → „la 8:30”.
String withDigits(String folded, Lexicon lexicon) {
  var text = folded;
  if (lexicon.cjk) {
    text = _cjkDigits(text);
  } else {
    // „250mg” și „8am” se despart, ca unitatea să fie cuvânt.
    final words = text.replaceAllMapped(RegExp(r'(\d)([a-z])'), (m) => '${m[1]} ${m[2]}').trim().split(RegExp(r'\s+'));
    final standard = [for (final w in words) lexicon.numberAliases[w] ?? w];
    final out = <String>[];
    for (var i = 0; i < words.length;) {
      var used = 0;
      for (var n = words.length - i < 6 ? words.length - i : 6; n > 0; n--) {
        if (lexicon.numbers[standard.sublist(i, i + n).join(' ')] case final value?) {
          out.add('$value');
          used = n;
          break;
        }
      }
      if (used == 0) {
        final ending = lexicon.numberEnding, word = words[i];
        final value = ending.isNotEmpty && word.endsWith(ending) ? lexicon.numbers[word.substring(0, word.length - ending.length)] : null;
        out.add(value == null ? word : '$value $ending');
      }
      i += used == 0 ? 1 : used;
    }
    text = out.join(' ');
  }
  for (final (pattern, write) in lexicon.clockWords) {
    text = text.replaceAllMapped(pattern, write);
  }
  return text;
}

const _cjk = {'〇': 0, '零': 0, '一': 1, '二': 2, '两': 2, '三': 3, '四': 4, '五': 5, '六': 6, '七': 7, '八': 8, '九': 9};

String _cjkDigits(String text) => text.replaceAllMapped(RegExp('(?:([一二两三四五六七八九])百零?)?(?:([一二两三四五六七八九])?十)?([〇零一二两三四五六七八九])?'), (m) {
  final all = m[0]!;
  if (all.isEmpty) return '';
  final hundreds = m[1] == null ? 0 : _cjk[m[1]]! * 100;
  final tens = all.contains('十') ? (m[2] == null ? 1 : _cjk[m[2]]!) * 10 : 0;
  return '${hundreds + tens + (m[3] == null ? 0 : _cjk[m[3]]!)}';
});

/// Ora „9 fără un sfert” → 8:45.
String clockBefore(String hour, int minutes) {
  final h = int.parse(hour), t = (h == 0 ? 24 : h) * 60 - minutes;
  return hm(t ~/ 60, t % 60);
}

/// Părțile zilei pomenite, în ordinea în care apar.
List<DayPart> spokenParts(String folded, Lexicon lexicon) {
  final found = [
    for (final MapEntry(:key, :value) in lexicon.parts.entries)
      for (final m in value.allMatches(folded)) (m.start, key),
  ]..sort((a, b) => a.$1.compareTo(b.$1));
  return [for (final (_, part) in found) part];
}

/// O oră găsită în text și locul ei, cu tot cu partea zilei care o lămurește. [sure] = nu poate fi și cu 12 ore mai târziu.
typedef SpokenTime = ({int start, int end, String time, bool sure});

/// Orele spuse: „dimineața la opt și seara la opt” → 08:00 și 20:00. [digits] vine din [withDigits].
List<SpokenTime> spokenTimes(String digits, Lexicon lexicon) {
  final parts = [
    for (final MapEntry(:key, :value) in lexicon.parts.entries)
      for (final m in value.allMatches(digits)) (key, m.start, m.end),
  ];
  final out = <SpokenTime>[];
  final hours = lexicon.clock.allMatches(digits).toList();
  for (final (i, m) in hours.indexed) {
    var hour = int.parse(m.namedGroup('h') ?? m.namedGroup('hh')!);
    final minute = int.tryParse(m.namedGroup('m') ?? m.namedGroup('mm') ?? '') ?? 0;
    if (hour > 24 || minute > 59) continue;
    // Partea zilei stă lângă oră: „la opt seara”, „seara la opt”.
    bool near(int from, int to) =>
        to >= from && digits.substring(from, to).split(lexicon.cjk ? '' : ' ').every((w) => w.trim().isEmpty || lexicon.glue.contains(w));
    final before = parts.where((p) => near(p.$3, m.start)).lastOrNull;
    var after = parts.where((p) => near(m.end, p.$2)).firstOrNull;
    // „Dimineața la șapte, seara la nouă”: „seara” e a orei următoare.
    if (before != null && after != null && i + 1 < hours.length && near(after.$3, hours[i + 1].start)) after = null;
    final part = after ?? before;
    switch (part?.$1) {
      case DayPart.evening when hour < 12:
      case DayPart.noon when hour < 8:
        hour += 12;
      case DayPart.night when hour > 6 && hour < 12:
        hour += 12;
      case DayPart.night || DayPart.morning when hour == 12:
        hour = 0;
      case _:
    }
    out.add((
      start: part != null && part.$2 < m.start ? part.$2 : m.start,
      end: part != null && part.$3 > m.end ? part.$3 : m.end,
      time: hm(hour % 24, minute),
      sure: part != null || hour > 12,
    ));
  }
  return out;
}

/// „La opt, la două și la opt”: cine înșiră orele o face în ordinea zilei, deci 08:00, 14:00 și 20:00.
/// [clear] e fals când o oră rămâne îndoielnică: „la două”, spus singur, poate fi noaptea sau după-amiaza.
({List<String> times, bool clear}) inDayOrder(List<SpokenTime> spoken) {
  var before = -1, clear = true;
  final times = <String>[];
  for (final t in spoken) {
    final (h, m) = parseHm(t.time);
    var minutes = h * 60 + m;
    if (!t.sure && minutes <= before && minutes + 720 > before && minutes < 720) {
      minutes += 720;
    } else if (!t.sure && h > 0 && h < 6) {
      clear = false;
    }
    before = minutes;
    times.add(hm(minutes ~/ 60, minutes % 60));
  }
  return (times: sortTimes(times), clear: clear);
}

/// Cât de mult seamănă două cuvinte, 0–1. Dictarea scrie des „matopar” sau „mado par” în loc de „Madopar”.
double similarity(String a, String b) {
  if (a.isEmpty || b.isEmpty) return 0;
  if (a == b) return 1;
  var above = List<int>.generate(b.length + 1, (i) => i);
  for (var i = 0; i < a.length; i++) {
    final row = [i + 1];
    for (var j = 0; j < b.length; j++) {
      final changed = above[j] + (a[i] == b[j] ? 0 : 1);
      final missing = (above[j + 1] < row[j] ? above[j + 1] : row[j]) + 1;
      row.add(changed < missing ? changed : missing);
    }
    above = row;
  }
  return 1 - above.last / (a.length > b.length ? a.length : b.length);
}

/// Dintre [names], cele care seamănă cu ce s-a auzit, cel mai apropiat primul. Caută în bucăți de unul până la
/// trei cuvinte, pentru că dictarea rupe uneori numele. Numele scurte trebuie să fie exacte.
List<String> namesIn(String heard, Iterable<String> names, {double atLeast = 0.72}) {
  final words = foldSpeech(heard).split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  final pieces = {
    for (var n = 1; n <= 3; n++)
      for (var i = 0; i + n <= words.length; i++) words.sublist(i, i + n).join(),
  };
  final scored = <(String, double)>[];
  for (final name in names.toSet()) {
    final key = foldSpeech(name).replaceAll(' ', '');
    if (key.length < 2) continue;
    var best = pieces.any((p) => p.contains(key) && (key.length > 3 || p == key || RegExp('[^a-z0-9]').hasMatch(key))) ? 1.0 : 0.0;
    if (best < 1 && key.length > 4) {
      for (final piece in pieces) {
        final s = similarity(piece, key);
        if (s >= atLeast && s > best) best = s;
      }
    }
    if (best > 0) scored.add((name, best));
  }
  scored.sort((a, b) => b.$2.compareTo(a.$2));
  return [for (final (name, _) in scored) name];
}
