import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../test/helpers.dart';
import '../test/walkthrough.dart';

/// Capturi ale tuturor ecranelor, pentru verificarea aspectului. Se pornesc de mână și ajung în
/// `build/screenshots/<limbă>_<temă>_<lățime>_<text>/`:
///
///   flutter test tool/screenshots_test.dart
///   flutter test tool/screenshots_test.dart --dart-define=LANG=ar --dart-define=THEME=dark \
///     --dart-define=SIZE=320x740 --dart-define=TEXT=2 --dart-define=PART=doctor
///
/// Cu bara de sus și linia de jos ale unui iPhone 18 Pro: `--dart-define=SIZE=402x874 --dart-define=INSETS=62x34`.
///
/// Erorile de așezare opresc testul la final, după ce s-au făcut toate capturile.
void main() {
  const language = String.fromEnvironment('LANG', defaultValue: 'ro');
  const theme = String.fromEnvironment('THEME');
  const size = String.fromEnvironment('SIZE', defaultValue: '411x914');
  const text = String.fromEnvironment('TEXT', defaultValue: '1');
  const part = String.fromEnvironment('PART');
  const insets = String.fromEnvironment('INSETS', defaultValue: '0x0');
  final [width, height] = size.split('x').map(double.parse).toList();
  final [top, bottom] = insets.split('x').map(double.parse).toList();

  setUpAll(() async {
    await loadFonts();
    await loadIcons();
    phoneInsets = FakeViewPadding(top: top, bottom: bottom);
  });

  for (final brightness in [
    for (final b in Brightness.values)
      if (theme.isEmpty || theme == b.name) b,
  ]) {
    for (final MapEntry(key: name, value: walk) in <String, Future<void> Function(Walkthrough)>{
      'account': (w) => w.account(),
      'onboarding': (w) => w.onboarding(),
      'patient': (w) => w.patient(),
      'assistant': (w) => w.assistant(),
      'connection': (w) => w.connection(),
      'tests': (w) => w.tests(),
      'doctor': (w) => w.doctor(),
    }.entries) {
      if (part.isNotEmpty && part != name) continue;
      testWidgets('$name ($language, ${brightness.name}, $size, text $text)', (tester) async {
        final problems = <String>[];
        final folder = 'build/screenshots/${language}_${brightness.name}_${width.round()}_$text';
        // În teste, umbrele se desenează tari, ca niște pete; aici le vrem ca pe telefon.
        debugDisableShadows = false;
        try {
          await walk(
            Walkthrough(
              tester,
              (screen) async {
                await capture(tester, '$folder/$screen.png');
                problems.addAll([for (final p in await layoutProblems(tester)) '$screen: $p']);
              },
              size: Size(width, height),
              textScale: double.parse(text),
              language: language,
              brightness: brightness,
            ),
          );
        } finally {
          debugDisableShadows = true;
        }
        expect(problems, isEmpty, reason: problems.join('\n'));
      });
    }
  }
}

/// Iconițele aplicației; fără ele, în capturi apar pătrate.
Future<void> loadIcons() async {
  for (final (family, path) in [
    for (final style in ['Rounded', 'Outlined', 'Sharp'])
      ('packages/material_symbols_icons/MaterialSymbols$style', 'packages/material_symbols_icons/lib/fonts/MaterialSymbols$style.ttf'),
    ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
  ]) {
    await (FontLoader(family)..addFont(rootBundle.load(path))).load();
  }
}

/// Salvează ce e acum pe ecran.
Future<void> capture(WidgetTester tester, String path, {double pixelRatio = 1.5}) async {
  final view = tester.binding.renderViews.single;
  // Ce s-ar trimite spre ecran; în teste e singura cale spre tot ecranul, cu tot cu dialoguri.
  // ignore: invalid_use_of_protected_member
  final layer = view.layer! as OffsetLayer;
  final bytes = await tester.runAsync(() async {
    final image = await layer.toImage(Offset.zero & view.size, pixelRatio: pixelRatio);
    return (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
  });
  File(path)
    ..createSync(recursive: true)
    ..writeAsBytesSync(bytes!);
}
