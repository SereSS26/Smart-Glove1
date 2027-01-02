import 'package:intl/date_symbols.dart';
import 'package:intl/intl.dart';

import '../l10n/messages.dart';

/// Localized display formats used by the interface and PDF reports.
abstract final class Fmt {
  static String decimal(num value) => fixed(value, 1);

  /// Număr cu [decimals] zecimale, cu separatorul limbii alese.
  static String fixed(num value, int decimals) =>
      NumberFormat(decimals == 0 ? '0' : '0.${'0' * decimals}', UiMessages.language).format(value);

  static String hz(double hz) => hz <= 0 ? '—' : decimal(hz);

  /// Salutul după ora din zi, cu virgulă: deasupra numelui, pe ecranele de start.
  static String greeting(DateTime now) => now.hour < 11 ? tr('Bună dimineața,') : (now.hour < 18 ? tr('Bună ziua,') : tr('Bună seara,'));

  /// Cantități de medicament: 1, ½, 1½, ¼, 2,5 → „1”, „½”, „1½”, „¼”, „2,5”.
  static String qty(double v) {
    final whole = v.floor();
    final frac = ((v - whole) * 100).round();
    final w = whole == 0 ? '' : '$whole';
    return switch (frac) {
      0 => '$whole',
      50 => '$w½',
      25 => '$w¼',
      75 => '$w¾',
      _ => NumberFormat('0.##', UiMessages.language).format(v),
    };
  }

  /// Stocul: „12”, „27,5”.
  static String stock(double v) => v == v.roundToDouble() ? '${v.round()}' : decimal(v);

  static String duration(Duration d) {
    final m = d.inMinutes;
    if (m < 1) return tr('{0} s', [d.inSeconds]);
    if (m < 60) return tr('{0} min', [m]);
    return tr('{0} h {1} min', [d.inHours, m % 60]);
  }

  /// 04:12 (sau 1:05:12 peste o oră)
  static String clock(Duration d) {
    final m = (d.inHours > 0 ? d.inMinutes % 60 : d.inMinutes).toString().padLeft(2, '0');
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return d.inHours > 0 ? '${d.inHours}:$m:$s' : '$m:$s';
  }

  static String time(DateTime t) => '${_two(t.hour)}:${_two(t.minute)}';

  static String _two(int v) => v.toString().padLeft(2, '0');

  /// „12 nov”
  static String shortDate(DateTime t) =>
      UiMessages.language != 'ro' ? DateFormat.MMMd(UiMessages.language).format(t) : '${t.day} ${_shortMonths[t.month - 1]}';

  /// „12 nov 2026”
  static String fullDate(DateTime t) =>
      UiMessages.language != 'ro' ? DateFormat.yMMMd(UiMessages.language).format(t) : '${shortDate(t)} ${t.year}';

  /// „Azi, 09:14”, „Ieri, 20:30” sau „12 nov, 08:40”.
  static String dayAndTime(DateTime t, {DateTime? now}) {
    final today = _day(now ?? DateTime.now());
    final day = _day(t);
    final hm = time(t);
    if (day == today) return tr('Azi, {0}', [hm]);
    if (day == DateTime(today.year, today.month, today.day - 1)) return tr('Ieri, {0}', [hm]);
    final separator = switch (UiMessages.language) {
      'zh' || 'ja' || 'hu' => ' ',
      'ar' => '، ',
      _ => ', ',
    };
    return '${shortDate(t)}$separator$hm';
  }

  /// „joi, 12 nov · 09:14”
  static String longDate(DateTime t) {
    final weekday = weekdays[t.weekday - 1];
    final day = switch (UiMessages.language) {
      'zh' || 'ja' || 'hu' => weekdayDate(t),
      'fr' => '$weekday ${shortDate(t)}',
      _ => '$weekday, ${shortDate(t)}',
    };
    return '$day · ${time(t)}';
  }

  /// „12 noiembrie”
  static String dayMonth(DateTime t) => DateFormat.MMMMd(UiMessages.language).format(t);

  /// „12 – 18 noiembrie” sau „28 decembrie – 3 ianuarie”
  static String dayRange(DateTime from, DateTime to) {
    if (from.month != to.month) return '${dayMonth(from)} – ${dayMonth(to)}';
    return switch (UiMessages.language) {
      'en' => '${dayMonth(from)} – ${to.day}',
      'hu' => '${dayMonth(from)} – ${to.day}.',
      'zh' || 'ja' => '${dayMonth(from)} – ${to.day}日',
      'de' => '${from.day}. – ${dayMonth(to)}',
      _ => '${from.day} – ${dayMonth(to)}',
    };
  }

  /// „Noiembrie 2026”
  static String monthYear(DateTime t) => toBeginningOfSentenceCase(DateFormat.yMMMM(UiMessages.language).format(t));

  /// „sâmbătă, 21 noiembrie”; cu [year], și anul.
  static String weekdayDate(DateTime t, {bool year = false}) =>
      (year ? DateFormat.yMMMMEEEEd(UiMessages.language) : DateFormat.MMMMEEEEd(UiMessages.language)).format(t);

  static DateSymbols get symbols => DateFormat.EEEE(UiMessages.language).dateSymbols;

  static List<String> get weekdays => UiMessages.language == 'ro'
      ? const ['luni', 'marți', 'miercuri', 'joi', 'vineri', 'sâmbătă', 'duminică']
      : [...symbols.WEEKDAYS.skip(1), symbols.WEEKDAYS.first];
  static const _shortMonths = ['ian', 'feb', 'mar', 'apr', 'mai', 'iun', 'iul', 'aug', 'sept', 'oct', 'nov', 'dec'];

  static List<String> weekdayLabels({bool narrow = false}) {
    if (UiMessages.language == 'ro') {
      return narrow ? const ['L', 'M', 'M', 'J', 'V', 'S', 'D'] : const ['L', 'Ma', 'Mi', 'J', 'V', 'S', 'D'];
    }
    final labels = narrow ? symbols.NARROWWEEKDAYS : symbols.SHORTWEEKDAYS;
    return [...labels.skip(1), labels.first];
  }

  /// Textul fără majuscule și fără semnele literelor: „Ștefan” se găsește și scris „stefan”, iar în listă stă la S.
  static String plain(String text) {
    const from = 'ăâîșşțţáàäçéèêëíïóôöőúùûüűñœæ', to = 'aaissttaaaceeeeiioooouuuuunoa';
    final out = StringBuffer();
    for (final c in text.toLowerCase().trim().replaceAll(RegExp(r'\s+'), ' ').split('')) {
      final at = from.indexOf(c);
      out.write(at < 0 ? c : to[at]);
    }
    return out.toString();
  }

  static String fileStamp(DateTime t) => '${t.year}-${_two(t.month)}-${_two(t.day)}_${_two(t.hour)}-${_two(t.minute)}';

  static DateTime _day(DateTime t) => DateTime(t.year, t.month, t.day);
}
