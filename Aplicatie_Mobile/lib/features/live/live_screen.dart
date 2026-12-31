import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../l10n/messages.dart';
import '../../app.dart';
import '../../core/adaptive_row.dart';
import '../../core/fit_words.dart';
import '../../core/format.dart';
import '../../core/glove_source.dart';
import '../../core/live_packet.dart';
import '../../core/strings.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/settings_store.dart';
import '../../state/providers.dart';
import '../../ui/ui.dart';
import '../calibrate/calibrate_screen.dart';
import '../settings/account_widgets.dart';
import '../connect/connect_screen.dart';
import '../connect/glove_status.dart';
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

class LiveScreen extends StatelessWidget {
  const LiveScreen({super.key, this.active = true});

  /// La schimbarea filei păstrăm poziția derulării, dar graficele ascunse nu
  /// reconstruiesc interfața la fiecare pachet. Înregistrarea continuă separat.
  final bool active;

  @override
  Widget build(BuildContext context) {
    // Pe un telefon obișnuit totul încape pe ecran; pe ecrane mici sau cu text mărit, pagina se derulează.
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(AppSizes.pagePadding, 12, AppSizes.pagePadding, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _Greeting(),
          const SizedBox(height: 16),
          const _SessionAction(),
          const SizedBox(height: AppSizes.gap),
          RepaintBoundary(child: _HandNowCard(active: active)),
        ],
      ),
    );
  }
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

/// Antetul: salutul după ora din zi, numele pacientului și inițialele (duc la Setări).
class _Greeting extends ConsumerWidget {
  const _Greeting();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tr = translationsOf(context);
    final user = ref.watch(authProvider);
    // Cu text foarte mare, numele complet ar ocupa două rânduri: rămâne prenumele.
    final largeText = MediaQuery.textScalerOf(context).scale(16) > 22;
    const nameStyle = TextStyle(fontSize: 28, fontWeight: FontWeight.w800, height: 1.15, letterSpacing: -0.3);
    return Row(
      children: [
        Expanded(
          child: user == null
              ? Text(tr('Bună'), style: nameStyle)
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(Fmt.greeting(DateTime.now()), style: TextStyle(fontSize: 16, color: AppColors.textMuted)),
                    const SizedBox(height: 2),
                    Text(largeText ? user.shortName : user.name, style: nameStyle),
                  ],
                ),
        ),
        if (user != null)
          Semantics(
            button: true,
            label: tr('Profil și setări'),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: () => ref.read(patientTabProvider.notifier).go(Tabs.settings),
              child: Avatar(initials: user.initials, size: AppSizes.touchTarget),
            ),
          ),
      ],
    );
  }
}

