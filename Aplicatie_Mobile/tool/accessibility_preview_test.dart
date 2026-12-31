import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../test/helpers.dart';
import '../test/walkthrough.dart';
import 'screenshots_test.dart' show capture, loadIcons;

/// Verifică pe fiecare ecran, pe ambele teme, regulile de accesibilitate pe care Flutter le poate măsura
/// pe pixeli: contrastul textului (WCAG AA), mărimea butoanelor și numele citit de cititorul de ecran.
/// Se pornește de mână; fiecare ecran cu o problemă e salvat în `build/screenshots/accessibility/`:
///
///   flutter test tool/accessibility_preview_test.dart
void main() {
  const part = String.fromEnvironment('PART');
  const theme = String.fromEnvironment('THEME');

  setUpAll(() async {
    await loadFonts();
    await loadIcons();
  });

  const rules = <(String, AccessibilityGuideline)>[
    ('contrast', textContrastGuideline),
    ('butoane de cel puțin 48', androidTapTargetGuideline),
    ('butoane cu nume', labeledTapTargetGuideline),
  ];

  for (final brightness in Brightness.values.where((b) => theme.isEmpty || theme == b.name)) {
    for (final (name, walk) in <(String, Future<void> Function(Walkthrough))>[
      ('account', (w) => w.account()),
      ('onboarding', (w) => w.onboarding()),
      ('patient', (w) => w.patient()),
      ('assistant', (w) => w.assistant()),
      ('connection', (w) => w.connection()),
      ('tests', (w) => w.tests()),
      ('doctor', (w) => w.doctor()),
    ].where((p) => part.isEmpty || part == p.$1)) {
      testWidgets('$name, ${brightness.name}', (tester) async {
        final semantics = tester.ensureSemantics();
        final problems = <String>[];
        await walk(
          // Un ecran înalt: regulile se aplică la tot conținutul, nu doar la ce încape fără derulare.
          Walkthrough(tester, size: const Size(411, 2400), brightness: brightness, (screen) async {
            for (final (rule, guideline) in rules) {
              final result = await guideline.evaluate(tester);
              if (result.passed) continue;
              problems.add('$screen, $rule: ${result.reason}');
              await capture(tester, 'build/screenshots/accessibility/${brightness.name}_$screen.png');
            }
          }),
        );
        semantics.dispose();
        expect(problems, isEmpty, reason: problems.join('\n'));
      });
    }
  }
}
