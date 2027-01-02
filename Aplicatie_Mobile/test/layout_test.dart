import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';
import 'walkthrough.dart';

/// Fiecare ecran, derulat până jos, pe telefoane mici și cu text mare: nimic tăiat și nicio depășire.
/// Matricea întreagă (toate limbile și lățimile) se rulează cu `flutter test tool/screenshots_test.dart`.
void main() {
  setUpAll(loadFonts);

  for (final (:name, :size, :scale, :language) in const [
    (name: 'telefon obișnuit', size: Size(411, 914), scale: 1.0, language: 'ro'),
    (name: 'telefon mic, text 200 %', size: Size(320, 640), scale: 2.0, language: 'ro'),
    (name: 'telefon mic, text 135 %', size: Size(360, 740), scale: 1.35, language: 'ro'),
    (name: 'tabletă', size: Size(1024, 768), scale: 1.0, language: 'ro'),
    (name: 'telefon mic, text 200 %', size: Size(320, 640), scale: 2.0, language: 'de'),
    (name: 'telefon mic, text 135 %', size: Size(320, 640), scale: 1.35, language: 'ar'),
    (name: 'telefon mic', size: Size(320, 640), scale: 1.0, language: 'ja'),
  ]) {
    for (final (part, walk) in <(String, Future<void> Function(Walkthrough))>[
      ('contul', (w) => w.account()),
      ('prima pornire', (w) => w.onboarding()),
      ('pacientul', (w) => w.patient()),
      ('asistentul', (w) => w.assistant()),
      ('conectarea', (w) => w.connection()),
      ('testele', (w) => w.tests()),
      ('medicul', (w) => w.doctor()),
    ]) {
      testWidgets('$part: $name ($language)', (tester) async {
        final problems = <String>[];
        // Ajunge o dată: ce anunță cititorul de ecran nu depinde de mărime sau de limbă.
        final reader = scale == 1 && language == 'ro' ? tester.ensureSemantics() : null;
        await walk(
          Walkthrough(
            tester,
            (screen) async {
              for (final problem in await layoutProblems(tester, reader: reader != null)) {
                problems.add('$screen: $problem');
              }
            },
            size: size,
            textScale: scale,
            language: language,
          ),
        );
        reader?.dispose();
        expect(problems, isEmpty, reason: problems.join('\n'));
      });
    }
  }
}