/// Starea mănușii, ca etichetă în colțul cardului; apăsată, deschide conectarea.
/// Nu depinde de fiecare pachet: se reconstruiește doar când se schimbă conexiunea sau bateria.
class _GlovePill extends ConsumerWidget {
  const _GlovePill();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tr = translationsOf(context);
    final source = ref.watch(settingsProvider.select((s) => s.source));
    final link = ref.watch(gloveLinkProvider).value ?? const GloveLink(GloveConnection.disconnected);
    final (stale, lowBattery) = ref.watch(
      liveProvider.select((live) {
        final battery = live.stale ? null : live.packet?.batteryPercent;
        return (live.stale, battery != null && battery < 15 ? battery : null);
      }),
    );
    final warning = (AppColors.warningFg, AppColors.warningBg);
    final status = gloveStatusLabel(link, receiving: !stale);
    // Iconița null înseamnă „în direct”: în locul ei apare un punct verde.
    final (String text, IconData? icon, (Color, Color) colors) = switch (link) {
      _ when source == DataSource.demo => (tr('Date simulate'), Symbols.auto_awesome_rounded, warning),
      GloveLink(issue: _?) => (status, Symbols.bluetooth_disabled_rounded, warning),
      GloveLink(connection: GloveConnection.connected) when stale => (status, Symbols.sensors_off_rounded, warning),
      GloveLink(connection: GloveConnection.connected) when lowBattery != null => (
        tr('Baterie scăzută: {0} %', [lowBattery]),
        Symbols.battery_alert_rounded,
        (AppColors.badFg, AppColors.badBg),
      ),
      GloveLink(connection: GloveConnection.connected) => ('${tr('Live')} · ${source.label}', null, (AppColors.okFg, AppColors.okBg)),
      GloveLink(connection: GloveConnection.connecting) => (status, Symbols.sync_rounded, warning),
      _ => (tr('Conectează'), Symbols.link_rounded, (AppColors.accentDark, AppColors.accentSoft)),
    };
    final (fg, bg) = colors;
    void openConnection() => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ConnectScreen()));
    return Semantics(
      button: true,
      onTap: openConnection,
      label: tr('Mănușa. {0}. Deschide conectarea.', [text]),
      excludeSemantics: true,
      child: Material(
        color: bg,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: openConnection,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(12, 6, 6, 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (icon == null)
                    Container(
                      width: 9,
                      height: 9,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: AppColors.ok,
                        boxShadow: [BoxShadow(color: AppColors.ok.withValues(alpha: 0.45), blurRadius: 6, spreadRadius: 1.5)],
                      ),
                    )
                  else
                    Icon(icon, size: 18, color: fg),
                  const SizedBox(width: 6),
                  Flexible(
                    child: FitWords.text(
                      text,
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: fg),
                    ),
                  ),
                  Icon(Symbols.chevron_right_rounded, size: 20, color: fg),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Mâna în timp real, într-un singur card: întâi tremorul spus în cuvinte, apoi cât e îndoit fiecare deget.
class _HandNowCard extends ConsumerWidget {
  const _HandNowCard({required this.active});
  final bool active;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tr = translationsOf(context);
    final live = active ? ref.watch(liveProvider) : ref.read(liveProvider);
    final threshold = ref.watch(settingsProvider.select((s) => s.alertThreshold));
    final p = live.stale ? null : live.packet;
    final calibrated = p != null && p.fingers.any((f) => f != null);
    final fingers = p?.fingers ?? List<int?>.filled(S.fingerNames.length, null);
    // Când datele se opresc, valorile vechi rămân vizibile, dar estompate: nu par măsurători de acum.
    // Textele care spun ce s-a întâmplat rămân clare.
    Widget dimmed(Widget child) => Opacity(opacity: p == null ? 0.45 : 1, child: child);
    final waiting = live.packet == null && !ref.watch(gloveSourceProvider).isSimulated;
    return AppCard(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Eticheta mănușii are prioritate: titlul se scurtează primul, dacă nu e loc.
          LayoutBuilder(
            builder: (context, c) => Row(
              children: [
                Expanded(child: SectionLabel(tr('Mâna ta acum'))),
                const SizedBox(width: 8),
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: c.maxWidth * 0.68),
                  child: const _GlovePill(),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          if (waiting)
            const _NoGlove()
          else ...[
            _TremorSummary(packet: p, threshold: threshold),
            const SizedBox(height: 14),
            dimmed(TrendChart(values: live.history, threshold: threshold, height: 56)),
            const SizedBox(height: 4),
            Text(tr(S.last30s), style: TextStyle(fontSize: 15, color: AppColors.textMuted)),
            const SizedBox(height: 14),
            Divider(height: 1, thickness: 1, color: AppColors.divider),
            const SizedBox(height: 14),
            Text(tr(S.fingers), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            if (p != null && !calibrated) ...[
              const SizedBox(height: 4),
              Text(tr(S.fingersNotCalibrated), style: TextStyle(fontSize: 17, color: AppColors.textMuted)),
              const SizedBox(height: 12),
              OutlineBigButton(
                icon: Symbols.back_hand_rounded,
                title: tr(S.calibrateNow),
                centered: true,
                onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const CalibrateScreen())),
              ),
            ] else
              dimmed(_Fingers(fingers: fingers, receiving: p != null)),
          ],
        ],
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
        const SizedBox(height: 10),
        const Center(
          child: ExcludeSemantics(child: LiveHand(fingers: [null, null], width: 116)),
        ),
        const SizedBox(height: 14),
        Text(
          tr('Aici îți vezi mâna în timp real'),
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, height: 1.2),
        ),
        const SizedBox(height: 6),
        Text(
          tr('Pornește mănușa și ține-o aproape de telefon.'),
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 17, height: 1.35, color: AppColors.textMuted),
        ),
        const SizedBox(height: 18),
        OutlineBigButton(
          icon: Symbols.bluetooth_rounded,
          title: tr('Conectează mănușa'),
          centered: true,
          onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ConnectScreen())),
        ),
        const SizedBox(height: 6),
      ],
    );
  }
}

