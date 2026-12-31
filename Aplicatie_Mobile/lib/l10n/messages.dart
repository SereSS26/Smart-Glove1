import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show BuildContext, Locale, Localizations;
import 'package:intl/intl.dart';

import 'document_language.dart';

/// Catalogs contain only interface copy. Arguments (names, notes, numbers)
/// are inserted after lookup and never used as translation input.
abstract final class UiMessages {
  static const names = <String, String>{
    'ro': 'Română',
    'en': 'English',
    'fr': 'Français',
    'de': 'Deutsch',
    'zh': '简体中文',
    'ja': '日本語',
    'ar': 'العربية',
    'hu': 'Magyar',
  };

  static const scriptFonts = {'zh': 'NotoSansSC', 'ja': 'NotoSansJP', 'ar': 'NotoSansArabic'};

  static Locale localeFor(String code) => code == 'zh' ? const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans') : Locale(code);

  static String language = 'ro';
  static String get fontFamily => scriptFonts[language] ?? 'Atkinson';
  static Map<String, String> _catalog = const {};
  static int _request = 0;

  static Future<bool> load(String code) async {
    if (!names.containsKey(code)) return false;
    final request = ++_request;
    final catalog = code == 'ro'
        ? const <String, String>{}
        : Map<String, String>.from(jsonDecode(await rootBundle.loadString('assets/l10n/$code.json')) as Map);
    if (request != _request) return false;
    _catalog = catalog;
    language = code;
    Intl.defaultLocale = code;
    // Toate cifrele din aplicație sunt 0–9; și datele în arabă le folosesc pe aceleași.
    DateFormat.useNativeDigitsByDefaultFor('ar', false);
    setDocumentLanguage(code);
    return true;
  }
}

final _argument = RegExp(r'\{(\d+)\}');

String tr(String message, [List<Object?> args = const []]) {
  final template = UiMessages._catalog[message] ?? message;
  if (args.isEmpty) return template;
  return template.replaceAllMapped(_argument, (match) => '${args[int.parse(match[1]!)]}');
}

/// Un nume cu litere latine (o persoană, un medicament) urmat de un număr. În arabă, semnul invizibil de la capăt
/// ține numărul lângă cuvântul de după el; altfel „1 comprimat” s-ar rupe de o parte și de alta a numelui.
String latin(String name) => UiMessages.language == 'ar' ? '$name\u200F' : name;

/// O cifră cu unitatea ei latină („3,2/s”): și în arabă se citește de la stânga la dreapta.
String ltr(String value) => UiMessages.language == 'ar' ? '\u2066$value\u2069' : value;

typedef MessageLookup = String Function(String message, [List<Object?> args]);

/// Registers the widget with Flutter's locale, including constant child widgets.
MessageLookup translationsOf(BuildContext context) {
  Localizations.localeOf(context);
  return tr;
}
