import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../app.dart';
import '../../core/contract.dart';
import '../../core/format.dart';
import '../../core/tests.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/db/models.dart';
import '../../data/motor_state.dart';
import '../../l10n/messages.dart';
import '../../services/ai_progress_report.dart';
import '../../services/feedback.dart';
import '../../services/spiral_analysis.dart';
import '../../state/providers.dart';
import '../../ui/ui.dart';
import 'test_picker_screen.dart';

/// Testul clinic al Spiralei lui Arhimede pe ecran: desenare ghidată + analiză matematică a tremorului.
class SpiralTestScreen extends ConsumerStatefulWidget {
  const SpiralTestScreen({super.key});

  @override
  ConsumerState<SpiralTestScreen> createState() => _SpiralTestScreenState();
}

class _SpiralTestScreenState extends ConsumerState<SpiralTestScreen> {
  final List<SpiralSample> _samples = [];
  DateTime? _startedAt;
  DateTime? _endedAt;
  Size _canvasSize = Size.zero;
  SpiralAnalysisResult? _result;
  double? _previousAvg;
  bool _saving = false;
  late final VoiceGuide _voice;

  @override
  void initState() {
    super.initState();
    _voice = ref.read(voiceGuideProvider);
    _loadPrevious();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _voice.say('${TestKind.spiral.title}. ${TestKind.spiral.instruction}');
    });
  }

  Future<void> _loadPrevious() async {
    try {
      final db = ref.read(databaseProvider);
      final simulated = ref.read(settingsProvider).demoMode;
      final prev = await db.resultsOf(TestKind.spiral.id, simulated: simulated, limit: 7);
      if (prev.isNotEmpty && mounted) {
        setState(() => _previousAvg = prev.map((e) => e.value).reduce((a, b) => a + b) / prev.length);
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _voice.stop();
    super.dispose();
  }

  void _clear() {
    Haptics.selection();
    setState(() {
      _samples.clear();
      _startedAt = null;
      _endedAt = null;
      _result = null;
    });
  }

  void _onPanStart(DragStartDetails d) {
    if (_result != null) return;
    Haptics.light();
    setState(() {
      _samples.clear();
      _startedAt = DateTime.now();
      _samples.add(SpiralSample(position: d.localPosition, timeMs: DateTime.now().millisecondsSinceEpoch));
    });
  }

  void _onPanUpdate(DragUpdateDetails d) {
    if (_result != null) return;
    setState(() {
      _samples.add(SpiralSample(position: d.localPosition, timeMs: DateTime.now().millisecondsSinceEpoch));
    });
  }

  void _analyze() {
    if (_canvasSize.isEmpty) return;
    final center = _canvasSize.center(Offset.zero);
    final maxR = (_canvasSize.shortestSide / 2) - 22;
    final res = SpiralAnalyzer.analyze(_samples, center: center, maxRadius: maxR);
    if (res == null) {
      Haptics.medium();
      showMessage(tr('Desenează spirala din centru spre margine cel puțin o tură completă.'));
      return;
    }
    Haptics.light();
    _voice.say(tr('Analiza spiralei este gata.'));
    setState(() {
      _endedAt = DateTime.now();
      _result = res;
    });
  }

  Future<void> _save() async {
    final res = _result;
    if (res == null || _saving) return;
    setState(() => _saving = true);

    try {
      final db = ref.read(databaseProvider);
      final simulated = ref.read(settingsProvider).demoMode;
      final start = _startedAt ?? DateTime.now().subtract(const Duration(seconds: 10));
      final end = _endedAt ?? DateTime.now();

      final sessionId = await db.startSession(at: start, activity: HandState.action, simulated: simulated, kind: SessionKind.test);
      await db.addTestResult(
        sessionId,
        TestResultRecord(
          test: TestKind.spiral.id,
          startedAt: start,
          endedAt: end,
          value: res.tremorIndex.toDouble(),
          metrics: res.toMetrics(),
          trace: res.traceErrors,
        ),
      );
      await db.setNote(
        sessionId,
        tr('Spirala lui Arhimede · indice {0} · deviație {1} %', [res.tremorIndex, res.radialErrorPct.toStringAsFixed(1)]),
      );
      await db.finishSession(sessionId, at: end);

      ref.invalidate(historyProvider);
      ref.invalidate(lastResultsProvider);
      if (!mounted) return;
      Navigator.of(context).popUntil((r) => r.isFirst);
      ref.read(patientTabProvider.notifier).go(Tabs.history);
      showMessage(tr('Testul spiralei a fost salvat în Istoric.'));
    } catch (_) {
      if (mounted) {
        setState(() => _saving = false);
        showMessage(tr('Nu am putut salva. Încearcă din nou.'));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(AppSizes.pagePadding, 16, AppSizes.pagePadding, 20),
          child: _result == null ? _buildDraw(context) : _buildResult(context, _result!),
        ),
      ),
    );
  }

  Widget _buildDraw(BuildContext context) {
    final tr = translationsOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        BackHeader(title: tr('Spirala lui Arhimede'), subtitle: tr('Urmărește linia din centru spre margine')),
        const SizedBox(height: 14),
        Expanded(
          child: AppCard(
            padding: const EdgeInsets.all(10),
            child: LayoutBuilder(
              builder: (context, constraints) {
                _canvasSize = Size(constraints.maxWidth, constraints.maxHeight);
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onPanStart: _onPanStart,
                  onPanUpdate: _onPanUpdate,
                  child: CustomPaint(
                    size: _canvasSize,
                    painter: _SpiralPainter(
                      samples: _samples,
                      sampleCount: _samples.length,
                      guideColor: AppColors.borderStrong,
                      strokeColor: AppColors.accent,
                      startColor: AppColors.ok,
                    ),
                  ),
                );
              },
            ),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _samples.isEmpty ? null : _clear,
                icon: const Icon(Symbols.refresh_rounded),
                label: Text(tr('Șterge')),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 2,
              child: GradientButton(
                label: tr('Analizează'),
                icon: Symbols.analytics_rounded,
                height: 56,
                onPressed: _samples.length < 18 ? null : _analyze,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildResult(BuildContext context, SpiralAnalysisResult res) {
    final tr = translationsOf(context);
    final sev = Severity.fromIndex(res.tremorIndex);
    final threshold = ref.watch(settingsProvider.select((s) => s.alertThreshold));
    final simulated = ref.watch(settingsProvider.select((s) => s.demoMode));
    final motorSummary = MotorStateStore.summarize(
      ref.watch(motorStateProvider),
      from: DateTime.now().subtract(const Duration(days: 7)),
    );
    final start = _startedAt ?? DateTime.now().subtract(const Duration(seconds: 10));
    final end = _endedAt ?? DateTime.now();
    final aiReport = AiProgressReportGenerator.generate(
      AiSessionContext(
        threshold: threshold,
        results: [
          TestResultRecord(
            test: TestKind.spiral.id,
            startedAt: start,
            endedAt: end,
            value: res.tremorIndex.toDouble(),
            metrics: res.toMetrics(),
            trace: res.traceErrors,
          ),
        ],
        previousTestAverages: {TestKind.spiral: ?_previousAvg},
        simulated: simulated,
        motorSummary: motorSummary,
      ),
    );

    return ListView(
      children: [
        Row(
          children: [
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(color: AppColors.okBg, shape: BoxShape.circle),
              child: Icon(Symbols.check_rounded, color: AppColors.ok, size: 30),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(tr('Analiza spiralei gata'), style: const TextStyle(fontSize: 25, fontWeight: FontWeight.w800)),
                  Text(tr('Acoperire {0} % · {1} s', [res.coveragePct.round(), res.durationSec.toStringAsFixed(1)]),
                      style: TextStyle(fontSize: 15, color: AppColors.textMuted)),
                ],
              ),
            ),
            IconButton(
              tooltip: tr('Închide'),
              onPressed: () => Navigator.of(context).pop(),
              icon: const Icon(Symbols.close_rounded, size: 26),
            ),
          ],
        ),
        const SizedBox(height: 14),
        AppCard(
          child: Row(
            children: [
              SizedBox.square(
                dimension: 108,
                child: CustomPaint(
                  painter: _SpiralPainter(
                    samples: _samples,
                    sampleCount: _samples.length,
                    sourceSize: _canvasSize,
                    guideColor: AppColors.borderStrong,
                    strokeColor: AppColors.accent,
                    startColor: AppColors.ok,
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SectionLabel(tr('Indice spirală')),
                    const SizedBox(height: 4),
                    Text('${res.tremorIndex}', style: const TextStyle(fontSize: 42, fontWeight: FontWeight.w800, height: 1)),
                    const SizedBox(height: 8),
                    SeverityChip(sev),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        AiReportCard(report: aiReport),
        const SizedBox(height: 12),
        AppCard(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          child: Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              tilePadding: EdgeInsets.zero,
              childrenPadding: const EdgeInsets.only(bottom: 10),
              title: Text(tr('Detalii tehnice'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
              children: [
                MetricGrid(
                  children: [
                    MetricTile(
                      label: tr('Deviație radială'),
                      value: '${res.radialErrorPct.toStringAsFixed(1)} %',
                      sub: tr('față de spirala ideală'),
                    ),
                    MetricTile(
                      label: tr('Oscilație tremor'),
                      value: '${res.oscillationPct.toStringAsFixed(2)} %',
                      sub: res.tremorFreqHz > 0 ? tr('{0} Hz detectați', [Fmt.hz(res.tremorFreqHz)]) : tr('trasare lină'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 18),
        GradientButton(
          label: _saving ? tr('Se salvează…') : tr('Salvează în Istoric'),
          icon: Symbols.save_rounded,
          onPressed: _saving ? null : _save,
        ),
        const SizedBox(height: 10),
        OutlineBigButton(icon: Symbols.replay_rounded, title: tr('Repetă spirala'), centered: true, onPressed: _saving ? null : _clear),
      ],
    );
  }
}

class _SpiralPainter extends CustomPainter {
  _SpiralPainter({
    required this.samples,
    required this.sampleCount,
    required this.guideColor,
    required this.strokeColor,
    required this.startColor,
    this.sourceSize,
  });

  final List<SpiralSample> samples;
  final int sampleCount;
  final Color guideColor;
  final Color strokeColor;
  final Color startColor;
  final Size? sourceSize;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final maxR = (size.shortestSide / 2) - (sourceSize == null ? 22 : 6);
    if (maxR <= 4) return;

    // Spirala ideală (ghidaj).
    final ideal = SpiralAnalyzer.idealSpiral(center, maxR);
    final guidePath = Path()..moveTo(ideal.first.dx, ideal.first.dy);
    for (final p in ideal.skip(1)) {
      guidePath.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(
      guidePath,
      Paint()
        ..color = guideColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = sourceSize == null ? 3 : 1.5
        ..strokeCap = StrokeCap.round,
    );

    // Punct de start în centru.
    canvas.drawCircle(center, sourceSize == null ? 8 : 3, Paint()..color = startColor);

    if (samples.length < 2) return;
    final src = sourceSize ?? size;
    final srcCenter = src.center(Offset.zero);
    final srcMaxR = sourceSize == null ? maxR : ((src.shortestSide / 2) - 22).clamp(1.0, double.infinity);
    final scale = sourceSize == null ? 1.0 : (maxR / srcMaxR);
    Offset mapPoint(Offset p) => center + (p - srcCenter) * scale;
    final first = mapPoint(samples.first.position);
    final drawn = Path()..moveTo(first.dx, first.dy);
    for (final s in samples.skip(1)) {
      final pt = mapPoint(s.position);
      drawn.lineTo(pt.dx, pt.dy);
    }
    canvas.drawPath(
      drawn,
      Paint()
        ..color = strokeColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = sourceSize == null ? 4.5 : 2.2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_SpiralPainter old) => old.sampleCount != sampleCount || old.sourceSize != sourceSize;
}
