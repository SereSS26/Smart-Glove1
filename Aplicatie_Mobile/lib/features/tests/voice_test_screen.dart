import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../app.dart';
import '../../core/contract.dart';
import '../../core/fit_words.dart';
import '../../core/leave_guard.dart';
import '../../core/tests.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/db/models.dart';
import '../../l10n/messages.dart';
import '../../services/feedback.dart';
import '../../services/phone_settings.dart';
import '../../services/voice/voice_analysis.dart';
import '../../services/voice/voice_api.dart';
import '../../services/voice/voice_recorder.dart';
import '../../services/voice/voice_texts.dart';
import '../../state/hold.dart';
import '../../state/providers.dart';
import '../../state/voice_providers.dart';
import '../../ui/ui.dart';
import 'test_picker_screen.dart';
import 'test_widgets.dart';
import 'voice_details.dart';

enum _Step { intro, countdown, recording, checking, review, analyzing, result }

/// Testul vocal, pas cu pas: pregătire, un „Aaaa” de 6 secunde cu nivelul sunetului în direct,
/// ascultarea înregistrării, apoi rezultatul față de nivelul obișnuit al persoanei.
class VoiceTestScreen extends ConsumerStatefulWidget {
  const VoiceTestScreen({super.key});

  @override
  ConsumerState<VoiceTestScreen> createState() => _VoiceTestScreenState();
}

class _VoiceTestScreenState extends ConsumerState<VoiceTestScreen> {
  late final VoiceRecorder _recorder;
  late final VoicePlayer _player;
  late final VoiceGuide _guide;
  StreamSubscription<bool>? _playing;

  _Step _step = _Step.intro;
  Timer? _timer;
  int _count = 3;
  double _elapsed = 0;
  double _db = -60;
  VoiceLevel _level = VoiceLevel.quiet;
  bool _isPlaying = false;

  /// Sfatul de după o înregistrare refuzată, sau problema microfonului.
  String? _advice;
  bool _microphoneBlocked = false;

  VoiceClip? _clip;
  VoiceAnalysis? _onPhone;
  VoiceAnalysis? _result;
  DateTime? _startedAt;
  bool _saving = false;

  /// Crește la fiecare încercare: un răspuns întârziat al celei vechi nu mai schimbă ecranul.
  int _run = 0;

