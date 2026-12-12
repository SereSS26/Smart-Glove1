import 'package:flutter_test/flutter_test.dart';
import 'package:manusa_app/core/contract.dart';
import 'package:manusa_app/core/tests.dart';
import 'package:manusa_app/data/db/models.dart';
import 'package:manusa_app/data/motor_state.dart';
import 'package:manusa_app/services/ai_progress_report.dart';
import 'package:manusa_app/services/export_service.dart';
import 'package:manusa_app/services/feedback.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
        AiSessionContext(
          threshold: 55,
          results: [result(TestKind.rest, 65)],
          previousTestAverages: {TestKind.rest: 40},
          tookMeds: false,
        ),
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

    test('testul vocal include modulația de 3–8 Hz și claritatea HNR când sunt prezente', () {
      final report = AiProgressReportGenerator.generate(
        AiSessionContext(
          threshold: 60,
          results: [
            result(TestKind.voice, 28, metrics: {'vocal_tremor_hz': 4.8, 'hnr_db': 18.4}),
          ],
          previousTestAverages: {TestKind.voice: 30},
        ),
      );
      expect(report.trend, ProgressTrend.stable);
      expect(report.highlights.any((h) => h.contains('4,8 Hz') || h.contains('4.8 Hz')), isTrue);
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
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final store = MotorStateStore(prefs, userId: 'p-1');
      await store.add(MotorStateKind.on, at: now.subtract(const Duration(hours: 3)));
      await store.add(MotorStateKind.off, at: now.subtract(const Duration(hours: 1)));
      final entries = await store.add(MotorStateKind.on, at: now);
      final summary = MotorStateStore.summarize(entries, from: now.subtract(const Duration(days: 1)));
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
      final report = AiProgressReportGenerator.generate(
        AiSessionContext(threshold: 60, session: session, motorSummary: summary),
      );
      expect(report.highlights.any((h) => h.contains('2 ON') && h.contains('1 OFF')), isTrue);

      final samples = [
        SampleRecord(at: now, frequency: 4.5, rms: 8, index: 26, state: HandState.rest, fingers: const [20, 30]),
        SampleRecord(at: now.add(const Duration(minutes: 2)), frequency: 4.7, rms: 9, index: 30, state: HandState.rest, fingers: const [25, 35]),
      ];
      final pdfBytes = await ExportService.buildPdf(session, samples, const [], aiReport: report);
      expect(pdfBytes.length, greaterThan(1000));
    });
  });
}
