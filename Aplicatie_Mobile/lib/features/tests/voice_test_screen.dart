import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:record/record.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../app.dart';
import '../../core/backend.dart';
import '../../core/contract.dart';
import '../../core/format.dart';
import '../../core/tests.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/db/models.dart';
import '../../l10n/messages.dart';
import '../../services/ai_progress_report.dart';
import '../../services/feedback.dart';
import '../../services/voice_api.dart';
import '../../state/providers.dart';
import '../../ui/ui.dart';
import 'test_picker_screen.dart';
import 'test_widgets.dart';

enum _VoicePhase { intro, countdown, recording, analyzing, result }

/// Testul vocal AI: înregistrează 5 secunde de vocală susținută („Aaaa”) cu nivel audio live și raport AI de progres.
class VoiceTestScreen extends ConsumerStatefulWidget {
  const VoiceTestScreen({super.key});

  @override
  ConsumerState<VoiceTestScreen> createState() => _VoiceTestScreenState();
}

class _VoiceTestScreenState extends ConsumerState<VoiceTestScreen> {
  final _recorder = AudioRecorder();
  final _api = const VoiceApiClient();
  late final VoiceGuide _voice;

  _VoicePhase _phase = _VoicePhase.intro;
  int _count = 3;
  double _elapsed = 0;
  double _micLevel = 0;
  double? _previousVoiceAvg;
  Timer? _timer;
  DateTime? _startedAt;
  DateTime? _endedAt;
  String? _wavPath;
  String? _error;
  VoiceAnalysisResult? _result;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _voice = ref.read(voiceGuideProvider);
    _wakelock(true);
    _loadPreviousVoiceAvg();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _voice.say('${TestKind.voice.title}. ${TestKind.voice.instruction}');
    });
  }

  Future<void> _loadPreviousVoiceAvg() async {
    try {
      final db = ref.read(databaseProvider);
      final simulated = ref.read(settingsProvider).demoMode;
      final prev = await db.resultsOf(TestKind.voice.id, simulated: simulated, limit: 7);
      if (prev.isNotEmpty && mounted) {
        setState(() => _previousVoiceAvg = prev.map((e) => e.value).reduce((a, b) => a + b) / prev.length);
      }
    } catch (_) {}
  }

  void _cleanupTempWav([String? extraPath]) {
    final paths = {?_wavPath, ?extraPath};
    _wavPath = null;
    for (final path in paths) {
      try {
        final f = File(path);
        if (f.existsSync()) f.deleteSync();
      } catch (_) {}
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _recorder.dispose();
    _cleanupTempWav();
    _wakelock(false);
    _voice.stop();
    super.dispose();
  }

  Future<void> _wakelock(bool on) async {
    try {
      on ? await WakelockPlus.enable() : await WakelockPlus.disable();
    } catch (_) {}
  }

  Future<void> _begin() async {
    final granted = Platform.isIOS ? await _recorder.hasPermission() : (await Permission.microphone.request()).isGranted;
    if (!mounted) return;
    if (!granted) {
      showMessage(tr('Este nevoie de permisiunea pentru microfon ca să facem testul vocal.'));
      return;
    }

    setState(() {
      _error = null;
      _result = null;
      _micLevel = 0;
      _phase = _VoicePhase.countdown;
      _count = 3;
    });
    HapticFeedback.selectionClick();
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (_count <= 1) {
        t.cancel();
        _startRecording();
      } else {
        HapticFeedback.selectionClick();
        setState(() => _count--);
      }
    });
  }

  Future<void> _startRecording() async {
    try {
      final dir = await getTemporaryDirectory();
      final path = p.join(dir.path, 'voice_test_${DateTime.now().millisecondsSinceEpoch}.wav');
      await _recorder.start(
        const RecordConfig(
          encoder: AudioEncoder.wav,
          sampleRate: 16000,
          numChannels: 1,
          iosConfig: IosRecordConfig(categoryOptions: [IosAudioCategoryOption.defaultToSpeaker, IosAudioCategoryOption.allowBluetooth]),
        ),
        path: path,
      );
      if (!mounted) {
        try {
          await _recorder.stop();
        } catch (_) {}
        _cleanupTempWav(path);
        return;
      }
      _wavPath = path;
      _startedAt = DateTime.now();
      _elapsed = 0;
      _micLevel = 0;
      HapticFeedback.heavyImpact();
      _voice.say(tr('Acum.'));
      setState(() => _phase = _VoicePhase.recording);

      final targetSec = TestKind.voice.seconds;
      _timer = Timer.periodic(const Duration(milliseconds: 100), (t) async {
        final e = t.tick / 10;
        if (e >= targetSec) {
          t.cancel();
          _finishRecording();
          return;
        }
        double level = _micLevel;
        try {
          final amp = await _recorder.getAmplitude();
          // Normalizează dBFS (-50 dB .. -5 dB) în 0.0 .. 1.0 pentru afișaj lin.
          final norm = ((amp.current + 50.0) / 45.0).clamp(0.0, 1.0);
          level = 0.6 * norm + 0.4 * _micLevel;
        } catch (_) {}
        if (mounted) {
          setState(() {
            _elapsed = e;
            _micLevel = level;
          });
        }
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _phase = _VoicePhase.intro;
          _error = tr('Nu am putut porni microfonul. Verifică permisiunea din setările telefonului.');
        });
      }
    }
  }

  Future<void> _stopEarly() async {
    _timer?.cancel();
    String? path;
    try {
      path = await _recorder.stop();
    } catch (_) {}
    _cleanupTempWav(path);
    if (mounted) setState(() => _phase = _VoicePhase.intro);
  }

  Future<void> _finishRecording() async {
    String? recordedPath;
    try {
      recordedPath = await _recorder.stop();
    } catch (_) {
      recordedPath = _wavPath;
    }
    _endedAt = DateTime.now();
    HapticFeedback.heavyImpact();
    SystemSound.play(SystemSoundType.alert);
    _voice.say(tr('Gata. Analizez.'));
    if (!mounted) return;
    setState(() => _phase = _VoicePhase.analyzing);

    final path = recordedPath ?? _wavPath;
    if (path == null || !await File(path).exists()) {
      _cleanupTempWav(path);
      if (!mounted) return;
      setState(() {
        _phase = _VoicePhase.intro;
        _error = tr('Înregistrarea audio a eșuat. Încearcă din nou.');
      });
      return;
    }

    try {
      var baseUrl = Backend.hasCloudVoiceServer ? Backend.voiceServerUrl : ref.read(settingsProvider).voiceServerUrl;
      final found = await _api.findServer(baseUrl);
      if (found != null) {
        if (found != ref.read(settingsProvider).voiceServerUrl) {
          ref.read(settingsProvider.notifier).update((s) => s.copyWith(voiceServerUrl: found));
        }
        baseUrl = found;
      } else if (Backend.hasCloudVoiceServer) {
        // Pe cloud (Render), serverul poate fi în cold-start (> 4 s): încercăm tot adresa HTTPS cu timeout de 25 s.
        baseUrl = Backend.voiceServerUrl;
      }
      if (!mounted) return;
      final res = await _api.analyzeWav(baseUrl, path);
      if (!mounted) return;
      setState(() {
        _result = res;
        _phase = _VoicePhase.result;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _phase = _VoicePhase.intro;
        _error = e.toString();
      });
    } finally {
      _cleanupTempWav(path);
    }
  }

  Future<void> _saveResult() async {
    final res = _result;
    if (res == null || _saving) return;
    setState(() => _saving = true);

    try {
      final db = ref.read(databaseProvider);
      final simulated = ref.read(settingsProvider).demoMode;
      final start = _startedAt ?? DateTime.now().subtract(Duration(seconds: TestKind.voice.seconds));
      final end = _endedAt ?? DateTime.now();

      final sessionId = await db.startSession(at: start, activity: HandState.rest, simulated: simulated, kind: SessionKind.test);
      await db.addTestResult(
        sessionId,
        TestResultRecord(
          test: TestKind.voice.id,
          startedAt: start,
          endedAt: end,
          value: res.voiceTremorIndex.toDouble(),
          metrics: res.toMetrics(),
        ),
      );
      await db.setNote(
        sessionId,
        tr('Test vocal AI ({0}) · Jitter {1}% · HNR {2} dB', [res.severity, res.jitterPct.toStringAsFixed(2), res.hnrDb.toStringAsFixed(1)]),
      );
      await db.finishSession(sessionId, at: end);

      ref.invalidate(historyProvider);
      ref.invalidate(lastResultsProvider);
      if (!mounted) return;
      Navigator.of(context).popUntil((r) => r.isFirst);
      ref.read(patientTabProvider.notifier).go(Tabs.history);
      showMessage(tr('Testul vocal a fost salvat în Istoric.'));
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
          padding: const EdgeInsets.fromLTRB(AppSizes.pagePadding, 16, AppSizes.pagePadding, 24),
          child: switch (_phase) {
            _VoicePhase.intro => _buildIntro(),
            _VoicePhase.countdown => _buildCountdown(),
            _VoicePhase.recording => _buildRecording(),
            _VoicePhase.analyzing => _buildAnalyzing(),
            _VoicePhase.result => _buildResult(),
          },
        ),
      ),
    );
  }

  Widget _buildIntro() {
    final tr = translationsOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        BackHeader(title: tr('Voce AI'), subtitle: tr('5 secunde · fără mănușă')),
        const SizedBox(height: 20),
        AppCard(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
          child: Column(
            children: [
              Container(
                width: 84,
                height: 84,
                decoration: BoxDecoration(color: AppColors.accentSoft, shape: BoxShape.circle),
                child: Icon(Symbols.mic_rounded, color: AppColors.accentDark, size: 44),
              ),
              const SizedBox(height: 18),
              Text(
                tr('Spune „Aaaa” constant timp de 5 secunde, într-un loc liniștit.'),
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700, height: 1.35),
              ),
            ],
          ),
        ),
        if (_error != null) ...[
          const SizedBox(height: 14),
          AppCard(
            color: AppColors.warningBg,
            child: Text(
              _error!,
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.warningFg),
            ),
          ),
        ],
        const Spacer(),
        GradientButton(label: tr('Începe'), icon: Symbols.mic_rounded, onPressed: _begin),
      ],
    );
  }

  Widget _buildCountdown() {
    final tr = translationsOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        BackHeader(title: tr('Pregătește-te'), subtitle: tr('Spune „Aaaa” după semnal')),
        Expanded(
          child: Center(
            child: CountdownRing(fraction: _count / 3, label: '$_count', caption: tr('începem imediat')),
          ),
        ),
      ],
    );
  }

  Widget _buildRecording() {
    final tr = translationsOf(context);
    final total = TestKind.voice.seconds;
    final left = (total - _elapsed).clamp(0, total.toDouble()).ceil();
    final hearingVoice = _micLevel > 0.14;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        BackHeader(title: tr('Spune „Aaaa”'), subtitle: tr('Păstrează tonul constant')),
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              CountdownRing(fraction: (1 - _elapsed / total).clamp(0, 1), label: '$left', caption: tr('secunde rămase')),
              const SizedBox(height: 24),
              AppCard(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Icon(Symbols.graphic_eq_rounded, size: 20, color: hearingVoice ? AppColors.ok : AppColors.textMuted),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            hearingVoice ? tr('Vocea se aude clar') : tr('Vorbește puțin mai tare sau mai aproape'),
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: hearingVoice ? AppColors.okFg : AppColors.textMuted,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: LinearProgressIndicator(
                        value: _micLevel.clamp(0.04, 1.0),
                        minHeight: 10,
                        backgroundColor: AppColors.track,
                        color: hearingVoice ? AppColors.ok : AppColors.accent,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        OutlineBigButton(icon: Symbols.stop_rounded, title: tr('Oprește'), centered: true, onPressed: _stopEarly),
      ],
    );
  }

  Widget _buildAnalyzing() {
    final tr = translationsOf(context);
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const CircularProgressIndicator(),
        const SizedBox(height: 18),
        Text(tr('Analizez înregistrarea vocală...'), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
        const SizedBox(height: 6),
        Text(tr('Extrag jitter, shimmer, HNR și scorul AI'), style: const TextStyle(fontSize: 16)),
      ],
    );
  }

  Widget _buildResult() {
    final tr = translationsOf(context);
    final res = _result!;
    final sev = Severity.fromIndex(res.voiceTremorIndex);
    final start = _startedAt ?? DateTime.now().subtract(Duration(seconds: TestKind.voice.seconds));
    final end = _endedAt ?? DateTime.now();
    final threshold = ref.watch(settingsProvider.select((s) => s.alertThreshold));
    final simulated = ref.watch(settingsProvider.select((s) => s.demoMode));
    final aiReport = AiProgressReportGenerator.generate(
      AiSessionContext(
        threshold: threshold,
        results: [
          TestResultRecord(
            test: TestKind.voice.id,
            startedAt: start,
            endedAt: end,
            value: res.voiceTremorIndex.toDouble(),
            metrics: res.toMetrics(),
          ),
        ],
        previousTestAverages: {TestKind.voice: ?_previousVoiceAvg},
        simulated: simulated,
      ),
    );
    final qualityText = switch (res.recordingQuality) {
      'good' => tr('Calitate bună'),
      'fair' => tr('Calitate medie'),
      _ => tr('Zgomot de fond ridicat'),
    };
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
                  Text(tr('Analiză vocală gata'), style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
                  Text(qualityText, style: TextStyle(fontSize: 15, color: AppColors.textMuted)),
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
        const SizedBox(height: 16),
        AppCard(
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr('INDICE TREMOR VOCAL (AI)'),
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AppColors.textMuted),
                    ),
                    const SizedBox(height: 6),
                    Text('${res.voiceTremorIndex}', style: const TextStyle(fontSize: 44, fontWeight: FontWeight.w800, height: 1)),
                    const SizedBox(height: 4),
                    Text(
                      res.vocalTremorHz >= 3.0 && res.vocalTremorHz <= 8.0
                          ? tr('Modulație vocală: {0} Hz', [Fmt.hz(res.vocalTremorHz)])
                          : tr('Voce fără modulație ritmică de tremor'),
                      style: TextStyle(fontSize: 15, color: AppColors.textMuted),
                    ),
                  ],
                ),
              ),
              SeverityChip(sev),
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
                    MetricTile(label: 'Jitter', value: '${res.jitterPct.toStringAsFixed(2)} %', sub: tr('instabilitate frecvență')),
                    MetricTile(label: 'Shimmer', value: '${res.shimmerPct.toStringAsFixed(2)} %', sub: tr('instabilitate amplitudine')),
                    MetricTile(label: 'HNR', value: tr('{0} dB', [res.hnrDb.toStringAsFixed(1)]), sub: tr('claritate armonică')),
                    MetricTile(label: tr('Pitch (F0)'), value: tr('{0} Hz', [res.f0Hz.round()]), sub: tr('frecvență fundamentală')),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 18),
        GradientButton(
          label: _saving ? tr('Se salvează...') : tr('Salvează în Istoric'),
          icon: Symbols.save_rounded,
          onPressed: _saving ? null : _saveResult,
        ),
        const SizedBox(height: 10),
        OutlineBigButton(
          icon: Symbols.replay_rounded,
          title: tr('Repetă testul vocal'),
          centered: true,
          onPressed: _saving ? null : _begin,
        ),
      ],
    );
  }
}