  @override
  void initState() {
    super.initState();
    _recorder = ref.hold(voiceRecorderProvider);
    _player = ref.hold(voicePlayerProvider);
    _guide = ref.hold(voiceGuideProvider);
    ref.hold(voiceServerProvider);
    _wakelock(true);
    _playing = _player.playing.listen((on) {
      if (mounted) setState(() => _isPlaying = on);
    }, onError: (_) {});
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _guide.say('${TestKind.voice.title}. ${TestKind.voice.instruction}');
      // Serverul gratuit adoarme: se trezește cât timp omul se pregătește.
      ref.read(voiceServerProvider.notifier).wake();
    });
  }

  @override
  void dispose() {
    _run++;
    _timer?.cancel();
    _playing?.cancel();
    _wakelock(false);
    super.dispose();
  }

  Future<void> _wakelock(bool on) async {
    try {
      await WakelockPlus.toggle(enable: on);
    } catch (_) {
      // Ecranul se poate stinge, dar testul merge.
    }
  }

  void _fail(String advice, {bool microphone = false}) {
    if (!mounted) return;
    _timer?.cancel();
    Haptics.medium();
    setState(() {
      _step = _Step.intro;
      _advice = advice;
      _microphoneBlocked = microphone;
    });
    _guide.say(advice);
  }

  Future<void> _begin() async {
    if (ref.read(voiceApiProvider) != null && ref.read(voiceUploadConsentProvider) == null) {
      final allowed = await _askConsent();
      if (allowed == null || !mounted) return;
      await ref.read(voiceUploadConsentProvider.notifier).set(allowed);
      if (allowed) unawaited(ref.read(voiceServerProvider.notifier).wake());
    }
    await _player.stop();
    bool allowed;
    try {
      allowed = await _recorder.allowed();
    } catch (_) {
      allowed = false;
    }
    if (!mounted) return;
    if (!allowed) {
      _fail(tr('Aplicația nu are voie să folosească microfonul. Permite accesul ca să facem testul.'), microphone: true);
      return;
    }
    final run = ++_run;
    unawaited(_guide.stop());
    setState(() {
      _advice = null;
      _clip = _onPhone = _result = null;
      _count = 3;
      _db = -60;
      _level = VoiceLevel.quiet;
      _step = _Step.countdown;
    });
    HapticFeedback.selectionClick();
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_count > 1) {
        HapticFeedback.selectionClick();
        setState(() => _count--);
        // Microfonul pornește cu o secundă înainte de voce: așa se aude și cât zgomot e în cameră.
        if (_count == 1) unawaited(_startMicrophone(run));
      } else {
        timer.cancel();
        _record(run);
      }
    });
  }

  Future<void> _startMicrophone(int run) async {
    try {
      await _recorder.start((db, peak) {
        if (!mounted || run != _run) return;
        final smooth = db > _db ? db : _db * 0.7 + db * 0.3;
        setState(() {
          _db = smooth;
          _level = VoiceClip.levelOf(smooth, peak);
        });
      });
      if (run != _run) await _recorder.stop();
    } catch (_) {
      if (run == _run) {
        _fail(tr('Nu am putut porni microfonul. Închide alte aplicații care îl folosesc și încearcă din nou.'), microphone: true);
      }
    }
  }

  void _record(int run) {
    if (!mounted || run != _run) return;
    _startedAt = DateTime.now();
    HapticFeedback.heavyImpact();
    setState(() {
      _elapsed = 0;
      _step = _Step.recording;
    });
    _timer = Timer.periodic(const Duration(milliseconds: 100), (timer) {
      final seconds = timer.tick / 10; // Numără și pașii săriți cât timp telefonul era ocupat.
      if (seconds >= TestKind.voice.seconds) {
        timer.cancel();
        _finish(run);
      } else {
        setState(() => _elapsed = seconds);
      }
    });
  }

  Future<void> _finish(int run) async {
    HapticFeedback.heavyImpact();
    setState(() => _step = _Step.checking);
    PhoneVoiceCheck check;
    try {
      final clip = _clip = await _recorder.stop();
      check = await ref.read(phoneVoiceCheckProvider)(clip);
    } catch (_) {
      check = (analysis: null, refused: 'corrupt');
    }
    if (!mounted || run != _run) return;
    if (check.refused case final code?) {
      _fail(voiceAdvice(code));
      return;
    }
    _onPhone = check.analysis;
    _guide.say(tr('Gata. Poți asculta înregistrarea.'));
    setState(() => _step = _Step.review);
  }

  Future<void> _stopEarly() async {
    _run++;
    _timer?.cancel();
    setState(() => _step = _Step.intro);
    try {
      await _recorder.stop();
    } catch (_) {
      // Microfonul nu pornise încă.
    }
  }

  Future<void> _analyze() async {
    await _player.stop();
    final api = ref.read(voiceApiProvider);
    if (api == null || ref.read(voiceServerProvider) == VoiceServerStatus.phoneOnly) return _show(_onPhone!);
    final run = ++_run;
    setState(() => _step = _Step.analyzing);
    try {
      final result = await api.analyze(_clip!.toWav());
      if (mounted && run == _run) _show(result);
    } on VoiceApiException catch (e) {
      if (!mounted || run != _run) return;
      if (e.isRecordingProblem) {
        _fail(voiceAdvice(e.code));
      } else {
        ref.read(voiceServerProvider.notifier).failed();
        _show(_onPhone!);
      }
    }
  }

  void _show(VoiceAnalysis result) {
    _run++; // Un răspuns târziu al serverului nu mai înlocuiește rezultatul arătat.
    setState(() {
      _result = result;
      _step = _Step.result;
    });
  }

  Future<void> _save() async {
    final result = _result;
    if (result == null || _saving) return;
    setState(() => _saving = true);
    try {
      final db = ref.read(databaseProvider);
      final start = _startedAt!;
      final end = start.add(Duration(seconds: TestKind.voice.seconds));
      final id = await db.startSession(
        at: start,
        activity: HandState.rest,
        simulated: ref.read(phoneTestsSimulatedProvider),
        kind: SessionKind.test,
      );
      await db.addTestResult(
        id,
        TestResultRecord(
          test: TestKind.voice.id,
          startedAt: start,
          endedAt: end,
          value: result.index.toDouble(),
          metrics: result.toMetrics(),
        ),
      );
      await db.finishSession(id, at: end);
      ref.invalidate(historyProvider);
      ref.invalidate(lastResultsProvider);
      if (!mounted) return;
      Navigator.of(context).popUntil((r) => r.isFirst);
      ref.read(patientTabProvider.notifier).go(Tabs.history);
      showMessage(tr('Testul vocal a fost salvat în Istoric.'));
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      showMessage(tr('Nu am putut salva. Încearcă din nou.'));
    }
  }

  /// Vocea e o dată despre sănătate: pleacă de pe telefon doar cu acordul omului.
  Future<bool?> _askConsent() => showModalBottomSheet<bool>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (c) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(tr('Unde analizăm vocea?'), style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
            const SizedBox(height: 10),
            Text(
              tr(
                'Serverul adaugă măsuri utile medicului. Înregistrarea merge criptat, se analizează în memorie și nu se păstrează. Telefonul poate face singur o estimare, fără să trimită nimic.',
              ),
              style: const TextStyle(fontSize: 18, height: 1.4),
            ),
            const SizedBox(height: 18),
            GradientButton(label: tr('Pe server'), icon: Symbols.cloud_rounded, onPressed: () => Navigator.pop(c, true)),
            const SizedBox(height: 10),
            OutlineBigButton(
              icon: Symbols.smartphone_rounded,
              title: tr('Doar pe telefon'),
              centered: true,
              onPressed: () => Navigator.pop(c, false),
            ),
            const SizedBox(height: 12),
            Text(tr('Poți schimba oricând din Setări › Datele mele.'), style: TextStyle(fontSize: 16, color: AppColors.textMuted)),
          ],
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    final (title, subtitle) = switch (_step) {
      _Step.intro => (tr('Test vocal'), tr('6 secunde · fără mănușă')),
      _Step.countdown => (tr('Pregătește-te'), tr('Trage aer adânc')),
      _Step.recording => (tr('Spune „Aaaa”'), tr('pe același ton, fără pauză')),
      _Step.checking || _Step.analyzing => (tr('Analizez vocea'), null),
      _Step.review => (tr('Înregistrarea e bună'), tr('Ascult-o sau vezi rezultatul')),
      _Step.result => (tr('Rezultatul vocii'), null),
    };
    return LeaveGuard(
      active: _step != _Step.intro && !_saving,
      title: tr('Renunți la test?'),
      body: tr('Înregistrarea și rezultatul nesalvat se pierd.'),
      leaveLabel: tr('Renunț'),
      child: Scaffold(
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: ListView(
                // O poziție proprie pentru fiecare pas: rezultatul începe de sus.
                key: ValueKey(_step),
                padding: const EdgeInsets.fromLTRB(AppSizes.pagePadding, 16, AppSizes.pagePadding, 24),
                children: [
                  BackHeader(title: title, subtitle: subtitle),
                  const SizedBox(height: 18),
                  ...switch (_step) {
                    _Step.intro => _intro(),
                    _Step.countdown => [
                      const SizedBox(height: 24),
                      Center(
                        child: CountdownRing(fraction: _count / 3, label: '$_count', caption: tr('începem imediat')),
                      ),
                    ],
                    _Step.recording => _recording(),
                    _Step.checking => [const _Waiting()],
                    _Step.review => _review(),
                    _Step.analyzing => _analyzing(),
                    _Step.result => _resultView(),
                  },
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _intro() {
    return [
      if (_advice case final advice?) ...[
        Semantics(
          liveRegion: true,
          child: AppCard(
            color: AppColors.warningBg,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Symbols.lightbulb_rounded, color: AppColors.warningFg, size: 28),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        advice,
                        style: TextStyle(fontSize: 18, height: 1.35, fontWeight: FontWeight.w700, color: AppColors.warningFg),
                      ),
                    ),
                  ],
                ),
                if (_microphoneBlocked && !kIsWeb) ...[
                  const SizedBox(height: 12),
                  OutlineBigButton(
                    icon: Symbols.settings_rounded,
                    title: tr('Deschide setările'),
                    centered: true,
                    onPressed: () => ref.read(phoneSettingsProvider).openApp(),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
      ],
      AppCard(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
        child: Column(
          children: [
            for (final (icon, text) in [
              (Symbols.volume_off_rounded, tr('Alege un loc liniștit. Oprește televizorul și radioul.')),
              (Symbols.smartphone_rounded, tr('Ține telefonul la o palmă de gură.')),
              (Symbols.record_voice_over_rounded, tr('Trage aer și ține un „Aaaa” pe același ton, până se golește cercul.')),
            ])
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Row(
                  children: [
                    Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(color: AppColors.accentSoft, borderRadius: BorderRadius.circular(15)),
                      child: Icon(icon, color: AppColors.accentDark, size: 27),
                    ),
                    const SizedBox(width: 14),
                    Expanded(child: Text(text, style: const TextStyle(fontSize: 19, height: 1.3))),
                  ],
                ),
              ),
          ],
        ),
      ),
      const SizedBox(height: 14),
      const _ServerNote(),
      const SizedBox(height: 18),
      GradientButton(label: tr('Începe'), icon: Symbols.mic_rounded, onPressed: _begin),
    ];
  }

  List<Widget> _recording() {
    final total = TestKind.voice.seconds;
    return [
      Center(
        child: CountdownRing(
          fraction: (1 - _elapsed / total).clamp(0, 1),
          label: '${(total - _elapsed).ceil()}',
          caption: tr('secunde rămase'),
        ),
      ),
      const SizedBox(height: 22),
      _LevelCard(level: _level, db: _db),
      const SizedBox(height: 18),
      OutlineBigButton(icon: Symbols.stop_rounded, title: tr('Oprește'), centered: true, onPressed: _stopEarly),
    ];
  }

  List<Widget> _review() {
    final issues = _onPhone!.issues;
    return [
      if (issues.isNotEmpty) ...[
        AppCard(
          color: AppColors.warningBg,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final issue in issues)
                Text('• ${voiceIssue(issue)}', style: TextStyle(fontSize: 17, height: 1.4, color: AppColors.warningFg)),
              const SizedBox(height: 4),
              Text(
                tr('Dacă poți, înregistrează din nou.'),
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: AppColors.warningFg),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
      ],
      OutlineBigButton(
        icon: _isPlaying ? Symbols.stop_circle_rounded : Symbols.play_circle_rounded,
        title: _isPlaying ? tr('Oprește redarea') : tr('Ascultă înregistrarea'),
        subtitle: tr('{0} secunde', [_clip!.seconds.round()]),
        onPressed: () async {
          try {
            _isPlaying ? await _player.stop() : await _player.play(_clip!);
          } catch (_) {
            showMessage(tr('Înregistrarea nu se poate reda pe acest telefon.'));
          }
        },
      ),
      const SizedBox(height: 12),
      GradientButton(label: tr('Vezi rezultatul'), icon: Symbols.insights_rounded, onPressed: _analyze),
      const SizedBox(height: 12),
      TextButton.icon(
        style: TextButton.styleFrom(minimumSize: const Size.fromHeight(AppSizes.touchTarget)),
        onPressed: _begin,
        icon: const Icon(Symbols.replay_rounded),
        label: Text(tr('Înregistrează din nou')),
      ),
    ];
  }

  List<Widget> _analyzing() {
    final waking = ref.watch(voiceServerProvider) == VoiceServerStatus.waking;
    return [
      _Waiting(text: waking ? tr('Serverul de analiză pornește. Prima analiză poate dura până la un minut.') : null),
      const SizedBox(height: 18),
      OutlineBigButton(
        icon: Symbols.smartphone_rounded,
        title: tr('Nu mai aștept: vreau estimarea telefonului'),
        centered: true,
        onPressed: () => _show(_onPhone!),
      ),
    ];
  }

  List<Widget> _resultView() {
    final result = _result!;
    final band = result.band;
    final history = ref.watch(voiceHistoryProvider).value ?? const <double>[];
    return [
      AppCard(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SectionLabel(tr('Indice de tremor vocal')),
            const SizedBox(height: 8),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 16,
              runSpacing: 10,
              children: [
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: '${result.index}',
                        style: const TextStyle(fontSize: 56, fontWeight: FontWeight.w800, height: 1),
                      ),
                      TextSpan(
                        text: ' / 100',
                        style: TextStyle(fontSize: 20, color: AppColors.textMuted),
                      ),
                    ],
                  ),
                ),
                _BandChip(label: band.label, icon: band.icon, severity: band.severity),
              ],
            ),
            const SizedBox(height: 12),
            FitWords.text(
              result.tremorHz == null
                  ? tr('Nu se aude un tremor regulat.')
                  : tr('Vocea oscilează regulat, de circa {0} ori pe secundă.', [result.tremorHz!.round()]),
              style: const TextStyle(fontSize: 18, height: 1.35),
            ),
            if (result.onPhone) ...[
              const SizedBox(height: 10),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Symbols.smartphone_rounded, size: 22, color: AppColors.textMuted),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      tr('Estimare făcută pe telefon, cu aceeași formulă ca pe server.'),
                      style: TextStyle(fontSize: 16, height: 1.35, color: AppColors.textMuted),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
      const SizedBox(height: 12),
      _ComparisonCard(index: result.index, history: history),
      const SizedBox(height: 12),
      AppCard(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        child: Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            tilePadding: EdgeInsets.zero,
            childrenPadding: const EdgeInsets.only(bottom: 12),
            title: Text(tr('Detalii pentru medic'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            children: [VoiceMeasuresGrid(metrics: result.toMetrics())],
          ),
        ),
      ),
      const SizedBox(height: 12),
      Text(
        tr('Tremorul vocii are multe cauze, de la oboseală la medicamente. Indicele arată schimbarea în timp și nu pune un diagnostic.'),
        style: TextStyle(fontSize: 16, height: 1.4, color: AppColors.textMuted),
      ),
      const SizedBox(height: 18),
      GradientButton(
        label: _saving ? tr('Se salvează…') : tr('Salvează în Istoric'),
        icon: Symbols.save_rounded,
        onPressed: _saving ? null : _save,
      ),
      const SizedBox(height: 10),
      OutlineBigButton(icon: Symbols.replay_rounded, title: tr('Repetă testul'), centered: true, onPressed: _saving ? null : _begin),
    ];
  }
}

