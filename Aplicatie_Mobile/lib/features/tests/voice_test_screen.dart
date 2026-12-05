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

import '../../l10n/messages.dart';
import '../../app.dart';
import '../../core/contract.dart';
import '../../core/tests.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/db/models.dart';
import '../../services/feedback.dart';
import '../../services/voice_api.dart';
import '../../state/providers.dart';
import '../../ui/ui.dart';
import 'test_picker_screen.dart';
import 'test_widgets.dart';

enum _VoicePhase { intro, countdown, recording, analyzing, result }

/// Testul vocal AI: înregistrează 5 secunde de vocală susținută („Aaaa”) și trimite la serverul Python.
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
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _voice.say('${TestKind.voice.title}. ${TestKind.voice.instruction}');
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _recorder.dispose();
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
    final status = await Permission.microphone.request();
    if (!status.isGranted) {
      if (mounted) {
        showMessage(tr('Este nevoie de permisiunea pentru microfon ca să facem testul vocal.'));
      }
      return;
    }

    setState(() {
      _error = null;
      _result = null;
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
          // Pe iPhone: sunetele de după înregistrare (ghidarea vocală) rămân în difuzorul principal.
          iosConfig: IosRecordConfig(categoryOptions: [IosAudioCategoryOption.defaultToSpeaker, IosAudioCategoryOption.allowBluetooth]),
        ),
        path: path,
      );
      _wavPath = path;
      _startedAt = DateTime.now();
      _elapsed = 0;
      HapticFeedback.heavyImpact();
      _voice.say(tr('Acum.'));
      setState(() => _phase = _VoicePhase.recording);

      final targetSec = TestKind.voice.seconds;
      _timer = Timer.periodic(const Duration(milliseconds: 100), (t) {
        final e = t.tick / 10;
        if (e >= targetSec) {
          t.cancel();
          _finishRecording();
        } else if (mounted) {
          setState(() => _elapsed = e);
        }
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _phase = _VoicePhase.intro;
          _error = tr('Nu am putut porni microfonul: {0}', [e]);
        });
      }
    }
  }

  Future<void> _stopEarly() async {
    _timer?.cancel();
    try {
      await _recorder.stop();
    } catch (_) {}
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
      setState(() {
        _phase = _VoicePhase.intro;
        _error = tr('Înregistrarea audio a eșuat. Încearcă din nou.');
      });
      return;
    }

    var baseUrl = ref.read(settingsProvider).voiceServerUrl;
    // Pe un telefon real, adresa implicită (127.0.0.1) nu duce la calculator: caută serverul în
    // rețeaua Wi-Fi și ține minte adresa găsită.
    final found = await _api.findServer(baseUrl);
    if (found != null && found != baseUrl) {
      baseUrl = found;
      ref.read(settingsProvider.notifier).update((s) => s.copyWith(voiceServerUrl: found));
    }
    if (!mounted) return;
    try {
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
    }
  }

  Future<void> _saveResult() async {
    final res = _result;
    if (res == null || _saving) return;
    setState(() => _saving = true);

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
  }

  @override
  Widget build(BuildContext context) {
    final serverUrl = ref.watch(settingsProvider.select((s) => s.voiceServerUrl));
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(AppSizes.pagePadding, 16, AppSizes.pagePadding, 24),
          child: switch (_phase) {
            _VoicePhase.intro => _buildIntro(serverUrl),
            _VoicePhase.countdown => _buildCountdown(),
            _VoicePhase.recording => _buildRecording(),
            _VoicePhase.analyzing => _buildAnalyzing(),
            _VoicePhase.result => _buildResult(),
          },
        ),
      ),
    );
  }

  Widget _buildIntro(String serverUrl) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        BackHeader(title: tr('Tremor vocal (AI)'), subtitle: tr('Analiză acustică · 5 secunde')),
        const SizedBox(height: 18),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(color: AppColors.accentSoft, borderRadius: BorderRadius.circular(14)),
                    child: Icon(Symbols.mic_rounded, color: AppColors.accent, size: 28),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text(tr('Cum faci testul'), style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                tr(
                  '1. Așază-te într-un loc liniștit și ține telefonul la ~20 cm de gură.\n2. După numărătoare, spune vocala „Aaaa” pe un ton constant timp de 5 secunde.\n3. Modelul AI analizează stabilitatea vocii (jitter, shimmer, HNR).',
                ),
                style: TextStyle(fontSize: 17, height: 1.45),
              ),
              const SizedBox(height: 12),
              Text(tr('Server AI: {0}', [serverUrl]), style: TextStyle(fontSize: 14, color: AppColors.textMuted)),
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
        GradientButton(label: tr('Încep testul vocal'), icon: Symbols.mic_rounded, onPressed: _begin),
      ],
    );
  }

  Widget _buildCountdown() {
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
    final total = TestKind.voice.seconds;
    final left = (total - _elapsed).clamp(0, total.toDouble()).ceil();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        BackHeader(title: tr('Spune „Aaaa”'), subtitle: tr('Păstrează tonul constant')),
        Expanded(
          child: Center(
            child: CountdownRing(fraction: (1 - _elapsed / total).clamp(0, 1), label: '$left', caption: tr('secunde rămase')),
          ),
        ),
        OutlineBigButton(icon: Symbols.stop_rounded, title: tr('Oprește'), centered: true, onPressed: _stopEarly),
      ],
    );
  }

  Widget _buildAnalyzing() {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        CircularProgressIndicator(),
        SizedBox(height: 18),
        Text(tr('Analizez înregistrarea vocală...'), style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
        SizedBox(height: 6),
        Text(tr('Extrag jitter, shimmer, HNR și scorul AI'), style: TextStyle(fontSize: 16)),
      ],
    );
  }

  Widget _buildResult() {
    final res = _result!;
    final sev = Severity.fromIndex(res.voiceTremorIndex);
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
              child: Text(tr('Analiză vocală gata'), style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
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
                      tr('Probabilitate model: {0}%', [(res.parkinsonProbability * 100).round()]),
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
        MetricGrid(
          children: [
            MetricTile(label: 'Jitter', value: '${res.jitterPct.toStringAsFixed(2)} %', sub: tr('instabilitate frecvență')),
            MetricTile(label: 'Shimmer', value: '${res.shimmerPct.toStringAsFixed(2)} %', sub: tr('instabilitate amplitudine')),
            MetricTile(label: 'HNR', value: tr('{0} dB', [res.hnrDb.toStringAsFixed(1)]), sub: tr('claritate armonică')),
            MetricTile(label: tr('Pitch (F0)'), value: tr('{0} Hz', [res.f0Hz.round()]), sub: tr('frecvență fundamentală')),
          ],
        ),
        const SizedBox(height: 12),
        Text(
          tr('Acest scor este un indicator orientativ de monitorizare vocală și nu înlocuiește consultul medical.'),
          style: TextStyle(fontSize: 14, color: AppColors.textMuted),
        ),
        const SizedBox(height: 20),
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
