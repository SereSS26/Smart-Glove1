import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:manusa_app/core/theme.dart';
import 'package:manusa_app/features/auth/login_screen.dart';
import 'package:manusa_app/state/providers.dart';
import 'package:manusa_app/ui/ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers.dart';

void main() {
  setUpAll(loadFonts);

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

  testWidgets('textul butonului principal e alb pe ambele teme, și pe roșu', (tester) async {
    addTearDown(() => AppColors.use(Brightness.light));
    for (final brightness in Brightness.values) {
      for (final danger in [false, true]) {
        AppColors.use(brightness);
        await tester.pumpWidget(
          MaterialApp(
            key: UniqueKey(),
            theme: buildTheme(brightness),
            home: Scaffold(
              body: GradientButton(label: 'Pornește', danger: danger, onPressed: () {}),
            ),
          ),
        );
        final paragraph = tester.renderObject<RenderParagraph>(find.text('Pornește'));
        expect(paragraph.text.style!.color, Colors.white, reason: '${brightness.name}, pericol: $danger');
      }
    }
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
        overrides: [prefsProvider.overrideWithValue(prefs), authRepositoryProvider.overrideWithValue(FakeAuth())],
        child: MaterialApp(theme: buildTheme(Brightness.light), home: const LoginScreen()),
      ),
    );
    expect(tester.takeException(), isNull);
    for (final text in ['Personal medical', 'Intră', 'Creează cont', 'Vezi un exemplu de pacient']) {
      await tester.ensureVisible(find.text(text));
      await tester.pump();
      expect(tester.takeException(), isNull, reason: text);
      final button = find
          .ancestor(of: find.text(text), matching: find.byWidgetPredicate((w) => w is ButtonStyleButton || w is InkWell))
          .first;
      expect(tester.getSize(button).height, greaterThanOrEqualTo(56), reason: text);
    }
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('metricile se așază vertical cu text mare, iar mâna anunță doar cei doi senzori', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpSmall(
      tester,
      Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            MetricGrid(
              children: [
                Metric(title: 'Media indicelui', value: '45', color: AppColors.text),
                Metric(title: 'Sesiuni', value: '12', color: AppColors.text),
              ],
            ),
            const HeroHand(index: 45, threshold: 60, fingers: [20, 35], describeFingers: true, height: 160),
          ],
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(tester.getTopLeft(find.text('Sesiuni')).dy, greaterThan(tester.getBottomLeft(find.text('Media indicelui')).dy));
    expect(find.bySemanticsLabel(RegExp('Mâna: degetul mare 20 la sută, arătătorul 35 la sută\$')), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('necalibrat')), findsNothing);
    semantics.dispose();
  });

  test('contrastul textului principal, secundar și butoanelor depășește 4,5:1', () {
    double contrast(Color a, Color b) {
      final x = a.computeLuminance(), y = b.computeLuminance();
      return x > y ? (x + .05) / (y + .05) : (y + .05) / (x + .05);
    }

    addTearDown(() => AppColors.use(Brightness.light));
    for (final brightness in Brightness.values) {
      AppColors.use(brightness);
      final p = brightness == Brightness.dark ? AppPalette.dark : AppPalette.light;
      final surfaces = [p.background, p.surface, p.surfaceRaised];
      for (final (name, text, grounds) in [
        ('text', p.text, [...surfaces, p.accentSoft, p.track]),
        // Pe griul mai închis al selectoarelor, textul e negru.
        ('text secundar', p.textMuted, [...surfaces, p.accentSoft]),
        ('accent închis', p.accentDark, [...surfaces, p.accentSoft]),
        ('buton', Colors.white, [AppColors.accentFill, ...AppColors.voiceGradient.colors]),
        ('buton cu degrade', Colors.white, [...AppColors.gradient.colors, ...AppColors.dangerGradient.colors]),
        ('buton de pericol', AppColors.onDanger, [AppColors.danger]),
        ('varianta aleasă', p.text, [p.segment]),
        ('tremor', p.healthRedFg, [...surfaces, p.healthRedSoft]),
        ('degete', p.healthTealFg, [...surfaces, p.healthTealSoft]),
        ('voce', p.healthIndigoFg, [...surfaces, p.healthIndigoSoft]),
        ('medicamente', p.healthCyanFg, [...surfaces, p.healthCyanSoft]),
        ('spirală', p.healthPurpleFg, [...surfaces, p.healthPurpleSoft]),
        // Cifra din palmă, pe culoarea fiecărei trepte.
        ('cifra din palmă', const Color(0xFF111113), [p.ok, p.mod, p.bad]),
        ('înregistrare', p.recordingText, [p.recordingSoft, p.surface]),
        ('avertisment', p.warningFg, [p.warningBg, p.surface]),
        ('ușor', p.okFg, [p.okBg, p.surface]),
        ('moderat', p.modFg, [p.modBg, p.surface]),
        ('puternic', p.badFg, [p.badBg, p.surface]),
        ('mesaj scurt', p.snackFg, [p.snackBg]),
        ('acțiune în mesaj', p.snackAction, [p.snackBg]),
      ]) {
        for (final ground in grounds) {
          expect(contrast(text, ground), greaterThanOrEqualTo(4.5), reason: '$name pe $ground, ${brightness.name}');
        }
      }
      // Semnele grafice care nu au mereu cifra scrisă alături (linii, puncte, contururi de stare). Turcoazul degetelor și
      // cyanul medicamentelor o au: bara, inelul și iconița lor repetă ce scrie lângă ele.
      for (final (name, mark) in [
        ('accent', p.accent),
        ('alertă', p.recording),
        ('puternic', p.bad),
        ('tremor', p.healthRed),
        ('voce', p.healthIndigo),
        ('spirală', p.healthPurple),
      ]) {
        expect(contrast(mark, p.surface), greaterThanOrEqualTo(3), reason: '$name, ${brightness.name}');
      }
    }
  });
}
