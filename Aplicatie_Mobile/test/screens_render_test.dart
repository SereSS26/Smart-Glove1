import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:manusa_app/app.dart';
import 'package:manusa_app/core/theme.dart';
import 'package:manusa_app/data/db/app_database.dart';
import 'package:manusa_app/features/calibrate/calibrate_screen.dart';
import 'package:manusa_app/features/connect/connect_screen.dart';
import 'package:manusa_app/features/history/charts.dart';
import 'package:manusa_app/features/settings/account_widgets.dart';
import 'package:manusa_app/features/settings/info_screens.dart';
import 'package:manusa_app/features/summary/topic_bar.dart';
import 'package:manusa_app/state/providers.dart';
import 'package:manusa_app/ui/ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'helpers.dart' show loadFonts;

/// Lasă interogările bazei (care rulează în timp real, nu în timpul simulat al testului) să se termine.
Future<void> settleDb(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// Ecranul principal se desenează fără erori pe ambele teme și cu textul mărit la 130 %.
void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    // Fontul real al aplicației; fără el, testul folosește un font de test mai lat și raportează depășiri false.
    await loadFonts();
  });

  Future<void> pumpApp(
    WidgetTester tester, {
    required Brightness brightness,
    double textScale = 1,
    Size physicalSize = const Size(1080, 2400),
    double pixelRatio = 2.625,
    FakeViewPadding padding = FakeViewPadding.zero,
  }) async {
    SharedPreferences.setMockInitialValues({
      'source': 'demo',
      'onboardingDone': true,
      'authUserId': 'p-ion',
      'appearance': brightness.name,
    });
    final prefs = await SharedPreferences.getInstance();
    final db = await tester.runAsync(() => AppDatabase.open(inMemoryDatabasePath, factory: databaseFactoryFfi));
    tester.view.physicalSize = physicalSize;
    tester.view.devicePixelRatio = pixelRatio;
    tester.view.padding = padding;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(() {
      tester.view.reset();
      tester.platformDispatcher.clearAllTestValues();
    });
    await tester.pumpWidget(
      ProviderScope(overrides: [prefsProvider.overrideWithValue(prefs), databaseProvider.overrideWithValue(db!)], child: const ManusaApp()),
    );
    // Simulatorul se conectează în 0,4 s, apoi trimite pachete.
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    await settleDb(tester);
  }

  /// Pagina cu mâna, din rândul de sus al Rezumatului.
  Future<void> openTremor(WidgetTester tester) async {
    await tester.tap(find.descendant(of: find.byType(TopicBar), matching: find.text('Tremor')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
  }

  for (final brightness in Brightness.values) {
    testWidgets('pagina Tremor se desenează curat pe tema ${brightness.name}', (tester) async {
      await pumpApp(tester, brightness: brightness);
      await openTremor(tester);
      expect(tester.takeException(), isNull);
      expect(find.text('Pornește o sesiune'), findsOneWidget);
      // Mâna cu indicele în palmă, iar sub ea cele două degete măsurate.
      expect(find.byType(HeroHand), findsOneWidget);
      expect(find.text('Degetul mare'), findsOneWidget);
      expect(find.text('Arătătorul'), findsOneWidget);
      expect(Theme.of(tester.element(find.byType(Scaffold).first)).brightness, brightness);
      expect(AppColors.background, (brightness == Brightness.dark ? AppPalette.dark : AppPalette.light).background);
      await tester.tap(find.text('Istoric').last);
      await tester.pump(const Duration(milliseconds: 500));
      await settleDb(tester);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('tema se schimbă pe loc, pe toate filele deja deschise, și urmează telefonul la „Sistem”', (tester) async {
    await pumpApp(tester, brightness: Brightness.light);
    for (final tab in ['Istoric', 'Explorează']) {
      await tester.tap(find.text(tab).last);
      await tester.pump(const Duration(milliseconds: 300));
    }
    await tester.tap(find.byType(Avatar).first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    Color title() =>
        tester.widget<RichText>(find.descendant(of: find.text('Setări').first, matching: find.byType(RichText)).first).text.style!.color!;
    expect(title(), AppPalette.light.text);
    await tester.scrollUntilVisible(find.text('Întunecată'), 300, scrollable: find.byType(Scrollable).last);
    await tester.ensureVisible(find.text('Întunecată'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Întunecată'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(AppColors.isDark, isTrue);
    // Cardurile iau culorile direct din paletă, deci trebuie redesenate și ele.
    final cards = tester.widgetList<Material>(find.descendant(of: find.byType(SettingsGroup), matching: find.byType(Material)));
    expect(cards.map((m) => m.color), contains(AppPalette.dark.surface));
    expect(cards.map((m) => m.color), isNot(contains(AppPalette.light.surface)));

    await tester.tap(find.text('Sistem'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(AppColors.isDark, isFalse);
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    await tester.pump(const Duration(milliseconds: 300));
    expect(AppColors.isDark, isTrue);
    expect(tester.takeException(), isNull);
  });

  // Cerința lui Artur: ce contează se vede fără derulare, pe telefoanele obișnuite, cu textul la mărimea normală.
  final phones = <String, (Size, double, FakeViewPadding)>{
    'iPhone 14 Pro': (const Size(1179, 2556), 3, const FakeViewPadding(top: 59 * 3, bottom: 34 * 3)),
    'Pixel 8': (const Size(1080, 2400), 2.625, const FakeViewPadding(top: 24 * 2.625, bottom: 24 * 2.625)),
  };
  for (final MapEntry(key: phone, value: (size, ratio, padding)) in phones.entries) {
    testWidgets('mâna, concluzia și butonul de pornire se văd fără derulare pe $phone', (tester) async {
      await pumpApp(tester, brightness: Brightness.light, physicalSize: size, pixelRatio: ratio, padding: padding);
      await openTremor(tester);
      expect(tester.takeException(), isNull);
      expect(find.byType(HeroHand).hitTestable(), findsOneWidget);
      expect(find.byType(CapsuleChart).hitTestable(), findsOneWidget);
      final button = tester.getRect(find.text('Pornește o sesiune'));
      expect(find.text('Pornește o sesiune').hitTestable(), findsOneWidget);
      expect(button.bottom, lessThan(tester.getRect(find.byType(Glass).last).top), reason: 'butonul nu stă sub bara de file');
    });
  }

  // La fel și în Istoric: perioada, media ei și tot graficul.
  for (final MapEntry(key: phone, value: (size, ratio, padding)) in phones.entries) {
    testWidgets('media și graficul din Istoric se văd fără derulare pe $phone', (tester) async {
      await pumpApp(tester, brightness: Brightness.light, physicalSize: size, pixelRatio: ratio, padding: padding);
      await tester.tap(find.text('Istoric').last);
      for (var i = 0; i < 20 && find.text('Media săptămânii').evaluate().isEmpty; i++) {
        await settleDb(tester);
      }
      expect(find.text('Media săptămânii'), findsOneWidget);
      expect(tester.takeException(), isNull);
      final chart = tester.getRect(find.byType(IndexBarChart));
      expect(chart.bottom, lessThan(tester.getRect(find.byType(Glass).last).top), reason: 'graficul nu stă sub bara de file');
    });
  }

  testWidgets('pagina Tremor cu text mărit la 130 % nu are erori de așezare', (tester) async {
    await pumpApp(tester, brightness: Brightness.light, textScale: 1.3);
    await openTremor(tester);
    expect(tester.takeException(), isNull);
    expect(find.text('Pornește o sesiune'), findsOneWidget);
  });

  // Fiecare ecran, deschis peste cel principal, pe ambele teme și cu text mărit.
  final screens = <String, Widget Function()>{
    'Calibrare': () => const CalibrateScreen(),
    'Conectare': () => const ConnectScreen(),
    'Instrucțiuni': () => const InstructionsScreen(),
    'Despre': () => const AboutScreen(),
  };
  for (final b in Brightness.values) {
    for (final scale in [1.0, 1.3]) {
      testWidgets('toate ecranele se desenează (${b.name}, text ${(scale * 100).round()} %)', (tester) async {
        await pumpApp(tester, brightness: b, textScale: scale);
        for (final tab in ['Istoric', 'Explorează', 'Rezumat']) {
          await tester.tap(find.text(tab).last);
          await tester.pump(const Duration(milliseconds: 300));
          expect(tester.takeException(), isNull, reason: tab);
        }
        final navigator = tester.state<NavigatorState>(find.byType(Navigator).first);
        for (final entry in screens.entries) {
          navigator.push(MaterialPageRoute<void>(builder: (_) => entry.value()));
          await tester.pump(const Duration(milliseconds: 600));
          expect(tester.takeException(), isNull, reason: entry.key);
          navigator.pop();
          await tester.pump(const Duration(milliseconds: 600));
        }
        // Sesiunea: pornită din pagina Tremor.
        await openTremor(tester);
        await tester.ensureVisible(find.text('Pornește o sesiune'));
        await tester.pump();
        await tester.tap(find.text('Pornește o sesiune'));
        await tester.pump(const Duration(milliseconds: 600));
        await tester.pump(const Duration(seconds: 1));
        expect(find.text('Ce verificăm azi?'), findsOneWidget);
        expect(tester.takeException(), isNull, reason: 'Alegerea testului');
        await tester.scrollUntilVisible(find.text('Înregistrare liberă'), 200, scrollable: find.byType(Scrollable).last);
        await tester.pump();
        await tester.tap(find.text('Înregistrare liberă'));
        // Baza de date lucrează asincron real; îi lăsăm timp în afara ceasului simulat.
        for (var i = 0; i < 15 && find.text('Oprește sesiunea').evaluate().isEmpty; i++) {
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
          await tester.pump(const Duration(milliseconds: 200));
        }
        expect(find.text('Oprește sesiunea').hitTestable(), findsOneWidget, reason: 'butonul de oprire e mereu la vedere');
        expect(tester.takeException(), isNull, reason: 'Sesiune');
      });
    }
  }

  testWidgets('prima pornire se desenează cu text mărit', (tester) async {
    SharedPreferences.setMockInitialValues({'authUserId': 'p-ion'});
    final prefs = await SharedPreferences.getInstance();
    final db = await tester.runAsync(() => AppDatabase.open(inMemoryDatabasePath, factory: databaseFactoryFfi));
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(() {
      tester.view.reset();
      tester.platformDispatcher.clearAllTestValues();
    });
    await tester.pumpWidget(
      ProviderScope(overrides: [prefsProvider.overrideWithValue(prefs), databaseProvider.overrideWithValue(db!)], child: const ManusaApp()),
    );
    await tester.pump();
    expect(find.text('Bun venit'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