/// Unde se face analiza și dacă serverul e gata, fără termeni tehnici.
class _ServerNote extends ConsumerWidget {
  const _ServerNote();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tr = translationsOf(context);
    final (IconData? icon, String text, bool retry) = switch (ref.watch(voiceServerProvider)) {
      VoiceServerStatus.phoneOnly => (Symbols.smartphone_rounded, tr('Vocea se analizează pe telefon și nu pleacă nicăieri.'), false),
      VoiceServerStatus.waking => (null, tr('Pregătesc serverul de analiză. Poate dura până la un minut; poți începe între timp.'), false),
      VoiceServerStatus.online => (Symbols.cloud_done_rounded, tr('Serverul de analiză e pregătit.'), false),
      VoiceServerStatus.offline => (
        Symbols.cloud_off_rounded,
        tr('Serverul de analiză nu răspunde. Poți face testul: telefonul calculează singur o estimare.'),
        true,
      ),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          liveRegion: true,
          child: Row(
            children: [
              if (icon == null)
                SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2.6, color: AppColors.accentDark))
              else
                Icon(icon, size: 24, color: AppColors.textMuted),
              const SizedBox(width: 12),
              Expanded(
                child: Text(text, style: TextStyle(fontSize: 16, height: 1.35, color: AppColors.textMuted)),
              ),
            ],
          ),
        ),
        if (retry)
          TextButton.icon(
            onPressed: () => ref.read(voiceServerProvider.notifier).wake(),
            icon: const Icon(Symbols.refresh_rounded),
            label: Text(tr('Verifică din nou')),
          ),
      ],
    );
  }
}

