import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../l10n/messages.dart';
import '../../core/adaptive_row.dart';
import '../../core/contract.dart';
import '../../core/fit_words.dart';
import '../../core/strings.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../services/feedback.dart';
import '../../state/providers.dart';
import '../../ui/ui.dart';
import '../connect/connect_screen.dart';

/// Calibrarea în 3 pași. Fiecare pas trimite o comandă; mănușa confirmă prin flaguri.
/// [onDone] e folosit la prima pornire, ca să treacă la ecranul principal.
class CalibrateScreen extends ConsumerStatefulWidget {
  const CalibrateScreen({super.key, this.onDone});

  final VoidCallback? onDone;

  @override
  ConsumerState<CalibrateScreen> createState() => _CalibrateScreenState();
}

class _CalibrateScreenState extends ConsumerState<CalibrateScreen> {
  int _step = 0;
  bool _busy = false;
  String? _error;

  static const _commands = [ControlCommand.calibrateOpen, ControlCommand.calibrateFist, ControlCommand.calibrateGyro];

  /// Cât poate dura o confirmare. La giroscop, mănușa tace cam 1,5 secunde cât măsoară.
  static const _patience = [Duration(seconds: 3), Duration(seconds: 3), Duration(seconds: 5)];

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final sentAt = DateTime.now();
    final sent = await ref.read(gloveSourceProvider).send(_commands[_step]);
    final confirmed = sent && await _confirmed(sentAt);
    if (!mounted) return;
    final receiving = !ref.read(liveProvider).stale;
    setState(() {
      _busy = false;
      if (confirmed) {
        _step++;
        Haptics.medium();
      } else {
        _error = switch (_step) {
          _ when !sent || !receiving => tr(S.calibrationFailed),
          1 => tr('Nu am simțit degetele îndoindu-se. Strânge pumnul și încearcă din nou.'),
          2 => tr('Mâna s-a mișcat. Sprijin-o pe masă și încearcă din nou.'),
          _ => tr(S.calibrationFailed),
        };
      }
    });
    if (_step == 3) ref.read(settingsProvider.notifier).update((s) => s.copyWith(lastCalibration: DateTime.now()));
  }

  /// Așteaptă ca mănușa să confirme pasul într-un pachet trimis după comandă.
  Future<bool> _confirmed(DateTime sentAt) async {
    // Comanda are efect după câteva zecimi de secundă; până atunci vin pachete cu starea veche.
    final from = sentAt.add(Duration(milliseconds: _step == 2 ? 1800 : 1200));
    final until = sentAt.add(_patience[_step]);
    while (mounted && DateTime.now().isBefore(until)) {
      final live = ref.read(liveProvider);
      final p = live.packet;
      if (p != null && !live.stale && live.receivedAt!.isAfter(from)) {
        // Pasul 2 confirmă amândoi senzorii montați, nu doar flagul unui firmware vechi.
        final ok = switch (_step) {
          0 => true,
          1 => p.flexCalibrated && p.fingers.every((value) => value != null),
          _ => p.gyroCalibrated,
        };
        if (ok) return true;
      }
      await Future<void>.delayed(const Duration(milliseconds: 150));
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    final done = _step >= 3;
    final connected = ref.watch(liveProvider.select((live) => !live.stale)) || _busy;
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(AppSizes.pagePadding, 16, AppSizes.pagePadding, 20),
          children: [
            BackHeader(title: tr(S.calibrationTitle), subtitle: done ? null : tr('Pasul {0} din 3', [_step + 1])),
            const SizedBox(height: 14),
            Row(
              children: [
                for (var i = 0; i < 3; i++) ...[
                  if (i > 0) const SizedBox(width: 8),
                  Expanded(
                    child: Container(
                      height: 8,
                      decoration: BoxDecoration(
                        color: i <= _step ? AppColors.accent : AppColors.track,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 14),
            AppCard(
              padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 28),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    width: 136,
                    height: 136,
                    decoration: BoxDecoration(shape: BoxShape.circle, color: done ? AppColors.okBg : AppColors.accentSoft),
                    child: Icon(
                      done ? Symbols.check_circle_rounded : _icons[_step],
                      size: 76,
                      fill: done ? 1 : 0,
                      color: done ? AppColors.connected : AppColors.accentDark,
                    ),
                  ),
                  const SizedBox(height: 16),
                  FitWords.text(
                    done ? tr(S.calibrationDone) : tr(S.calibrationInstructions[_step]),
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800, height: 1.2),
                  ),
                  if (done) ...[
                    const SizedBox(height: 8),
                    FitWords.text(
                      tr(S.calibrationDoneBody),
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 17, color: AppColors.textMuted),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 14),
            AppCard(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
              child: Column(
                children: [
                  for (var i = 0; i < 3; i++)
                    _StepRow(
                      number: i + 1,
                      label: tr(S.calibrationSteps[i]),
                      state: i < _step ? _Step.done : (i == _step ? _Step.current : _Step.todo),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            if (_error != null) ...[
              Semantics(
                liveRegion: true,
                child: Text(
                  _error!,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: AppColors.badFg),
                ),
              ),
              const SizedBox(height: 8),
            ],
            if (!connected && !done)
              GradientButton(
                label: tr('Conectează mănușa'),
                icon: Symbols.bluetooth_rounded,
                onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ConnectScreen())),
              )
            else
              GradientButton(
                label: done ? tr(S.done) : (_busy ? tr(S.saving) : tr(S.calibrationButtons[_step])),
                onPressed: _busy ? null : (done ? () => widget.onDone != null ? widget.onDone!() : Navigator.of(context).pop() : _save),
              ),
            if (!done) ...[
              const SizedBox(height: 16),
              Text(
                connected ? tr(S.holdPosition) : tr('Calibrarea are nevoie de date de la mănușă.'),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 16, color: AppColors.textMuted),
              ),
            ],
          ],
        ),
      ),
    );
  }

  static const _icons = [Symbols.back_hand_rounded, Symbols.front_hand_rounded, Symbols.pan_tool_rounded];
}

enum _Step { done, current, todo }

class _StepRow extends StatelessWidget {
  const _StepRow({required this.number, required this.label, required this.state});

  final int number;
  final String label;
  final _Step state;

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    final active = state != _Step.todo;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: _withStatus(
          tr,
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: active ? AppColors.accent : null,
                  border: active ? null : Border.all(color: AppColors.mutedDot, width: 2),
                ),
                child: state == _Step.done
                    ? Icon(Symbols.check_rounded, color: AppColors.onAccent, size: 20)
                    : Text(
                        '$number',
                        textScaler: TextScaler.noScaling,
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: active ? AppColors.onAccent : AppColors.textMuted,
                        ),
                      ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: FitWords.text(
                  label,
                  style: TextStyle(fontSize: 18, fontWeight: state == _Step.current ? FontWeight.w700 : FontWeight.w400),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _withStatus(String Function(String) tr, Widget row) => state == _Step.current
      ? AdaptiveRow(
          spacing: 8,
          side: Text(
            tr('acum'),
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.accentDark),
          ),
          child: row,
        )
      : row;
}
