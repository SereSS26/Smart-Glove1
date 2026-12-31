import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:manusa_app/data/db/app_database.dart';
import 'package:manusa_app/features/tests/voice_test_screen.dart';
import 'package:manusa_app/services/voice/voice_analysis.dart';
import 'package:manusa_app/services/voice/voice_api.dart';
import 'package:manusa_app/services/voice/voice_measures.dart';
import 'package:manusa_app/state/providers.dart';
import 'package:manusa_app/state/voice_providers.dart';

import 'helpers.dart';

const _phoneResult = VoiceAnalysis(index: 17, pitch: 12, loudness: 10, steadiness: 20, onPhone: true, measures: {'f0_hz': 140});

/// Serverul vocal din test: ține minte cererile și răspunde cu [status] și [body].
class _Server {
  _Server({this.status = 200, String? body}) : body = body ?? jsonEncode(_serverResult);

  static const _serverResult = {
    'index_version': voiceIndexVersion,
    'index': 42,
    'components': {'pitch': 60, 'loudness': 20, 'steadiness': 10},
    'tremor_hz': 5.1,
    'quality': {'level': 'good', 'issues': <String>[]},
    'measures': {'f0_hz': 141.2},
  };

  final int status;
  final String body;
  final uploads = <http.Request>[];

  /// Când e pus, serverul răspunde abia după el.
  Completer<void>? hold;

  late final api = VoiceApi(
    server: Uri.parse('https://voce.exemplu.ro'),
    accessToken: ({bool refresh = false}) async => 'token',
    client: MockClient((r) async {
      if (r.url.path == '/health') return http.Response('{"status":"ok"}', 200);
      uploads.add(r);
      await hold?.future;
      return http.Response(body, status);
    }),
  );
}

