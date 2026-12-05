// ignore_for_file: invalid_use_of_visible_for_testing_member
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:manusa_app/app.dart';
import 'package:manusa_app/data/db/app_database.dart';
import 'package:manusa_app/state/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Rulare manuală: flutter test tool/accessibility_preview_test.dart
/// Salvează capturi de verificare în screenshots/accessibility/.
void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    final loader = FontLoader('Atkinson');
    for (final weight in ['Regular', 'Medium', 'Bold', 'ExtraBold']) {
      loader.addFont(rootBundle.load('assets/fonts/AtkinsonHyperlegibleNext-$weight.ttf'));
    }
    await loader.load();
    for (final font in ['MaterialSymbolsRounded', 'MaterialSymbolsOutlined', 'MaterialSymbolsSharp']) {
      final icons = FontLoader('packages/material_symbols_icons/$font')
        ..addFont(rootBundle.load('packages/material_symbols_icons/lib/fonts/$font.ttf'));
      await icons.load();
    }
    await (FontLoader('MaterialIcons')..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });

  for (final sample in [
    (name: 'login', user: '', scale: 1.0, width: 390.0),
    (name: 'patient', user: 'p-ion', scale: 1.0, width: 390.0),
    (name: 'doctor', user: 'd-pavel', scale: 1.0, width: 390.0),
    (name: 'patient_large_text', user: 'p-ion', scale: 2.0, width: 320.0),
    (name: 'doctor_large_text', user: 'd-pavel', scale: 2.0, width: 320.0),
  ]) {
    testWidgets('preview ${sample.name}', (tester) async {
      SharedPreferences.setMockInitialValues({'dataSource': 0, 'onboardingDone': true, 'authUserId': sample.user, 'themeMode': 1});
      final prefs = await SharedPreferences.getInstance();
      final db = await tester.runAsync(() => AppDatabase.open(inMemoryDatabasePath, factory: databaseFactoryFfi));
      tester.view.physicalSize = Size(sample.width, 844);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = sample.scale;
      addTearDown(() {
        tester.view.reset();
        tester.platformDispatcher.clearAllTestValues();
      });
      final key = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: key,
          child: ProviderScope(
            overrides: [prefsProvider.overrideWithValue(prefs), databaseProvider.overrideWithValue(db!)],
            child: const ManusaApp(),
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 2));
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(tester.takeException(), isNull);
      final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      await tester.runAsync(() async {
        final rendered = await boundary.toImage(pixelRatio: 2);
        final bytes = await rendered.toByteData(format: ui.ImageByteFormat.png);
        File('screenshots/accessibility/${sample.name}.png')
          ..createSync(recursive: true)
          ..writeAsBytesSync(bytes!.buffer.asUint8List());
      });
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
      await tester.runAsync(db.close);
    });
  }
}
