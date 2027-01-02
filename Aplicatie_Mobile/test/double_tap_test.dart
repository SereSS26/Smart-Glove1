import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:manusa_app/app.dart';
import 'package:manusa_app/core/tap_pause.dart';
import 'package:manusa_app/core/tests.dart';
import 'package:manusa_app/data/db/app_database.dart';
import 'package:manusa_app/data/demo_seed.dart';
import 'package:manusa_app/data/medication_repository.dart';
import 'package:manusa_app/data/medications.dart';
import 'package:manusa_app/features/assistant/assistant_widgets.dart';
import 'package:manusa_app/features/history/history_screen.dart';
import 'package:manusa_app/features/history/session_detail_screen.dart';
import 'package:manusa_app/features/summary/summary_data.dart';
import 'package:manusa_app/features/tests/test_runner_screen.dart';
import 'package:manusa_app/services/phone_settings.dart';
import 'package:manusa_app/state/motor_state_provider.dart';
import 'package:manusa_app/state/providers.dart';
import 'package:manusa_app/state/reminder_providers.dart';
import 'package:manusa_app/ui/ui.dart';

import 'helpers.dart';

/// O mână care tremură apasă ușor de două ori în același loc: a doua atingere nu deschide, nu închide, nu sare și nu
/// șterge nimic în plus.
void main() {
  setUpAll(loadFonts);

  Future<void> twice(WidgetTester tester, Finder target, {int gap = 130}) async {
    await tester.ensureVisible(target);
    await tester.pump(const Duration(milliseconds: 500));
    final at = tester.getCenter(target);
    await tester.tapAt(at);
    // Cât durează citirea din bază; a doua atingere vine după ea.
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
    await tester.pump(Duration(milliseconds: gap ~/ 2));
    await tester.pump(Duration(milliseconds: gap ~/ 2));
    await tester.tapAt(at);
    await settle(tester);
  }

  /// Câte ecrane, foi și ferestre sunt deschise una peste alta.
  int open() => find.byWidgetPredicate((w) => '${w.runtimeType}'.startsWith('_ModalScope<'), skipOffstage: false).evaluate().length;

  ProviderContainer container(WidgetTester tester) => ProviderScope.containerOf(tester.element(find.byType(Navigator).first));

  Future<AppDatabase> demo(WidgetTester tester) async => (await tester.runAsync(() async {
    final db = await openTestDatabase();
    await fillDemoHistory(db, days: 40);
    return db;
  }))!;

  Future<void> browse(WidgetTester tester) async {
    await pumpApp(tester, prefs: {'authUserId': 'p-ion'}, database: await demo(tester));
    await tester.tap(find.byKey(const ValueKey('fila ${Tabs.browse}')));
    await settle(tester);
  }

  testWidgets('un rând deschide o singură pagină, iar Înapoi închide una singură', (tester) async {
    await browse(tester);
    expect(open(), 1);
    await twice(tester, find.text('Toate sesiunile'));
    expect(find.byType(SessionsScreen), findsOneWidget);
    expect(open(), 2, reason: 'rândul sesiunii de sub deget nu s-a deschis și el');

    await tapText(tester, 'Evaluare completă', first: true);
    expect(find.byType(SessionDetailScreen), findsOneWidget);
    await twice(tester, find.byTooltip('Înapoi').last);
    expect(find.byType(SessionDetailScreen), findsNothing);
    expect(find.byType(SessionsScreen), findsOneWidget);
  });

  testWidgets('un cartonaș care duce în altă filă sau pe altă pagină din Rezumat nu apasă și ce apare acolo', (tester) async {
    await pumpApp(tester, prefs: {'authUserId': 'p-ion'}, database: await demo(tester));
    final app = container(tester);

    /// Ce ar primi o atingere în locul [at].
    Iterable<RenderObject> under(Offset at) =>
        tester.hitTestOnBinding(at).path.map((e) => e.target).whereType<RenderSemanticsGestureHandler>();

    Future<void> leads(Finder card) async {
      await tester.ensureVisible(card);
      await tester.pump(const Duration(milliseconds: 500));
      final at = tester.getCenter(card);
      expect(under(at), isNotEmpty);
      await tester.tapAt(at);
      await tester.pump(const Duration(milliseconds: 120));
      expect(under(at), isEmpty, reason: 'a doua atingere, pe pagina abia apărută');
      await settle(tester);
    }

    await leads(find.text('Doze azi').last);
    expect(app.read(summaryTopicProvider), SummaryTopic.doses);
    app.read(summaryTopicProvider.notifier).open(SummaryTopic.tremor);
    await settle(tester);
    await leads(find.text('Peste prag'));
    expect(app.read(patientTabProvider), Tabs.history);
    expect(open(), 1);
  });

  testWidgets('textul căutat se șterge, iar microfonul apărut în locul butonului nu pornește', (tester) async {
    await browse(tester);
    await tester.enterText(find.byType(TextField), 'puls');
    await settle(tester);
    await twice(tester, find.byTooltip('Șterge textul'));
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);
    expect(open(), 1, reason: 'asistentul nu s-a deschis');
  });

  testWidgets('„Continui testul” și apăsarea de după ea nu închid testul', (tester) async {
    await pumpApp(tester, prefs: {'authUserId': 'p-ion'});
    unawaited(
      tester
          .state<NavigatorState>(find.byType(Navigator).first)
          .push(MaterialPageRoute<void>(builder: (_) => const TestRunnerScreen(tests: [TestKind.tappingScreen]))),
    );
    await settle(tester);
    await tapText(tester, 'Încep');
    await tester.tap(find.byTooltip('Înapoi'));
    await settle(tester);
    await twice(tester, find.text('Continui testul'));
    expect(find.byType(TestRunnerScreen), findsOneWidget);
    expect(open(), 2);
  });

  testWidgets('la prima pornire, „Mai târziu” trece un singur pas', (tester) async {
    await pumpApp(
      tester,
      auth: FakeAuth(current: FakeAuth.patient),
      prefs: {'onboardingDone': false, 'source': 'ble'},
      overrides: [bleProvider.overrideWithValue(FakeBle()), phoneSettingsProvider.overrideWithValue(const FakePhone(Access.granted))],
    );
    await tapText(tester, 'Începem');
    expect(find.text('Pasul 2 din 5'), findsOneWidget);
    await twice(tester, find.text('Mai târziu'));
    expect(find.text('Pasul 3 din 5'), findsOneWidget);
  });

  testWidgets('starea notată se scrie o dată, raportul se deschide o dată', (tester) async {
    await browse(tester);
    await tapText(tester, 'Starea ta');
    final before = container(tester).read(motorStateProvider).length;
    await twice(tester, find.text('Rigid'));
    expect(container(tester).read(motorStateProvider), hasLength(before + 1));
    await tester.tap(find.byTooltip('Închide'));
    await settle(tester);

    await tester.tap(find.byKey(const ValueKey('fila ${Tabs.history}')));
    await settle(tester);
    await twice(tester, find.byTooltip('Profil multimodal'), gap: 20);
    expect(open(), 2);
  });

  testWidgets('asistentul: „Da” bifează doza, iar a doua atingere nu o scoate', (tester) async {
    final now = DateTime.now();
    final db = (await tester.runAsync(openTestDatabase))!;
    final med = (await tester.runAsync(
      () =>
          MedicationRepository(db.raw)
              .save(Medication(name: 'Madopar', times: [hm(now.hour, now.minute)], createdAt: now.subtract(const Duration(days: 2)))),
    ))!;
    await pumpApp(
      tester,
      database: db,
      prefs: {'authUserId': 'p-ion', 'assistant.dictation.p-ion': true},
      overrides: [
        FakeSpeech(['am luat doza']).provider,
      ],
    );
    await tester.tap(find.byType(AssistantButton));
    await settle(tester);
    await twice(tester, find.widgetWithText(GradientButton, 'Da'));
    expect(find.textContaining('Am bifat Madopar'), findsOneWidget);
    final intakes = (await tester.runAsync(
      () => container(tester).read(medicationRepositoryProvider).intakesBetween(dayOf(now), now.add(const Duration(days: 1))),
    ))!;
    expect(intakes.where((i) => i.medId == med.id && i.status == IntakeStatus.taken), hasLength(1));
  });

  test('o acțiune care durează nu mai pornește o dată cât încă merge', () async {
    final once = OneAtATime(), gate = Completer<void>();
    var runs = 0;
    Future<void> action() async {
      runs++;
      await gate.future;
    }

    final first = once(action);
    await once(action);
    expect(runs, 1);
    gate.complete();
    await first;
    await once(action);
    expect(runs, 2);
  });
}
