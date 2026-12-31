import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../l10n/messages.dart';
import '../../core/contract.dart';
import '../../core/format.dart';
import '../../core/live_packet.dart';
import '../../core/responsive.dart';
import '../../core/strings.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../state/providers.dart';
import '../../ui/ui.dart';
import '../calibrate/calibrate_screen.dart';
import '../connect/connect_screen.dart';
import '../session/session_screen.dart';
import '../tests/test_picker_screen.dart';
import 'live_topics.dart';

/// Clasifică banda de frecvență a tremorului măsurat de giroscopul MPU6050.
/// Banda clasică de repaus în boala Parkinson este 4–6 Hz (3,5–6,2 Hz în practică).
String? tremorBandLabel(double hz) {
  if (hz <= 0.5) return null;
  if (hz >= 3.5 && hz <= 6.2) return tr('bandă Parkinson');
  if (hz > 6.2 && hz <= 12.0) return tr('tremor rapid');
  if (hz < 3.5) return tr('oscilație lentă');
  return null;
}

/// Mâna ta, acum. În mijloc, mâna desenată, cu indicele de tremor în palmă; sub ea, același lucru spus în cuvinte.
/// Pe un telefon obișnuit totul încape pe ecran: mâna ia locul rămas. Pe ecrane mici sau cu text mărit, pagina se derulează.
class LiveScreen extends StatelessWidget {
  const LiveScreen({super.key, this.active = true});

  /// La schimbarea filei păstrăm poziția derulării, dar graficele ascunse nu
  /// reconstruiesc interfața la fiecare pachet. Înregistrarea continuă separat.
  final bool active;

  @override
  Widget build(BuildContext context) => SafeArea(
    bottom: false,
    child: LayoutBuilder(
      builder: (context, constraints) {
        // Alături doar pe un ecran mai mult lat decât înalt; pe o tabletă ținută drept, mâna are loc destul deasupra.
        final wide = constraints.maxWidth > constraints.maxHeight && TwoColumns.fits(context, constraints.maxWidth, from: 620);
        final margin = AppBreakpoints.page(constraints.maxWidth, maxWidth: wide ? 1040 : 640).left;
        const top = 8.0;
        final bottom = MediaQuery.paddingOf(context).bottom + 12;
        final room = constraints.maxHeight - top - bottom;
        Widget inset(Widget child) => Padding(
          padding: EdgeInsets.symmetric(horizontal: margin),
          child: child,
        );
        return SingleChildScrollView(
          padding: EdgeInsets.only(top: top, bottom: bottom),
          child: wide
              ? Column(
                  children: [
                    LiveTopics(margin: margin),
                    const SizedBox(height: 8),
                    ConstrainedBox(
                      constraints: BoxConstraints(minHeight: room - 72),
                      child: Center(
                        child: inset(
                          TwoColumns(
                            from: 0,
                            spacing: 28,
                            align: CrossAxisAlignment.center,
                            first: SizedBox(
                              height: (room - 100).clamp(200, 470),
                              child: _Hand(active: active),
                            ),
                            second: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                // Pe telefonul culcat, graficul e mai scund, ca butonul să se vadă întreg.
                                _Numbers(active: active, chartHeight: room > 560 ? 120 : 32),
                                SizedBox(height: room > 560 ? 28 : 10),
                                const _SessionAction(),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                )
              : StretchColumn(
                  height: room,
                  flexible: 1,
                  min: 190,
                  children: [
                    LiveTopics(margin: margin),
                    _Hand(active: active),
                    inset(_Numbers(active: active)),
                    Padding(padding: EdgeInsets.fromLTRB(margin, 16, margin, 0), child: const _SessionAction()),
                  ],
                ),
        );
      },
    ),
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
            height: (c.maxHeight - 18).clamp(120, c.maxWidth < 480 ? 330 : 450),
          ),
        ),
      ),
    );
  }
}

/// Ce spune mâna, în cuvinte și cifre: cât de puternic e tremorul, ultimele 30 de secunde, cât e îndoit fiecare deget.
class _Numbers extends ConsumerWidget {
  const _Numbers({required this.active, this.chartHeight = 52});
  final bool active;
  final double chartHeight;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tr = translationsOf(context);
    final live = active ? ref.watch(liveProvider) : ref.read(liveProvider);
    final threshold = ref.watch(settingsProvider.select((s) => s.alertThreshold));
    final p = live.stale ? null : live.packet;
    if (live.packet == null && !ref.watch(gloveSourceProvider).isSimulated) return const _NoGlove();
    final fingers = p?.fingers ?? List<int?>.filled(S.fingerNames.length, null);
    // Valorile vechi rămân vizibile, dar estompate; textele care spun ce s-a întâmplat rămân clare.
    Widget dimmed(Widget child) => Opacity(opacity: p == null ? 0.45 : 1, child: child);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Conclusion(packet: p, threshold: threshold),
        const SizedBox(height: 14),
        dimmed(_LastSeconds(values: live.history, threshold: threshold, height: chartHeight)),
        const SizedBox(height: 14),
        if (p != null && !p.fingers.any((f) => f != null)) ...[
          Text(tr(S.fingersNotCalibrated), style: TextStyle(fontSize: 17, color: AppColors.textMuted)),
          const SizedBox(height: 10),
          OutlineBigButton(
            icon: Symbols.back_hand_rounded,
            title: tr(S.calibrateNow),
            centered: true,
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const CalibrateScreen())),
          ),
        ] else
          dimmed(
            MetricGrid(
              spacing: 18,
              children: [
                for (final (i, name) in [tr('degetul mare'), tr('arătătorul')].indexed)
                  _Finger(name: name, value: fingers[i], index: i, missing: p == null ? tr(S.noData) : tr('necalibrat')),
              ],
            ),
          ),
      ],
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
  const _Conclusion({required this.packet, required this.threshold});
  final LivePacket? packet;
  final int threshold;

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
        Headline(headline, detail: detail),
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
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: color),
          ),
        ),
      ],
    );
  }
}

/// Ultimele 30 de secunde: între ce valori a stat indicele și linia lui. Atinsă, linia arată valoarea exactă.
class _LastSeconds extends StatelessWidget {
  const _LastSeconds({required this.values, required this.threshold, required this.height});
  final List<double> values;
  final int threshold;
  final double height;

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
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
                    text: '${values.reduce(math.min).round()}–${values.reduce(math.max).round()}',
                    style: TextStyle(fontWeight: FontWeight.w800, color: AppColors.text, fontFeatures: tabular),
                  ),
              ],
            ),
            style: TextStyle(fontSize: 15, color: AppColors.textMuted),
          ),
        ),
        const SizedBox(height: 4),
        TrendChart(
          values: values,
          threshold: threshold,
          height: height,
          pointDetail: (i) => tr('acum {0} s', [((values.length - 1 - i) / GloveContract.packetsPerSecond).round()]),
        ),
      ],
    );
  }
}

/// Un deget: numele în culoarea lui de pe mână, procentul și o bară care se umple cât e îndoit.
class _Finger extends StatelessWidget {
  const _Finger({required this.name, required this.value, required this.index, required this.missing});
  final String name;
  final int? value;
  final int index;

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
            color: index.isEven ? AppColors.healthTealFg : AppColors.accentDark,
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
                      decoration: ShapeDecoration(color: fingerColor(index), shape: const StadiumBorder()),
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