class _Waiting extends StatelessWidget {
  const _Waiting({this.text});

  final String? text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 36),
      child: Column(
        children: [
          SizedBox.square(dimension: 56, child: CircularProgressIndicator(strokeWidth: 5, color: AppColors.accent)),
          if (text != null) ...[
            const SizedBox(height: 22),
            Semantics(
              liveRegion: true,
              child: Text(text!, textAlign: TextAlign.center, style: const TextStyle(fontSize: 18, height: 1.4)),
            ),
          ],
        ],
      ),
    );
  }
}

/// Cât de tare se aude vocea, cu zona bună marcată pe bară.
class _LevelCard extends StatelessWidget {
  const _LevelCard({required this.level, required this.db});

  final VoiceLevel level;
  final double db;

  static double _at(double db) => ((db + 50) / 48).clamp(0.0, 1.0);

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    final (icon, text, color) = switch (level) {
      VoiceLevel.quiet => (Symbols.volume_mute_rounded, tr('Prea încet: vorbește mai tare sau apropie telefonul'), AppColors.modFg),
      VoiceLevel.good => (Symbols.check_circle_rounded, tr('Se aude bine'), AppColors.okFg),
      VoiceLevel.loud => (Symbols.volume_up_rounded, tr('Prea tare: îndepărtează puțin telefonul'), AppColors.badFg),
    };
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            liveRegion: true,
            child: Row(
              children: [
                Icon(icon, size: 28, fill: 1, color: color),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    text,
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, height: 1.25, color: color),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (context, c) => Stack(
              children: [
                Container(
                  height: 18,
                  decoration: BoxDecoration(color: AppColors.track, borderRadius: BorderRadius.circular(9)),
                ),
                PositionedDirectional(
                  start: c.maxWidth * _at(-32),
                  width: c.maxWidth * (_at(-5) - _at(-32)),
                  top: 0,
                  bottom: 0,
                  child: ColoredBox(color: AppColors.okBg),
                ),
                AnimatedContainer(
                  duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 90),
                  height: 18,
                  width: c.maxWidth * _at(db),
                  decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(9)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _BandChip extends StatelessWidget {
  const _BandChip({required this.label, required this.icon, required this.severity});

  final String label;
  final IconData icon;
  final Severity severity;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsetsDirectional.fromSTEB(10, 6, 14, 6),
      decoration: BoxDecoration(color: severity.background, borderRadius: BorderRadius.circular(999)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 22, fill: 1, color: severity.foreground),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: severity.foreground),
          ),
        ],
      ),
    );
  }
}

