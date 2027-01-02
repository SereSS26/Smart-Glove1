import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../app.dart';
import '../../l10n/messages.dart';
import '../../core/contract.dart';
import '../../core/format.dart';
import '../../core/live_packet.dart';
import '../../core/responsive.dart';
import '../../core/strings.dart';
import '../../core/tap_pause.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../services/history_stats.dart';
import '../../state/providers.dart';
import '../../ui/ui.dart';
import '../calibrate/calibrate_screen.dart';
import '../connect/connect_screen.dart';
import '../history/history_screen.dart';
import '../session/session_screen.dart';
import '../tests/test_picker_screen.dart';

/// Clasifică banda de frecvență a tremorului măsurat de giroscopul MPU6050.
/// Banda clasică de repaus în boala Parkinson este 4–6 Hz (3,5–6,2 Hz în practică).
String? tremorBandLabel(double hz) {
  if (hz <= 0.5) return null;
  if (hz >= 3.5 && hz <= 6.2) return tr('bandă Parkinson');
  if (hz > 6.2 && hz <= 12.0) return tr('tremor rapid');
  if (hz < 3.5) return tr('oscilație lentă');
  return null;
}

/// Mâna ta, acum: mâna desenată, cu indicele de tremor în palmă, apoi același lucru spus în cuvinte și în cifre.
/// La schimbarea filei, desenele ascunse nu se refac la fiecare pachet; înregistrarea continuă separat.
class TremorPage extends StatelessWidget {
  const TremorPage({super.key, required this.room, this.active = true});

  /// Cât din pagină se vede fără derulare; din el, mâna ia ce rămâne până la butonul de pornire.
  final double room;
  final bool active;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final wide = TwoColumns.fits(context, constraints.maxWidth, from: 680);
      final hand = SizedBox(
        height: wide ? (room - 40).clamp(220, 460) : (room - 372).clamp(196, 290),
        child: _Hand(active: active),
      );
      final now = _Now(active: active);
      const about = _About();
      if (!wide) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            hand,
            const SizedBox(height: 18),
            now,
            const SizedBox(height: 26),
            _Figures(active: active),
            const SizedBox(height: 30),
            about,
          ],
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TwoColumns(from: 0, spacing: 32, align: CrossAxisAlignment.center, first: hand, second: now),
          const SizedBox(height: 28),
          _Figures(active: active),
          const SizedBox(height: 30),
          about,
        ],
      );
    },
  );
}

class _SessionAction extends ConsumerWidget {
  const _SessionAction();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tr = translationsOf(context);
    final sessionActive = ref.watch(sessionProvider.select((session) => session != null));
    return GradientButton(
      label: sessionActive ? tr(S.recordingNow) : tr(S.startSession),
      icon: sessionActive ? Symbols.fiber_manual_record_rounded : Symbols.play_arrow_rounded,
      danger: sessionActive,
      onPressed: () =>
          Navigator.of(context)
              .push(MaterialPageRoute<void>(builder: (_) => sessionActive ? const SessionScreen() : const TestPickerScreen())),
    );
  }
}

/// Mâna, cât locul pe care îl primește. Când datele se opresc, rămâne gri: valorile vechi nu par măsurători de acum.
class _Hand extends ConsumerWidget {
  const _Hand({required this.active});
  final bool active;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final live = active ? ref.watch(liveProvider) : ref.read(liveProvider);
    final threshold = ref.watch(settingsProvider.select((s) => s.alertThreshold));
    final p = live.stale ? null : live.packet;
    return RepaintBoundary(
      child: Center(
        child: LayoutBuilder(
          builder: (context, c) => HeroHand(
            index: p?.tremorIndex,
            threshold: threshold,
            fingers: p?.fingers ?? const [null, null],
            height: (c.maxHeight - 10).clamp(120, c.maxWidth < 480 ? 330 : 450),
          ),
        ),
      ),
    );
  }
}

/// Ce spune mâna: cât de puternic e tremorul, ultimele 30 de secunde și butonul care pornește o sesiune.
class _Now extends ConsumerWidget {
  const _Now({required this.active});
  final bool active;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final live = active ? ref.watch(liveProvider) : ref.read(liveProvider);
    final threshold = ref.watch(settingsProvider.select((s) => s.alertThreshold));
    final noGlove = live.packet == null && !ref.watch(gloveSourceProvider).isSimulated;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (noGlove)
          const _NoGlove()
        else ...[
          _Conclusion(packet: live.stale ? null : live.packet, threshold: threshold, invented: !ref.watch(gloveCountsProvider)),
          const SizedBox(height: 18),
          // Valorile vechi rămân vizibile, dar estompate.
          Opacity(
            opacity: live.stale ? 0.45 : 1,
            child: LastSeconds(values: live.history, threshold: threshold),
          ),
        ],
        const SizedBox(height: 18),
        const _SessionAction(),
      ],
    );
  }
}