/// Inelul cu indicele, lângă o propoziție simplă: cât de puternic e tremorul și dacă trece de pragul ales.
class _TremorSummary extends StatelessWidget {
  const _TremorSummary({required this.packet, required this.threshold});
  final LivePacket? packet;
  final int threshold;

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    final p = packet;
    final severity = p == null ? null : Severity.fromIndex(p.tremorIndex);
    final headline = switch (severity) {
      null => tr(S.noData),
      Severity.mild => tr('Tremor ușor'),
      Severity.moderate => tr('Tremor moderat'),
      Severity.strong => tr('Tremor puternic'),
    };
    final String detail;
    if (p == null) {
      detail = tr('Datele s-au oprit. Ține mănușa pornită, aproape de telefon.');
    } else if (p.hasTremor) {
      final band = tremorBandLabel(p.frequencyHz);
      detail = band != null ? '${Fmt.hz(p.frequencyHz)} Hz · $band' : '${Fmt.hz(p.frequencyHz)} Hz · ${tr(S.stateLabel)} ${p.state.label}';
    } else {
      detail = '${tr(S.stateLabel)} ${p.state.label}';
    }
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        FitWords.text(
          headline,
          style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, height: 1.15, color: severity?.foreground ?? AppColors.textMuted),
        ),
        const SizedBox(height: 4),
        Text(detail, style: TextStyle(fontSize: 15, color: AppColors.textMuted)),
        if (p != null) ...[const SizedBox(height: 8), _ThresholdLine(over: p.tremorIndex > threshold, threshold: threshold)],
      ],
    );
    // Cifrele din inel au mărimea inelului; cu text mărit crește tot inelul, ca să nu atingă marginea.
    final largeText = MediaQuery.textScalerOf(context).scale(16) > 22;
    final ring = MediaQuery.withNoTextScaling(
      child: Opacity(
        opacity: p == null ? 0.45 : 1,
        child: TremorRing(index: p?.tremorIndex, threshold: threshold, size: largeText ? 124 : 92),
      ),
    );
    return LayoutBuilder(
      builder: (context, c) {
        if (c.maxWidth < 300 || largeText) {
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [ring, const SizedBox(height: 12), text]);
        }
        return Row(
          children: [
            ring,
            const SizedBox(width: 18),
            Expanded(child: text),
          ],
        );
      },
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
        Icon(over ? Symbols.error_rounded : Symbols.check_circle_rounded, size: 18, fill: 1, color: color),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            over ? tr('Peste pragul tău ({0})', [threshold]) : tr('Sub pragul tău ({0})', [threshold]),
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: color),
          ),
        ),
      ],
    );
  }
}

/// Mâna desenată, care se îndoaie odată cu degetele, lângă barele cu procente.
class _Fingers extends StatelessWidget {
  const _Fingers({required this.fingers, required this.receiving});
  final List<int?> fingers;
  final bool receiving;

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    final bars = Column(
      children: [
        for (var i = 0; i < S.fingerNames.length; i++)
          _FingerBar(name: tr(S.fingerNames[i]), value: fingers[i], missing: receiving ? tr('necalibrat') : tr(S.noData)),
      ],
    );
    final hand = LiveHand(fingers: fingers, width: 84);
    return LayoutBuilder(
      builder: (context, c) {
        final largeText = MediaQuery.textScalerOf(context).scale(16) > 22;
        if (c.maxWidth < 300 || largeText) {
          return Column(children: [hand, const SizedBox(height: 8), bars]);
        }
        return Row(
          children: [
            hand,
            const SizedBox(width: 18),
            Expanded(child: bars),
          ],
        );
      },
    );
  }
}

/// Un deget: numele și procentul pe un rând, dedesubt o bară care se umple cât e îndoit degetul.
class _FingerBar extends StatelessWidget {
  const _FingerBar({required this.name, required this.value, required this.missing});
  final String name;
  final int? value;

  /// Ce scrie în locul procentului când nu există: nu e calibrat sau nu vin date.
  final String missing;

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    final v = value;
    final textColor = v == null ? AppColors.textMuted : AppColors.text;
    return Semantics(
      label: v == null ? '$name: $missing' : tr('{0}: {1} la sută îndoit', [name, v]),
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AdaptiveRow(
              side: Text(
                v == null ? missing : '$v %',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, fontFeatures: tabular, color: textColor),
              ),
              child: FitWords.text(
                name,
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: textColor),
              ),
            ),
            const SizedBox(height: 8),
            LayoutBuilder(
              builder: (context, c) => Container(
                height: 10,
                alignment: AlignmentDirectional.centerStart,
                decoration: BoxDecoration(color: AppColors.track, borderRadius: BorderRadius.circular(999)),
                child: v == null
                    ? null
                    : TweenAnimationBuilder<double>(
                        tween: Tween(end: v.clamp(0, 100) / 100),
                        duration: MediaQuery.of(context).disableAnimations ? Duration.zero : const Duration(milliseconds: 280),
                        curve: Curves.easeOutCubic,
                        builder: (context, f, _) => Container(
                          width: c.maxWidth * f,
                          decoration: BoxDecoration(gradient: AppColors.gradient, borderRadius: BorderRadius.circular(999)),
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
