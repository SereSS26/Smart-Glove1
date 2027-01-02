import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:manusa_app/core/strings.dart';
import 'package:manusa_app/core/theme.dart';
import 'package:manusa_app/core/widgets.dart';
import 'package:manusa_app/features/assistant/assistant_widgets.dart';
import 'package:manusa_app/features/history/charts.dart';
import 'package:manusa_app/features/summary/topic_bar.dart';
import 'package:manusa_app/l10n/messages.dart';
import 'package:manusa_app/services/feedback.dart';
import 'package:manusa_app/services/insight.dart';
import 'package:manusa_app/state/providers.dart';
import 'package:manusa_app/ui/ui.dart';

import 'helpers.dart';

/// Piesele aspectului: graficele care se ating, titlul care se strânge, rândul de sus din Rezumat, comparațiile.
void main() {
  setUpAll(loadFonts);

  Future<void> show(WidgetTester tester, Widget child, {Size size = const Size(393, 852), bool still = false}) async {
    setPhone(tester, size: size);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: MediaQuery(
          data: MediaQueryData(size: size, disableAnimations: still),
          child: Scaffold(body: child),
        ),
      ),
    );
    await tester.pump();
  }

  /// Vibrațiile cerute telefonului.
  List<Object?> haptics(WidgetTester tester) {
    final calls = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') calls.add(call.arguments);
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    return calls;
  }

  group('graficele se ating', () {
    const bars = [
      BarDatum('L', 39, detail: 'luni, 28 decembrie'),
      BarDatum('M', null, detail: 'marți, 29 decembrie'),
      BarDatum('M', 62, detail: 'miercuri, 30 decembrie'),
    ];
    Widget chart() => const Padding(
      padding: EdgeInsets.fromLTRB(16, 200, 16, 0),
      child: Align(
        alignment: Alignment.topCenter,
        child: IndexBarChart(bars: bars, threshold: 60, semanticsLabel: 'săptămâna'),
      ),
    );

    testWidgets('eticheta spune valoarea și ziua, urmează degetul și dispare singură', (tester) async {
      final vibrations = haptics(tester);
      await show(tester, chart());
      final area = tester.getRect(find.byType(IndexBarChart));
      expect(find.text('luni, 28 decembrie'), findsNothing);

      final finger = await tester.startGesture(Offset(area.left + 80, area.center.dy));
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.text('39'), findsOneWidget);
      expect(find.text('luni, 28 decembrie'), findsOneWidget);
      expect(vibrations, hasLength(1));

      await finger.moveTo(Offset(area.left + 110, area.center.dy));
      await finger.moveTo(area.center);
      await tester.pump();
      expect(find.text('marți, 29 decembrie'), findsOneWidget);
      expect(find.text('—'), findsOneWidget, reason: 'o zi fără măsurători nu primește o cifră');

      await finger.moveTo(Offset(area.right - 10, area.center.dy));
      await tester.pump();
      expect(find.text('62'), findsOneWidget);
      expect(vibrations, hasLength(3), reason: 'o vibrație la fiecare zi nouă, nu la fiecare mișcare');
      final callout = tester.getRect(find.text('miercuri, 30 decembrie'));
      expect(callout.right, lessThanOrEqualTo(393), reason: 'eticheta nu iese din ecran');
      expect(callout.bottom, lessThanOrEqualTo(area.top), reason: 'eticheta stă deasupra graficului');

      await finger.up();
      await tester.pump(const Duration(seconds: 3));
      expect(find.text('62'), findsOneWidget, reason: 'rămâne cât să fie citită');
      await tester.pump(const Duration(seconds: 2));
      expect(find.text('62'), findsNothing);
    });

    testWidgets('cu vibrația oprită din Setări, graficul nu vibrează', (tester) async {
      final vibrations = haptics(tester);
      Haptics.enabled = false;
      addTearDown(() => Haptics.enabled = true);
      await show(tester, chart());
      await tester.tapAt(tester.getCenter(find.byType(IndexBarChart)));
      await tester.pump();
      expect(find.text('marți, 29 decembrie'), findsOneWidget);
      expect(vibrations, isEmpty);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('cât se citește o valoare, cifrele de deasupra îi fac loc etichetei', (tester) async {
      await show(
        tester,
        ChartWithHeader(
          header: const SizedBox(height: 120, child: Text('Media săptămânii')),
          chart: (onRead) => IndexBarChart(bars: bars, semanticsLabel: 'săptămâna', onRead: onRead),
        ),
      );
      double shown() => tester.widget<AnimatedOpacity>(find.byType(AnimatedOpacity)).opacity;
      expect(shown(), 1);
      await tester.tapAt(tester.getCenter(find.byType(IndexBarChart)));
      await tester.pump();
      expect(shown(), 0);
      await tester.pump(const Duration(seconds: 5));
      expect(shown(), 1);
    });

    testWidgets('cu cititorul de ecran, zilele se parcurg una câte una', (tester) async {
      final semantics = tester.ensureSemantics();
      await show(tester, chart());
      final node = tester.getSemantics(find.bySemanticsLabel('săptămâna'));
      expect(node.value, 'miercuri, 30 decembrie: 62');
      tester.binding.performSemanticsAction(
        SemanticsActionEvent(type: SemanticsAction.decrease, viewId: tester.view.viewId, nodeId: node.id),
      );
      await tester.pump();
      expect(tester.getSemantics(find.bySemanticsLabel('săptămâna')).value, 'marți, 29 decembrie: —');
      await tester.pump(const Duration(seconds: 5));
      semantics.dispose();
    });

    testWidgets('trasul în sus peste un grafic derulează pagina', (tester) async {
      await show(tester, ListView(children: [chart(), const SizedBox(height: 1500)]));
      await tester.drag(find.byType(IndexBarChart), const Offset(0, -180));
      await tester.pump();
      expect(tester.state<ScrollableState>(find.byType(Scrollable)).position.pixels, greaterThan(100));
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('derularea paginii închide eticheta', (tester) async {
      await show(tester, ListView(children: [chart(), const SizedBox(height: 1500)]));
      await tester.tapAt(tester.getCenter(find.byType(IndexBarChart)));
      await tester.pump();
      expect(find.text('marți, 29 decembrie'), findsOneWidget);
      await tester.dragFrom(const Offset(200, 700), const Offset(0, -180));
      await tester.pump();
      expect(find.text('marți, 29 decembrie'), findsNothing);
      await tester.pump(const Duration(seconds: 5));
    });
  });

  group('pagina cu titlu mare', () {
    Widget page({bool showBack = true}) => AppPage(
      title: 'Datele mele',
      showBack: showBack,
      children: [
        for (var i = 0; i < 30; i++) SizedBox(height: 60, child: Text('Rândul $i')),
        const TextField(),
        const SizedBox(height: 900),
      ],
    );
    ScrollPosition position(WidgetTester tester) => tester.state<ScrollableState>(find.byType(Scrollable).first).position;

    testWidgets('titlul urcă și rămâne mic, la mijloc; butonul înapoi nu pleacă', (tester) async {
      await show(tester, page(), still: true);
      expect(find.text('Datele mele'), findsOneWidget);
      final large = tester.getRect(find.text('Datele mele'));
      position(tester).jumpTo(500);
      await tester.pump();
      final small = tester.getRect(find.text('Datele mele').last);
      expect(small.height, lessThan(large.height));
      expect(small.center.dx, closeTo(393 / 2, 1));
      expect(find.byType(RoundBackButton).hitTestable(), findsOneWidget);
      position(tester).jumpTo(0);
      await tester.pump();
      expect(find.text('Datele mele'), findsOneWidget, reason: 'sus de tot se vede un singur titlu');
    });

    testWidgets('ce e adus în vedere se oprește sub bara de sus', (tester) async {
      await show(tester, page(), still: true);
      position(tester).jumpTo(position(tester).maxScrollExtent);
      await tester.pump();
      await tester.ensureVisible(find.byType(TextField, skipOffstage: false));
      await tester.pump();
      expect(tester.getRect(find.byType(TextField)).top, greaterThanOrEqualTo(tester.getRect(find.byType(RoundBackButton)).bottom));
    });

    testWidgets('când lista se corectează singură la așezare, bara se schimbă la cadrul următor, fără eroare', (tester) async {
      final correct = ValueNotifier(false);
      await show(
        tester,
        AppPage(
          title: 'Datele mele',
          children: [
            ValueListenableBuilder(
              valueListenable: correct,
              builder: (_, now, _) => LayoutBuilder(
                builder: (context, _) {
                  final list = Scrollable.of(context);
                  if (now) {
                    final context = list.notificationContext!;
                    ScrollStartNotification(metrics: list.position.copyWith(pixels: 500), context: context).dispatch(context);
                  }
                  return const SizedBox(height: 900);
                },
              ),
            ),
          ],
        ),
        still: true,
      );
      expect(find.text('Datele mele'), findsOneWidget);
      correct.value = true;
      await tester.pump();
      expect(tester.takeException(), isNull);
      await tester.pump();
      expect(find.text('Datele mele'), findsNWidgets(2), reason: 'titlul mic apare în bară');
    });

    testWidgets('fără butonul înapoi, bara ascunsă nu acoperă butonul de lângă titlu', (tester) async {
      final semantics = tester.ensureSemantics();
      var taps = 0;
      await show(
        tester,
        AppPage(
          title: 'Istoric',
          showBack: false,
          trailing: TextButton(onPressed: () => taps++, child: const Text('Adaugă')),
          children: const [SizedBox(height: 900)],
        ),
      );
      await tester.tap(find.text('Adaugă'));
      expect(taps, 1);
      // Cititorul de ecran caută butonul în dreptunghiul lui: trebuie să fie întreg.
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      semantics.dispose();
    });
  });

  testWidgets('foaia de jos se închide din butonul ei, iar lista ajunge până la marginea ecranului', (tester) async {
    await show(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () => showAppSheet<void>(
            context,
            (_) => AppSheet(
              title: 'Observații',
              children: [for (var i = 0; i < 30; i++) SizedBox(height: 60, child: Text('rândul $i'))],
            ),
          ),
          child: const Text('deschide'),
        ),
      ),
    );
    await tester.tap(find.text('deschide'));
    await tester.pumpAndSettle();
    final title = tester.getTopLeft(find.text('Observații'));
    expect(tester.getRect(find.byType(SingleChildScrollView)).bottom, 852);
    await tester.drag(find.text('rândul 3'), const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('Observații')), title, reason: 'titlul rămâne pe loc');
    final close = find.byTooltip('Închide');
    expect(tester.getSize(close).shortestSide, greaterThanOrEqualTo(AppSizes.touchTarget));
    await tester.tap(close);
    await tester.pumpAndSettle();
    expect(find.text('Observații'), findsNothing);
  });

  testWidgets('comparația arată barele de la zero, cu cifra fiecăreia', (tester) async {
    await show(
      tester,
      const InsightRow(Insight('Seara, tremorul e cu 25 % mai mare.', reference: ('Dimineața', 32), value: ('Seara', 40))),
    );
    expect(find.text('32'), findsOneWidget);
    expect(find.text('40'), findsOneWidget);
    final widths = [for (final bar in tester.widgetList<FractionallySizedBox>(find.byType(FractionallySizedBox))) bar.widthFactor];
    expect(widths, [0.8, 1]);
  });

  testWidgets('lumina din jurul unui cartonaș se desenează pe calea scurtă, ca dreptunghi rotunjit', (tester) async {
    // De obicei, testele nu desenează umbre.
    debugDisableShadows = false;
    final glow = AppColors.healthRed;
    await show(
      tester,
      Center(
        child: AppCard(glow: glow, child: const SizedBox(width: 200, height: 80)),
      ),
    );
    expect(find.byType(AppCard), paints..rrect(color: AppShadows.glow(glow).single.color));
    debugDisableShadows = true;
  });

  testWidgets('selectorul trece pe rânduri când un cuvânt ar deveni prea mic', (tester) async {
    Future<double> height(double width, double scale) async {
      await show(
        tester,
        MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(scale)),
          child: Center(
            child: SizedBox(
              width: width,
              child: AppSegmented(
                options: const [Choice(0, 'Sistem'), Choice(1, 'Deschisă'), Choice(2, 'Întunecată')],
                selected: 0,
                onChanged: (_) {},
              ),
            ),
          ),
        ),
      );
      return tester.getSize(find.byType(AppSegmented<int>)).height;
    }

    expect(await height(360, 1), 56);
    expect(await height(270, 1), greaterThan(170));
    expect(await height(360, 2), greaterThan(170));
  });

  testWidgets('butonul lung al asistentului rămâne pe un rând', (tester) async {
    for (final (width, text) in [(330.0, 'Spune ce ai nevoie'), (230.0, 'Asistent')]) {
      await show(
        tester,
        Center(
          child: SizedBox(
            width: width,
            child: AssistantButton(onTap: () {}),
          ),
        ),
      );
      expect(find.text(text), findsOneWidget);
      expect(tester.getSize(find.byType(AssistantButton)).height, 60);
    }
  });

  testWidgets('pe un telefon de 390 px, butonul asistentului stă lângă file în orice limbă', (tester) async {
    addTearDown(() => UiMessages.load('ro'));
    for (final language in ['en', 'fr', 'de', 'zh', 'ja', 'ar', 'hu', 'ro']) {
      await tester.runAsync(() => UiMessages.load(language));
      late bool beside;
      await show(
        tester,
        AppTabBar(
          tabs: [
            for (final name in [S.tabSummary, S.tabHistory, S.tabBrowse]) AppTab(Icons.circle, tr(name)),
          ],
          selected: 0,
          onSelected: (_) {},
          action: ({required round}) {
            beside = round;
            return const SizedBox(height: 60);
          },
        ),
        size: const Size(390, 844),
      );
      expect(beside, isTrue, reason: language);
      final label = tester.widget<RichText>(find.descendant(of: find.text(tr(S.tabBrowse)), matching: find.byType(RichText)));
      expect(label.text.style!.fontSize, greaterThan(10), reason: language);
    }
  });

  testWidgets('comutatorul întreg e o țintă de 56 px și spune ce pornește', (tester) async {
    final semantics = tester.ensureSemantics();
    var on = false;
    await show(
      tester,
      Center(
        child: AppSwitch(value: on, label: 'Test zilnic', onChanged: (v) => on = v),
      ),
    );
    expect(tester.getSize(find.byType(AppSwitch)).height, greaterThanOrEqualTo(56));
    expect(
      tester.getSemantics(find.bySemanticsLabel('Test zilnic')),
      isSemantics(label: 'Test zilnic', hasToggledState: true, isToggled: false, hasTapAction: true),
    );
    await tester.tapAt(tester.getTopLeft(find.byType(AppSwitch)) + const Offset(3, 3));
    expect(on, isTrue);
    semantics.dispose();
  });

  testWidgets('fără date, rândul de sus din Rezumat invită la test; nu apar cifre inventate', (tester) async {
    await pumpApp(
      tester,
      prefs: {'source': 'ble'},
      auth: FakeAuth(current: FakeAuth.patient),
      overrides: [bleProvider.overrideWithValue(FakeBle())],
    );
    Finder inBar(String text) => find.descendant(of: find.byType(TopicBar), matching: find.text(text));
    expect(inBar('Fă un test'), findsNWidgets(2), reason: 'vocea și tapping-ul');
    expect(inBar('—'), findsNWidgets(2), reason: 'tremorul și dozele');
  });
}