/// Cifrele de sub buton: cât e îndoit fiecare deget acum și cum a fost săptămâna.
class _Figures extends ConsumerWidget {
  const _Figures({required this.active});
  final bool active;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tr = translationsOf(context);
    final live = active ? ref.watch(liveProvider) : ref.read(liveProvider);
    final threshold = ref.watch(settingsProvider.select((s) => s.alertThreshold));
    final week = ref.watch(historyDataProvider((Period.week, 0))).value?.stats;
    final p = live.stale ? null : live.packet;
    final mean = week?.mean?.round(), before = week?.previousMean?.round(), over = week?.overThreshold?.round();
    final fingers = p?.fingers ?? List<int?>.filled(S.fingerNames.length, null);
    void openWeek() {
      pauseTaps(context);
      ref.read(historyViewProvider.notifier).show(Period.week);
      ref.read(patientTabProvider.notifier).go(Tabs.history);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (p != null && !p.fingers.any((f) => f != null)) ...[
          Text(tr(S.fingersNotCalibrated), style: TextStyle(fontSize: 17, color: AppColors.textMuted)),
          const SizedBox(height: 10),
          OutlineBigButton(
            icon: Symbols.back_hand_rounded,
            title: tr(S.calibrateNow),
            centered: true,
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const CalibrateScreen())),
          ),
          const SizedBox(height: 22),
        ],
        MetricGrid(
          spacing: 20,
          children: [
            if (live.packet != null && (p == null || p.fingers.any((f) => f != null)))
              for (final (i, name) in [tr('degetul mare'), tr('arătătorul')].indexed)
                _Finger(
                  name: name,
                  value: fingers[i],
                  color: p == null ? AppColors.mutedDot : Severity.fromIndex(p.tremorIndex).dot,
                  missing: p == null ? tr(S.noData) : tr('necalibrat'),
                ),
            Metric(
              title: tr('Săptămâna asta'),
              color: AppColors.healthRedFg,
              value: mean == null ? '—' : '$mean',
              detail: before == null ? null : tr('săptămâna trecută: {0}', [before]),
              onTap: openWeek,
            ),
            Metric(
              title: tr('Peste prag'),
              color: AppColors.healthRedFg,
              value: over == null ? '—' : '$over',
              unit: over == null ? null : '%',
              detail: tr('din timp · prag {0}', [threshold]),
              onTap: openWeek,
            ),
          ],
        ),
      ],
    );
  }
}

/// Ce înseamnă cifra din palmă.
class _About extends StatelessWidget {
  const _About();

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    return AboutText(
      title: tr('Despre indicele de tremor'),
      text: tr(
        'Arată cât de puternic tremură mâna, de la 0 la 100: sub {0} e ușor, până la {1} e moderat, iar peste, puternic. Valorile sunt orientative și nu pun un diagnostic.',
        [Severity.moderateFrom, Severity.strongFrom - 1],
      ),
    );
  }
}

/// Înainte de primele date: ce e de făcut și drumul direct spre conectare.
class _NoGlove extends StatelessWidget {
  const _NoGlove();

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Headline(tr('Aici îți vezi mâna în timp real'), detail: tr('Pornește mănușa și ține-o aproape de telefon.')),
        const SizedBox(height: 18),
        OutlineBigButton(
          icon: Symbols.bluetooth_rounded,
          title: tr('Conectează mănușa'),
          centered: true,
          onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ConnectScreen())),
        ),
      ],
    );
  }
}

/// Concluzia: cât de puternic e tremorul, frecvența lui și dacă trece de pragul ales.
class _Conclusion extends StatelessWidget {
  const _Conclusion({required this.packet, required this.threshold, required this.invented});
  final LivePacket? packet;
  final int threshold;

