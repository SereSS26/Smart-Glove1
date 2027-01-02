import 'package:flutter_test/flutter_test.dart';
import 'package:manusa_app/core/contract.dart';
import 'package:manusa_app/core/tests.dart';
import 'package:manusa_app/data/db/models.dart';
import 'package:manusa_app/data/motor_state.dart';
import 'package:manusa_app/services/ai_progress_report.dart';
import 'package:manusa_app/services/export_service.dart';
import 'package:manusa_app/services/feedback.dart';
import 'package:manusa_app/services/voice/voice_measures.dart';

import 'helpers.dart';

void main() {
  final now = DateTime(2026, 12, 12, 10, 0);

  TestResultRecord result(TestKind kind, double value, {Map<String, num> metrics = const {}}) => TestResultRecord(
    test: kind.id,
    startedAt: now,
    endedAt: now.add(Duration(seconds: kind.seconds)),
    value: value,
    metrics: metrics,
  );

  group('AiProgressReportGenerator', () {
    test('detectează progresul pozitiv când tremorul scade față de media recentă', () {
      final report = AiProgressReportGenerator.generate(
        AiSessionContext(
          threshold: 60,
          results: [result(TestKind.rest, 22), result(TestKind.postural, 28)],
          previousTestAverages: {TestKind.rest: 40, TestKind.postural: 40},
        ),
      );
      expect(report.trend, ProgressTrend.improved);
      expect(report.summary, contains('25'));
      expect(report.summary, contains('38 %'));
      expect(report.disclaimer, contains('Nu reprezintă diagnostic medical'));
    });

    test('detectează valori crescute și oferă îndrumare sigură non-medicală', () {
      final report = AiProgressReportGenerator.generate(
        AiSessionContext(threshold: 55, results: [result(TestKind.rest, 65)], previousTestAverages: {TestKind.rest: 40}, tookMeds: false),
      );
      expect(report.trend, ProgressTrend.elevated);
      expect(report.highlights.any((h) => h.contains('doza de azi')), isTrue);
      expect(report.guidance, contains('medicului'));
      expect(report.guidance.toLowerCase(), isNot(contains('mărește doza')));
      expect(report.guidance.toLowerCase(), isNot(contains('diagnostic')));
    });

    test('la tapping, o viteză mai mare înseamnă progres pozitiv (nu invers)', () {
      final report = AiProgressReportGenerator.generate(
        AiSessionContext(
          threshold: 60,
          results: [result(TestKind.tappingScreen, 4.4)],
          previousTestAverages: {TestKind.tappingScreen: 3.5},
        ),
      );
      expect(report.trend, ProgressTrend.improved);
      expect(report.summary, contains('mai rapidă'));
    });

    test('prima sesiune fără istoric stabilește linia de bază', () {
      final session = SessionRecord(
        id: 1,
        startedAt: now,
        endedAt: now.add(const Duration(minutes: 5)),
        activity: HandState.rest,
        note: '',
        avgFrequency: 4.5,
        avgIndex: 32,
        maxIndex: 44,
        alertCount: 0,
        simulated: false,
      );
      final report = AiProgressReportGenerator.generate(AiSessionContext(threshold: 60, session: session));
      expect(report.trend, ProgressTrend.baseline);
      expect(report.summary, contains('32'));
    });

    test('fiecare test se compară doar cu ce are aceeași scară', () {
      SessionRecord session(int id, int index, {TestKind? test}) => SessionRecord(
        id: id,
        startedAt: now.subtract(Duration(days: 9 - id)),
        endedAt: now,
        activity: HandState.rest,
        note: '',
        avgFrequency: null,
        avgIndex: index,
        maxIndex: index,
        alertCount: 0,
        simulated: false,
        kind: test == null ? SessionKind.free : SessionKind.test,
        test: test,
      );
      final before = [session(1, 40), session(2, 10, test: TestKind.voice), session(3, 90, test: TestKind.spiral)];

      // Vocea (10) și spirala (90) nu intră în media tremorului mâinii.
      final free = AiProgressReportGenerator.generate(AiSessionContext(threshold: 60, session: session(4, 41), previousSessions: before));
      expect(free.trend, ProgressTrend.stable);
      expect(free.summary, contains('(40)'));

      // Prima spirală nu are cu ce să se compare, chiar dacă există sesiuni cu mănușa.
      final spiral = AiProgressReportGenerator.generate(
        AiSessionContext(
          threshold: 60,
          session: session(4, 20, test: TestKind.spiral),
          results: [result(TestKind.spiral, 20)],
          previousSessions: before,
        ),
      );
      expect(spiral.trend, ProgressTrend.baseline);
      expect(spiral.summary, 'Indicele spiralei este 20 (ușor). Testele următoare arată dacă se schimbă.');

      // La tapping se vorbește despre atingeri, nu despre indicele mâinii în timpul lor.
      final tapping = AiProgressReportGenerator.generate(
        AiSessionContext(
          threshold: 60,
          session: session(4, 55, test: TestKind.tappingGlove),
          results: [result(TestKind.tappingGlove, 3.2)],
          previousSessions: before,
        ),
      );
      expect(tapping.summary, 'Viteza de tapping este 3,2 atingeri/s. Testele următoare arată dacă se schimbă.');
    });

    test('spirala are indicele ei, nu tremorul mediu, și nu se compară cu pragul de alertă', () {
      AiProgressReport report(double now) => AiProgressReportGenerator.generate(
        AiSessionContext(threshold: 60, results: [result(TestKind.spiral, now)], previousTestAverages: const {TestKind.spiral: 80}),
      );
      expect(report(82).summary, 'Indicele spiralei este 82 (puternic), ca de obicei pentru tine (media recentă: 80).');
      expect(report(62).summary, contains('cu 23 % mai mic'));
      expect(report(96).summary, contains('cu 20 % mai mare'));
      expect(report(62).highlights, isEmpty, reason: 'pragul e al mănușii');
      expect(report(62).guidance, contains('Continuă'), reason: 'un rezultat mai bun nu trimite omul la medic');
    });

    test('la tapping compară viteza cu media anterioară, fără să vorbească despre ritm', () {
      String summary(double now) => AiProgressReportGenerator.generate(
        AiSessionContext(
          threshold: 60,
          results: [result(TestKind.tappingScreen, now)],
          previousTestAverages: const {TestKind.tappingScreen: 3},
        ),
      ).summary;
      expect(summary(3.1), 'Viteza de tapping este 3,1 atingeri/s, apropiată de media ta anterioară (3,0).');
      expect(summary(3.6), contains('cu 20 % mai rapidă'));
      expect(summary(2.4), contains('cu 20 % mai lentă'));
    });

    test('testul vocal se compară doar cu teste pe aceeași scară și spune ritmul tremorului', () {
      final report = AiProgressReportGenerator.generate(
        AiSessionContext(
          threshold: 60,
          results: [
            result(
              TestKind.voice,
              28,
              metrics: {
                'index_version': voiceIndexVersion,
                'tremor_hz': 4.8,
                'pitch_points': 30,
                'loudness_points': 22,
                'steadiness_points': 20,
              },
            ),
          ],
          previousTestAverages: {TestKind.voice: 30},
        ),
      );
      expect(report.trend, ProgressTrend.stable);
      expect(report.highlights.any((h) => h.contains('4,8')), isTrue);

      final old = AiProgressReportGenerator.generate(
        AiSessionContext(threshold: 60, results: [result(TestKind.voice, 88)], previousTestAverages: {TestKind.voice: 30}),
      );
      expect(old.trend, ProgressTrend.baseline);
    });
  });

  group('VoiceGuide selecție voce umană', () {
    test('preferă vocile Enhanced/Premium/Neural față de cele compacte', () {
      final voices = [
        {'name': 'ro-ro-x-compact', 'locale': 'ro-RO', 'identifier': 'com.apple.ttsbundle.Ioana-compact'},
        {'name': 'Ioana (Enhanced)', 'locale': 'ro-RO', 'identifier': 'com.apple.voice.enhanced.ro-RO.Ioana'},
        {'name': 'Samantha', 'locale': 'en-US', 'identifier': 'com.apple.voice.compact.en-US.Samantha'},
      ];
      final picked = pickBestHumanVoice(voices, 'ro');
      expect(picked?['name'], 'Ioana (Enhanced)');
    });

    test('humanizeText adaugă pauze naturale fără a strica cuvintele', () {
      expect(VoiceGuide.humanizeText('Tremor: 30 · repaus'), 'Tremor, 30, repaus');
    });
  });

  group('Jurnal ON / OFF și raport AI în PDF', () {
    test('salvează și rezumă stările ON / OFF per utilizator și le include în raportul AI și PDF', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final db = await openTestDatabase();
      for (final (hours, kind) in [(3, MotorStateKind.on), (1, MotorStateKind.off), (0, MotorStateKind.on)]) {
        await db.addMotorState(
          MotorStateEntry(
            at: now.subtract(Duration(hours: hours)),
            kind: kind,
          ),
          userId: 'p-1',
        );
      }
      await db.addMotorState(
        MotorStateEntry(at: now, kind: MotorStateKind.off),
        userId: 'alt cont',
      );
      final entries = await db.motorStates(userId: 'p-1');
      final summary = MotorStateSummary.of(entries, from: now.subtract(const Duration(days: 1)));
      expect(summary.onCount, 2);
      expect(summary.offCount, 1);
      expect(summary.latest?.kind, MotorStateKind.on);

      final session = SessionRecord(
        id: 7,
        startedAt: now,
        endedAt: now.add(const Duration(minutes: 4)),
        activity: HandState.rest,
        note: '',
        avgFrequency: 4.6,
        avgIndex: 28,
        maxIndex: 38,
        alertCount: 0,
        simulated: false,
      );
      final report = AiProgressReportGenerator.generate(AiSessionContext(threshold: 60, session: session, motorSummary: summary));
      expect(report.highlights.any((h) => h.contains('2 ON') && h.contains('1 OFF')), isTrue);

      final samples = [
        SampleRecord(at: now, frequency: 4.5, rms: 8, index: 26, state: HandState.rest, fingers: const [20, 30]),
        SampleRecord(
          at: now.add(const Duration(minutes: 2)),
          frequency: 4.7,
          rms: 9,
          index: 30,
          state: HandState.rest,
          fingers: const [25, 35],
        ),
      ];
      final pdfBytes = await ExportService.buildPdf(session, samples, const [], aiReport: report);
      expect(pdfBytes.length, greaterThan(1000));
    });
  });
}
