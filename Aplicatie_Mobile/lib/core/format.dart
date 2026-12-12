import 'package:intl/date_symbols.dart';
import 'package:intl/intl.dart';

import '../l10n/messages.dart';

/// Localized display formats used by the interface and PDF reports.
abstract final class Fmt {
  static String decimal(num value) => NumberFormat('0.0', UiMessages.language).format(value);

  static String hz(double hz) => hz <= 0 ? '—' : decimal(hz);

  /// Salutul după ora din zi, cu virgulă: deasupra numelui, pe ecranele de start.
  static String greeting(DateTime now) =>
      now.hour < 11 ? tr('Bună dimineața,') : (now.hour < 18 ? tr('Bună ziua,') : tr('Bună seara,'));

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
    if (m < 1) return '${d.inSeconds} s';
    if (m < 60) return '$m min';
    return '${d.inHours} h ${m % 60} min';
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
      UiMessages.language != 'ro' ? DateFormat.MMMd(UiMessages.language).format(t) : '${t.day} ${shortMonths[t.month - 1]}';

  /// „Azi, 09:14”, „Ieri, 20:30” sau „12 nov, 08:40”.
  static String dayAndTime(DateTime t, {DateTime? now}) {
    final today = _day(now ?? DateTime.now());
    final day = _day(t);
    final hm = time(t);
    if (day == today) return tr('Azi, {0}', [hm]);
    if (day == today.subtract(const Duration(days: 1))) return tr('Ieri, {0}', [hm]);
    return '${shortDate(t)}, $hm';
  }

  /// „joi, 12 nov · 09:14”
  static String longDate(DateTime t) => '${weekdays[t.weekday - 1]}, ${shortDate(t)} · ${time(t)}';

  /// „sâmbătă, 21 noiembrie”
  static String weekdayDate(DateTime t) => UiMessages.language != 'ro'
      ? DateFormat.MMMMEEEEd(UiMessages.language).format(t)
      : '${weekdays[t.weekday - 1]}, ${t.day} ${months[t.month - 1]}';

  static DateSymbols get symbols => DateFormat.EEEE(UiMessages.language).dateSymbols;

  static List<String> get weekdays => UiMessages.language == 'ro'
      ? const ['luni', 'marți', 'miercuri', 'joi', 'vineri', 'sâmbătă', 'duminică']
      : [...symbols.WEEKDAYS.skip(1), symbols.WEEKDAYS.first];
  static List<String> get months => UiMessages.language == 'ro'
      ? const [
          'ianuarie',
          'februarie',
          'martie',
          'aprilie',
          'mai',
          'iunie',
          'iulie',
          'august',
          'septembrie',
          'octombrie',
          'noiembrie',
          'decembrie',
        ]
      : symbols.MONTHS;

  static List<String> get shortMonths => UiMessages.language == 'ro'
      ? const ['ian', 'feb', 'mar', 'apr', 'mai', 'iun', 'iul', 'aug', 'sept', 'oct', 'nov', 'dec']
      : symbols.SHORTMONTHS;

  static List<String> weekdayLabels({bool narrow = false}) {
    if (UiMessages.language == 'ro') {
      return narrow ? const ['L', 'M', 'M', 'J', 'V', 'S', 'D'] : const ['L', 'Ma', 'Mi', 'J', 'V', 'S', 'D'];
    }
    final labels = narrow ? symbols.NARROWWEEKDAYS : symbols.SHORTWEEKDAYS;
    return [...labels.skip(1), labels.first];
  }

  static String fileStamp(DateTime t) => '${t.year}-${_two(t.month)}-${_two(t.day)}_${_two(t.hour)}-${_two(t.minute)}';

  static DateTime _day(DateTime t) => DateTime(t.year, t.month, t.day);
}