void main() {
  setUpAll(loadFonts);

  late FakeRecorder recorder;
  late FakePlayer player;

  Future<AppDatabase> open(
    WidgetTester tester, {
    _Server? server,
    FakeRecorder? microphone,
    PhoneVoiceCheck check = (analysis: _phoneResult, refused: null),
    Map<String, Object> prefs = const {},
  }) async {
    recorder = microphone ?? FakeRecorder();
    player = FakePlayer();
    final db = await pumpApp(
      tester,
      auth: FakeAuth(current: FakeAuth.patient),
      prefs: prefs,
      overrides: [
        voiceApiProvider.overrideWithValue(server?.api),
        recorder.provider,
        player.provider,
        phoneVoiceCheckProvider.overrideWithValue((_) async => check),
      ],
    );
    unawaited(
      tester.state<NavigatorState>(find.byType(Navigator).first).push(MaterialPageRoute<void>(builder: (_) => const VoiceTestScreen())),
    );
    await settle(tester);
    return db;
  }

  /// Numărătoarea de 3 secunde și cele 6 secunde de voce.
  Future<void> speak(WidgetTester tester) async {
    for (var i = 0; i < 95; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await settle(tester);
  }

  Future<void> record(WidgetTester tester) async {
    await tapText(tester, 'Începe');
    await speak(tester);
  }

  testWidgets('fără server: testul merge întreg pe telefon și se salvează', (tester) async {
    final db = await open(tester);
    expect(find.text('Vocea se analizează pe telefon și nu pleacă nicăieri.'), findsOneWidget);
    await tapText(tester, 'Începe');
    expect(find.text('Pregătește-te'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    expect(recorder.listening, isTrue, reason: 'microfonul pornește înaintea vocii, ca să audă și zgomotul camerei');
    await speak(tester);
    expect(find.text('Înregistrarea e bună'), findsOneWidget);
    expect(recorder.listening, isFalse);
    await tapText(tester, 'Ascultă înregistrarea');
    expect(player.plays, 1);
    await tapText(tester, 'Vezi rezultatul');
    expect(find.text('Estimare făcută pe telefon, cu aceeași formulă ca pe server.'), findsOneWidget);
    await tapText(tester, 'Salvează în Istoric');
    final saved = (await tester.runAsync(() => db.resultsOf('voice', simulated: true, limit: 5)))!;
    expect(saved.single.value, 17);
    expect(saved.single.metrics['on_phone'], 1);
    expect(find.byType(VoiceTestScreen), findsNothing);
    // Mănușa nu e conectată, dar vocea e o măsurătoare adevărată: nu se cheamă „simulată” și rămâne după conectare.
    final session = (await tester.runAsync(() => db.sessions(simulated: false)))!.single;
    expect(session.simulated, isFalse);
    expect(find.text('Tremor vocal'), findsOneWidget);
    expect(find.textContaining('mod demonstrativ', findRichText: true), findsNothing);
  });

  testWidgets('vocea pleacă la server doar după acord, iar acordul ține de cont', (tester) async {
    final server = _Server();
    await open(tester, server: server);
    await tapText(tester, 'Începe');
    expect(find.text('Unde analizăm vocea?'), findsOneWidget);
    expect(recorder.listening, isFalse);
    await tapText(tester, 'Pe server');
    await speak(tester);
    expect(server.uploads, isEmpty, reason: 'înainte de „Vezi rezultatul” nu se trimite nimic');
    await tapText(tester, 'Vezi rezultatul');
    expect(server.uploads, hasLength(1));
    expect(find.textContaining('42'), findsWidgets);
    expect(find.text('Estimare făcută pe telefon, cu aceeași formulă ca pe server.'), findsNothing);
    final prefs = ProviderScope.containerOf(tester.element(find.byType(VoiceTestScreen))).read(prefsProvider);
    expect(prefs.getKeys().where((k) => k.startsWith('voice.upload')), ['voice.upload.${FakeAuth.patient.id}']);
  });

  testWidgets('„Doar pe telefon”: nimic nu pleacă, iar întrebarea nu se repetă', (tester) async {
    final server = _Server();
    await open(tester, server: server);
    await tapText(tester, 'Începe');
    await tapText(tester, 'Doar pe telefon');
    await speak(tester);
    await tapText(tester, 'Vezi rezultatul');
    expect(server.uploads, isEmpty);
    expect(find.textContaining('17'), findsWidgets);
    await tapText(tester, 'Repetă testul');
    expect(find.text('Unde analizăm vocea?'), findsNothing);
    await speak(tester);
  });

  testWidgets('serverul picat: rămâne estimarea telefonului', (tester) async {
    final server = _Server(status: 500, body: 'oops');
    await open(tester, server: server, prefs: {'voice.upload.${FakeAuth.patient.id}': true});
    await record(tester);
    await tapText(tester, 'Vezi rezultatul');
    expect(server.uploads, hasLength(1));
    expect(find.text('Estimare făcută pe telefon, cu aceeași formulă ca pe server.'), findsOneWidget);
    expect(find.textContaining('oops'), findsNothing);
  });

  testWidgets('serverul lent nu ține omul pe loc, iar răspunsul lui târziu nu schimbă rezultatul', (tester) async {
    final server = _Server()..hold = Completer();
    await open(tester, server: server, prefs: {'voice.upload.${FakeAuth.patient.id}': true});
    await record(tester);
    await tester.ensureVisible(find.text('Vezi rezultatul'));
    await tester.tap(find.text('Vezi rezultatul'));
    await settle(tester);
    await tapText(tester, 'Nu mai aștept: vreau estimarea telefonului');
    expect(find.textContaining('17'), findsWidgets);
    server.hold!.complete();
    await settle(tester);
    expect(find.textContaining('17'), findsWidgets);
    expect(find.textContaining('42'), findsNothing);
  });

  testWidgets('înregistrarea refuzată spune ce e de făcut și se poate relua', (tester) async {
    await open(tester, check: (analysis: null, refused: 'clipped'));
    await record(tester);
    expect(find.text('Sunetul a fost prea tare și s-a distorsionat. Îndepărtează puțin telefonul.'), findsOneWidget);
    expect(find.text('Vezi rezultatul'), findsNothing);
    expect(find.text('Începe'), findsOneWidget);

    final server = _Server(status: 422, body: '{"code":"noisy"}');
    await open(tester, server: server, prefs: {'voice.upload.${FakeAuth.patient.id}': true});
    await record(tester);
    await tapText(tester, 'Vezi rezultatul');
    expect(find.text('Zgomotul din jur acoperă vocea. Mergi într-un loc mai liniștit și încearcă din nou.'), findsOneWidget);
  });

  testWidgets('microfonul interzis sau ocupat: explicația și drumul spre setări', (tester) async {
    await open(tester, microphone: FakeRecorder(permission: false));
    await tapText(tester, 'Începe');
    expect(find.text('Aplicația nu are voie să folosească microfonul. Permite accesul ca să facem testul.'), findsOneWidget);
    expect(find.text('Deschide setările'), findsOneWidget);

    await open(tester, microphone: FakeRecorder(broken: true));
    await tapText(tester, 'Începe');
    await tester.pump(const Duration(seconds: 3));
    await settle(tester);
    expect(find.textContaining('Nu am putut porni microfonul.'), findsOneWidget);
    expect(find.text('Începe'), findsOneWidget);
  });

  testWidgets('oprirea înainte de vreme închide microfonul; ieșirea cere confirmare', (tester) async {
    await open(tester);
    await tapText(tester, 'Începe');
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Spune „Aaaa”'), findsOneWidget);
    await tapText(tester, 'Oprește');
    expect(recorder.listening, isFalse);
    expect(find.text('Test vocal'), findsOneWidget);

    await record(tester);
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(find.text('Renunți la test?'), findsOneWidget);
    await tapText(tester, 'Renunț');
    expect(find.byType(VoiceTestScreen), findsNothing);
  });
}
