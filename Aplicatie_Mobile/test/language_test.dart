import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:manusa_app/app.dart';
import 'package:manusa_app/core/contract.dart';
import 'package:manusa_app/core/format.dart';
import 'package:manusa_app/core/tests.dart';
import 'package:manusa_app/core/theme.dart';
import 'package:manusa_app/data/db/app_database.dart';
import 'package:manusa_app/data/medications.dart';
import 'package:manusa_app/data/motor_state.dart';
import 'package:manusa_app/data/safety_event.dart';
import 'package:manusa_app/features/assistant/assistant_widgets.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:manusa_app/l10n/language_picker.dart';
import 'package:manusa_app/l10n/messages.dart';
import 'package:manusa_app/services/period_days.dart';
import 'package:manusa_app/services/tapping.dart';
import 'package:manusa_app/state/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('all translation catalogs preserve every message and argument', () async {
    final arguments = RegExp(r'\{\d+\}');
    List<String> slots(String s) => arguments.allMatches(s).map((m) => m[0]!).toList()..sort();
    Map<String, String>? baseline;
    for (final code in UiMessages.names.keys.where((v) => v != 'ro')) {
      final text = await rootBundle.loadString('assets/l10n/$code.json');
      final catalog = Map<String, String>.from(jsonDecode(text) as Map);
      baseline ??= catalog;
      expect(catalog.keys.toSet(), baseline.keys.toSet(), reason: code);
      for (final entry in catalog.entries) {
        expect(entry.value.trim(), isNotEmpty, reason: '$code / ${entry.key}');
        expect(slots(entry.value), slots(entry.key), reason: '$code / ${entry.key}');
      }
    }
  });

  test('în română, de la 20 în sus numărul cere „de”; unul singur se scrie la singular', () async {
    String days(Object? n) => tr('{0} zile', [n]);
    expect(
      [
        for (final n in [2, 19, 20, 27, 100, 101, 119, 120]) days(n),
      ],
      [
        '2 zile', '19 zile', '20 de zile', '27 de zile', '100 de zile', '101 zile', '119 zile', '120 de zile', //
      ],
    );
    expect(tr('{0} bucăți', ['27,5']), '27,5 bucăți');
    expect(tr('{0}, {1} ani', ['Ion', 68]), 'Ion, 68 de ani');
    expect(tr('Luate: {0} din {1}', [20, 30]), 'Luate: 20 din 30');
    expect([tapCount(1), tapCount(7), tapCount(58)], ['o atingere', '7 atingeri', '58 de atingeri']);
    expect([moreAlerts(1), moreAlerts(3)], ['și încă o sesiune cu alerte', 'și încă 3 sesiuni cu alerte']);
    addTearDown(() => UiMessages.load('ro'));
    await UiMessages.load('en');
    expect(days(27), '27 days');
    await UiMessages.load('hu');
    final two = Medication(name: 'Madopar', dose: 2, createdAt: DateTime(2026));
    expect(two.doseLong, '2 tabletta', reason: 'în maghiară, după număr stă singularul');
  });

  test('fiecare text din cod are traducere în toate limbile', () {
    final catalog = (jsonDecode(File('assets/l10n/en.json').readAsStringSync()) as Map).keys.toSet();
    final literal = RegExp(r"'((?:[^'\\]|\\.)*)'");
    String joined(String literals) =>
        literal.allMatches(literals).map((m) => m[1]!.replaceAll(r'\n', '\n').replaceAllMapped(RegExp(r'\\(.)'), (e) => e[1]!)).join();
    // Constantele din strings.dart se traduc la afișare: tr(S.nume).
    final constants = {
      for (final m in RegExp(
        r"static const (\w+) =\s*((?:'(?:[^'\\]|\\.)*'\s*)+);",
      ).allMatches(File('lib/core/strings.dart').readAsStringSync()))
        m[1]!: joined(m[2]!),
    };
    final missing = <String>{};
    for (final file in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
      final source = file.readAsStringSync();
      final texts = [
        for (final m in RegExp(r"(?:\btr|translationsOf\(context\))\(\s*((?:'(?:[^'\\$]|\\.)*'\s*)+)").allMatches(source)) joined(m[1]!),
        for (final m in RegExp(r'\btr\(S\.(\w+)').allMatches(source)) ?constants[m[1]],
      ];
      missing.addAll([
        for (final text in texts)
          if (text.contains(RegExp('[a-zA-Z]')) && !catalog.contains(text)) '${file.path}: $text',
      ]);
    }
    expect(missing, isEmpty);
  });

  test('numele ținute în enumerări au și ele traducere', () {
    final catalog = (jsonDecode(File('assets/l10n/en.json').readAsStringSync()) as Map).keys.toSet();
    // În română, textul afișat e chiar cheia din catalog.
    final names = {
      for (final t in TestKind.values) ...{t.title, t.instruction},
      for (final o in SafetyOutcome.values) o.label,
      for (final s in HandState.values) s.label,
      for (final s in MotorStateKind.values) ...{s.label, s.shortLabel},
      for (final f in MedForm.values) ...{f.label, f.short, f.plural},
      for (final s in Severity.values) s.label,
      for (final e in AssistantExample.values) ...{e.title, e.phrase},
      // Cum te simți după un test: ajung în nota sesiunii.
      ...{'bine', 'așa și așa', 'rău'},
    };
    expect(names.difference(catalog).where((n) => n.contains(RegExp('[a-z]{3}'))), isEmpty);
  });

  test('fontul arab are singur și literele latine: în PDF, un al doilea font ar dezlega literele', () {
    final needed = {
      ..._characters('assets/fonts/Inter-Regular.ttf'),
      ...(jsonDecode(File('assets/l10n/ar.json').readAsStringSync()) as Map).values.join().runes.where((c) => c > 0x20),
      for (var linked = 0xFE80; linked <= 0xFEFC; linked++) linked,
    };
    for (final name in ['NotoSansArabic', 'NotoSansArabic-Bold']) {
      final missing = needed.difference(_characters('assets/fonts/scripts/$name.ttf'));
      expect(missing.map(String.fromCharCode), isEmpty, reason: '$name: rulează tool/subset_fonts.py');
    }
  });

  test('fonturile aplicației conțin fiecare caracter din traduceri', () {
    final latin = _characters('assets/fonts/Inter-Regular.ttf');
    for (final code in UiMessages.names.keys.where((v) => v != 'ro')) {
      final script = UiMessages.scriptFonts[code];
      final known = {...latin, if (script != null) ..._characters('assets/fonts/scripts/$script.ttf')};
      final texts = (jsonDecode(File('assets/l10n/$code.json').readAsStringSync()) as Map).values.join();
      final missing = {
        for (final rune in texts.runes)
          if (rune > 0x20 && !known.contains(rune)) String.fromCharCode(rune),
      };
      expect(missing, isEmpty, reason: '$code: rulează tool/subset_fonts.py');
    }
  });

  test('a name or note is inserted verbatim even if it matches an interface key', () async {
    await UiMessages.load('en');
    addTearDown(() => UiMessages.load('ro'));
    expect(tr('Notă: {0}', ['Istoric {0}']), contains('Istoric {0}'));
  });

  testWidgets('all languages switch on the login screen and the preference survives reopening', (tester) async {
    await UiMessages.load('ro');
    addTearDown(() => UiMessages.load('ro'));
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    sqfliteFfiInit();
    final db = await tester.runAsync(() => AppDatabase.open(inMemoryDatabasePath, factory: databaseFactoryFfi));

    await tester.pumpWidget(
      ProviderScope(overrides: [prefsProvider.overrideWithValue(prefs), databaseProvider.overrideWithValue(db!)], child: const ManusaApp()),
    );
    await tester.pumpAndSettle();
    expect(find.text('Smart Glove'), findsOneWidget);
    for (final code in ['en', 'fr', 'de', 'zh', 'ja', 'ar', 'hu', 'ro']) {
      final picker = find.byType(LanguagePicker);
      await tester.ensureVisible(picker);
      await tester.tap(picker);
      await tester.pumpAndSettle();
      final option = find.widgetWithText(ListTile, UiMessages.names[code]!);
      await Scrollable.ensureVisible(tester.element(option), alignment: 0.5);
      await tester.pumpAndSettle();
      await tester.tap(option);
      await tester.pumpAndSettle();
      // Asset bundles may decode larger catalogs on a platform isolate.
      for (var attempt = 0; prefs.getString('ui.language') != code && attempt < 30; attempt++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
        await tester.pump(const Duration(milliseconds: 40));
      }
      await tester.pumpAndSettle();
      expect(prefs.getString('ui.language'), code);
      expect(Localizations.localeOf(tester.element(picker)).toLanguageTag(), code == 'zh' ? 'zh-Hans' : code);
      expect(find.text(tr('Monitorizarea mâinii, pas cu pas')), findsOneWidget);
      expect(find.text(tr('Intră')), findsOneWidget);
      expect(Directionality.of(tester.element(picker)), code == 'ar' ? TextDirection.rtl : TextDirection.ltr);
    }
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(db.close);
  });

  test('measured rates use the decimal separator of the selected language', () async {
    addTearDown(() => UiMessages.load('ro'));
    for (final entry in {'ro': '1,9', 'ja': '1.9', 'en': '1.9', 'fr': '1,9'}.entries) {
      await UiMessages.load(entry.key);
      expect(Fmt.decimal(1.9), entry.value);
    }
  });

  testWidgets('în arabă, datele au aceleași cifre ca restul ecranului, iar „/s” rămâne după număr', (tester) async {
    await tester.runAsync(() => UiMessages.load('ar'));
    addTearDown(() => UiMessages.load('ro'));
    await tester.pumpWidget(
      MaterialApp(
        locale: UiMessages.localeFor('ar'),
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        supportedLocales: const [Locale('ar')],
        home: const SizedBox(),
      ),
    );
    expect(Fmt.dayMonth(DateTime(2026, 12, 28)), startsWith('28 '));
    expect(ltr('3.2/s'), '\u20663.2/s\u2069');
  });

  test('the saved language can be restored before the widget tree is created', () async {
    SharedPreferences.setMockInitialValues({'ui.language': 'en'});
    final saved = (await SharedPreferences.getInstance()).getString('ui.language')!;
    await UiMessages.load(saved);
    addTearDown(() => UiMessages.load('ro'));
    expect(tr('Intră'), 'Sign in');
  });
}

