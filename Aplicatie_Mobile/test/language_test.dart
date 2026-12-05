import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:manusa_app/app.dart';
import 'package:manusa_app/core/format.dart';
import 'package:manusa_app/data/db/app_database.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:manusa_app/l10n/language_picker.dart';
import 'package:manusa_app/l10n/messages.dart';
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

  test('the saved language can be restored before the widget tree is created', () async {
    SharedPreferences.setMockInitialValues({'ui.language': 'en'});
    final saved = (await SharedPreferences.getInstance()).getString('ui.language')!;
    await UiMessages.load(saved);
    addTearDown(() => UiMessages.load('ro'));
    expect(tr('Intră'), 'Sign in');
  });
}