/// Față de nivelul obișnuit al persoanei: singura comparație care contează la un singur test.
class _ComparisonCard extends StatelessWidget {
  const _ComparisonCard({required this.index, required this.history});

  final int index;

  /// Testele anterioare, cele mai noi primele.
  final List<double> history;

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    final comparison = VoiceComparison.of(index, history);
    final missing = VoiceComparison.minTests - history.length;
    final (icon, color, title, body) = switch (comparison) {
      null => (
        Symbols.flag_rounded,
        AppColors.accentDark,
        tr('Încă îți aflăm nivelul obișnuit'),
        missing == 1
            ? tr('După încă un test salvat îți arătăm dacă vocea s-a schimbat.')
            : tr('După încă {0} teste salvate îți arătăm dacă vocea s-a schimbat.', [missing]),
      ),
      VoiceComparison(noticeable: false, :final usual) => (
        Symbols.check_circle_rounded,
        AppColors.okFg,
        tr('Ca de obicei'),
        tr('Nivelul tău obișnuit este {0}. Diferența de azi e cât poate apărea între două înregistrări la rând.', [usual]),
      ),
      VoiceComparison(:final usual, :final difference) when difference > 0 => (
        Symbols.trending_up_rounded,
        AppColors.warningFg,
        tr('Tremor mai mare ca de obicei'),
        tr('Cu {0} puncte peste nivelul tău obișnuit ({1}). Repetă testul mâine; dacă rămâne așa câteva zile, spune-i medicului.', [
          difference,
          usual,
        ]),
      ),
      VoiceComparison(:final usual, :final difference) => (
        Symbols.trending_down_rounded,
        AppColors.okFg,
        tr('Tremor mai mic ca de obicei'),
        tr('Cu {0} puncte sub nivelul tău obișnuit ({1}).', [-difference, usual]),
      ),
    };
    return AppCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(icon, size: 28, fill: 1, color: color),
              const SizedBox(width: 10),
              Expanded(
                child: Text(title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, height: 1.2)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(body, style: const TextStyle(fontSize: 17, height: 1.4)),
          if (comparison != null) ...[
            const SizedBox(height: 14),
            TrendChart(
              values: [...history.reversed, index.toDouble()],
              height: 60,
              semanticsLabel: tr('Ultimele {0} teste vocale', [history.length + 1]),
            ),
            const SizedBox(height: 4),
            ExcludeSemantics(
              child: Text(
                tr('Ultimele {0} teste vocale', [history.length + 1]),
                style: TextStyle(fontSize: 15, color: AppColors.textMuted),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