/// Caracterele pe care le poate desena un font TrueType (tabelul „cmap”, formatele 4 și 12).
Set<int> _characters(String path) {
  final data = ByteData.sublistView(File(path).readAsBytesSync());
  int tableOffset(String tag) {
    for (var i = 0; i < data.getUint16(4); i++) {
      final record = 12 + i * 16;
      if (String.fromCharCodes([for (var c = 0; c < 4; c++) data.getUint8(record + c)]) == tag) return data.getUint32(record + 8);
    }
    throw StateError('$path: fără tabelul $tag');
  }

  final cmap = tableOffset('cmap');
  final characters = <int>{};
  for (var i = 0; i < data.getUint16(cmap + 2); i++) {
    final sub = cmap + data.getUint32(cmap + 4 + i * 8 + 4);
    switch (data.getUint16(sub)) {
      case 4:
        final segments = data.getUint16(sub + 6);
        for (var s = 0; s < segments; s += 2) {
          final end = data.getUint16(sub + 14 + s), start = data.getUint16(sub + 16 + segments + s);
          if (end != 0xFFFF) characters.addAll([for (var c = start; c <= end; c++) c]);
        }
      case 12:
        for (var g = 0; g < data.getUint32(sub + 12); g++) {
          final group = sub + 16 + g * 12;
          characters.addAll([for (var c = data.getUint32(group); c <= data.getUint32(group + 4); c++) c]);
        }
    }
  }
  return characters;
}