  /// Mănușa simulată într-un cont adevărat: nu e tremorul omului, și asta se vede.
  final bool invented;

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    final p = packet;
    final headline = p == null ? tr(S.noData) : Severity.fromIndex(p.tremorIndex).headline;
    final String detail;
    if (p == null) {
      detail = tr('Datele s-au oprit. Ține mănușa pornită, aproape de telefon.');
    } else if (p.hasTremor) {
      final band = tremorBandLabel(p.frequencyHz);
      detail = band != null ? '${Fmt.hz(p.frequencyHz)} Hz · $band' : '${Fmt.hz(p.frequencyHz)} Hz · ${tr(S.stateLabel)} ${p.state.label}';
    } else {
      detail = '${tr(S.stateLabel)} ${p.state.label}';
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Headline(headline, detail: invented ? '${tr('Date simulate')} · $detail' : detail),
        if (p != null) ...[const SizedBox(height: 5), _ThresholdLine(over: p.tremorIndex > threshold, threshold: threshold)],
      ],
    );
  }
}

/// „✓ Sub pragul tău (60)” în verde sau „! Peste pragul tău (60)” în roșu.
class _ThresholdLine extends StatelessWidget {
  const _ThresholdLine({required this.over, required this.threshold});
  final bool over;
  final int threshold;

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    final color = over ? AppColors.badFg : AppColors.okFg;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(over ? Symbols.error_rounded : Symbols.check_circle_rounded, size: 19, fill: 1, color: color),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            over ? tr('Peste pragul tău ({0})', [threshold]) : tr('Sub pragul tău ({0})', [threshold]),
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: color),
          ),
        ),
      ],
    );
  }
}

/// Între ce valori a stat indicele: „13–19”.
String lastSecondsRange(List<double> values) {
  final low = values.reduce(math.min).round(), high = values.reduce(math.max).round();
  return low == high ? '$high' : ltr('$low–$high');
}

/// Ultimele 30 de secunde: între ce valori a stat indicele și câte o capsulă pentru fiecare secundă.
class LastSeconds extends StatelessWidget {
  const LastSeconds({super.key, required this.values, required this.threshold});
  final List<double> values;
  final int threshold;

  static const _seconds = 30;

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    // Numărate dinspre prezent: capsula din dreapta e mereu o secundă întreagă.
    final groups = <List<double>>[];
    for (var end = values.length; end > 0 && groups.length < _seconds; end -= GloveContract.packetsPerSecond) {
      groups.insert(0, values.sublist(math.max(0, end - GloveContract.packetsPerSecond), end));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ExcludeSemantics(
          child: Text.rich(
            TextSpan(
              text: '${tr(S.last30s)}  ',
              children: [
                if (values.isNotEmpty)
                  TextSpan(
                    text: lastSecondsRange(values),
                    style: TextStyle(fontWeight: FontWeight.w600, color: AppColors.text, fontFeatures: tabular),
                  ),
              ],
            ),
            style: TextStyle(fontSize: 15, color: AppColors.textMuted),
          ),
        ),
        const SizedBox(height: 2),
        CapsuleChart(
          bars: [for (final g in groups) (g.reduce(math.min), g.reduce(math.max))],
          slots: _seconds,
          color: AppColors.healthRed,
          threshold: threshold,
          semanticsLabel: tr('Intensitatea tremorului în ultimele 30 de secunde'),
          read: (i) => (lastSecondsRange(groups[i]), tr('acum {0} s', [groups.length - 1 - i])),
          from: tr('acum {0} s', [_seconds]),
          to: tr('acum'),
        ),
      ],
    );
  }
}

/// Un deget: numele, procentul și o bară care se umple cât e îndoit, în culoarea mâinii de sus.
class _Finger extends StatelessWidget {
  const _Finger({required this.name, required this.value, required this.color, required this.missing});
  final String name;
  final int? value;
  final Color color;

  /// Ce scrie în locul procentului când nu există: nu e calibrat sau nu vin date.
  final String missing;

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    final v = value;
    return Semantics(
      label: v == null ? '$name: $missing' : tr('{0}: {1} la sută îndoit', [name, v]),
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Metric(
            title: '${name.characters.first.toUpperCase()}${name.characters.skip(1)}',
            value: v == null ? '–' : '$v',
            unit: v == null ? missing : '%',
            color: AppColors.healthRedFg,
          ),
          const SizedBox(height: 6),
          ClipPath(
            clipper: const ShapeBorderClipper(shape: StadiumBorder()),
            child: ColoredBox(
              color: AppColors.track,
              child: SizedBox(
                height: 7,
                child: TweenAnimationBuilder<double>(
                  tween: Tween(end: (v ?? 0).clamp(0, 100) / 100),
                  duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 280),
                  curve: Curves.easeOutCubic,
                  builder: (context, filled, _) => FractionallySizedBox(
                    alignment: AlignmentDirectional.centerStart,
                    widthFactor: filled,
                    child: DecoratedBox(
                      decoration: ShapeDecoration(color: color, shape: const StadiumBorder()),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
