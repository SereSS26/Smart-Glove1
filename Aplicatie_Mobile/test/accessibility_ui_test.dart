import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:manusa_app/auth/auth.dart';
import 'package:manusa_app/core/theme.dart';
import 'package:manusa_app/features/auth/login_screen.dart';
import 'package:manusa_app/state/providers.dart';
import 'package:manusa_app/ui/ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUpAll(() async {
    final loader = FontLoader('Atkinson');
    for (final weight in ['Regular', 'Medium', 'Bold', 'ExtraBold']) {
      loader.addFont(rootBundle.load('assets/fonts/AtkinsonHyperlegibleNext-$weight.ttf'));
    }
    await loader.load();
  });

  Future<void> pumpSmall(WidgetTester tester, Widget child, {double scale = 2}) async {
    tester.view.physicalSize = const Size(320, 740);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(() {
      tester.view.reset();
      tester.platformDispatcher.clearAllTestValues();
    });
    AppColors.use(Brightness.light);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Scaffold(body: SingleChildScrollView(child: child)),
      ),
    );
  }

  testWidgets('alegerile păstrează textul 200 % și țintele de 56 pe telefon de 320 px', (tester) async {
    await pumpSmall(
      tester,
      Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            ChoiceTiles<int>(
              options: const [
                Choice(0, 'Bluetooth', icon: Icons.bluetooth),
                Choice(1, 'Demo', icon: Icons.science),
              ],
              selected: 0,
              onChanged: (_) {},
            ),
            const SizedBox(height: 16),
            AppSegmented<int>(
              options: const [Choice(0, 'Prezentare'), Choice(1, 'Sesiuni'), Choice(2, 'Medicație')],
              selected: 0,
              height: 46,
              onChanged: (_) {},
            ),
          ],
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.byType(FittedBox), findsNothing);
    final targets = find.byType(InkWell);
    for (final element in targets.evaluate()) {
      final size = tester.getSize(find.byWidget(element.widget));
      expect(size.height, greaterThanOrEqualTo(AppSizes.touchTarget));
      expect(size.width, greaterThanOrEqualTo(AppSizes.touchTarget));
    }
    expect(tester.getTopLeft(find.text('Medicație')).dy, greaterThan(tester.getTopLeft(find.text('Prezentare')).dy));
  });

  testWidgets('acțiunea principală ignoră apăsările duplicate și se poate apăsa din nou după 650 ms', (tester) async {
    var count = 0;
    await pumpSmall(tester, GradientButton(label: 'Pornește', onPressed: () => count++));
    final button = find.byType(FilledButton);
    expect(tester.getSize(button).height, greaterThanOrEqualTo(64));
    await tester.tap(button);
    await tester.tap(button);
    expect(count, 1);
    await tester.pump(const Duration(milliseconds: 700));
    await tester.tap(button);
    expect(count, 2);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('autentificarea se derulează fără depășiri la 320 px și text 200 %', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    tester.view.physicalSize = const Size(320, 740);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(() {
      tester.view.reset();
      tester.platformDispatcher.clearAllTestValues();
    });
    AppColors.use(Brightness.light);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [prefsProvider.overrideWithValue(prefs), authRepositoryProvider.overrideWithValue(HardcodedAuth(prefs))],
        child: MaterialApp(theme: buildTheme(Brightness.light), home: const LoginScreen()),
      ),
    );
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.text('Medic'));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.widgetWithText(OutlinedButton, 'Medic')).height, greaterThanOrEqualTo(56));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('metricile se așază vertical cu text mare, iar mâna anunță doar cei doi senzori', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpSmall(
      tester,
      const Padding(
        padding: EdgeInsets.all(16),
        child: Column(
          children: [
            MetricGrid(
              children: [
                MetricTile(label: 'Media indicelui', value: '45'),
                MetricTile(label: 'Sesiuni', value: '12'),
              ],
            ),
            LiveHand(fingers: [20, 35]),
          ],
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(tester.getTopLeft(find.text('Sesiuni')).dy, greaterThan(tester.getBottomLeft(find.text('Media indicelui')).dy));
    expect(find.bySemanticsLabel('Mâna: degetul mare 20 la sută, arătătorul 35 la sută'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('necalibrat')), findsNothing);
    semantics.dispose();
  });

  test('contrastul textului principal, secundar și butoanelor depășește 4,5:1', () {
    double contrast(Color a, Color b) {
      final x = a.computeLuminance(), y = b.computeLuminance();
      return x > y ? (x + .05) / (y + .05) : (y + .05) / (x + .05);
    }

    for (final p in [AppPalette.light, AppPalette.dark]) {
      expect(contrast(p.text, p.background), greaterThanOrEqualTo(4.5));
      expect(contrast(p.textMuted, p.surface), greaterThanOrEqualTo(4.5));
      expect(contrast(p.onAccent, p.accent), greaterThanOrEqualTo(4.5));
    }
  });
}
