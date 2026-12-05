import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../l10n/messages.dart';
import '../../app.dart';
import '../../core/format.dart';
import '../../core/glove_source.dart';
import '../../core/strings.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/settings_store.dart';
import '../../state/providers.dart';
import '../../ui/ui.dart';
import '../calibrate/calibrate_screen.dart';
import '../settings/account_widgets.dart';
import '../connect/connect_screen.dart';
import '../session/session_screen.dart';
import '../tests/test_picker_screen.dart';

class LiveScreen extends StatelessWidget {
  const LiveScreen({super.key, this.active = true});

  /// La schimbarea filei păstrăm poziția derulării, dar graficele ascunse nu
  /// reconstruiesc interfața la fiecare pachet. Înregistrarea continuă separat.
  final bool active;

  @override
  Widget build(BuildContext context) {
    // Live are mai mult conținut decât un ecran: se derulează (fără să ascundă butonul principal sus).
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(AppSizes.pagePadding, 12, AppSizes.pagePadding, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _Greeting(),
          const SizedBox(height: AppSizes.gap),
          const _SessionAction(),
          const SizedBox(height: AppSizes.gap),
          const RepaintBoundary(child: _GloveCard()),
          const SizedBox(height: AppSizes.gap),
          RepaintBoundary(child: _TremorCard(active: active)),
          const SizedBox(height: AppSizes.gap),
          RepaintBoundary(child: _FingersCard(active: active)),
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
    final hasData = ref.watch(liveProvider.select((live) => !live.stale && live.packet != null));
    final connection = ref.watch(connectionProvider).value ?? GloveConnection.disconnected;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GradientButton(
          label: sessionActive ? tr(S.recordingNow) : tr(S.startSession),
          icon: sessionActive ? Symbols.fiber_manual_record_rounded : Symbols.play_arrow_rounded,
          danger: sessionActive,
          onPressed: () =>
              Navigator.of(context)
                  .push(MaterialPageRoute<void>(builder: (_) => sessionActive ? const SessionScreen() : const TestPickerScreen())),
        ),
        if (!(hasData && connection == GloveConnection.connected) && !sessionActive)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              tr(S.connectFirst),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 16, color: AppColors.textMuted),
            ),
          ),
      ],
    );
  }
}

/// Salutul de sus: „Bună, Ion”, data și inițialele (duc la Setări).
class _Greeting extends ConsumerWidget {
  const _Greeting();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tr = translationsOf(context);
    final user = ref.watch(authProvider);
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                user == null ? tr('Bună') : tr('Bună, {0}', [user.shortName]),
                style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, height: 1.15),
              ),
              if (MediaQuery.textScalerOf(context).scale(15) < 23)
                Text(Fmt.weekdayDate(DateTime.now()), style: TextStyle(fontSize: 16, color: AppColors.textMuted)),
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

/// O singură zonă mare de apăsare pentru conexiune; detaliile tehnice sunt în ecranul dedicat.
class _GloveCard extends ConsumerWidget {
  const _GloveCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tr = translationsOf(context);
    final source = ref.watch(settingsProvider.select((s) => s.source));
    final connection = ref.watch(connectionProvider).value ?? GloveConnection.disconnected;
    final (stale, lowBattery) = ref.watch(
      liveProvider.select((live) {
        final battery = live.stale ? null : live.packet?.batteryPercent;
        return (live.stale, battery != null && battery < 15 ? battery : null);
      }),
    );
    final (text, icon, color) = switch (connection) {
      _ when source == DataSource.demo => (tr('Date simulate'), Symbols.auto_awesome_rounded, AppColors.warningFg),
      GloveConnection.connected when stale => (tr(S.noData), Symbols.wifi_off_rounded, AppColors.warningFg),
      GloveConnection.connected => (tr('Conectată prin {0}', [source.label]), Symbols.check_circle_rounded, AppColors.okFg),
      GloveConnection.connecting => (tr(S.gloveConnecting), Symbols.sync_rounded, AppColors.warningFg),
      GloveConnection.disconnected => (tr('Apasă pentru conectare'), Symbols.link_rounded, AppColors.textMuted),
    };
    void openConnection() => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ConnectScreen()));
    return Semantics(
      button: true,
      onTap: openConnection,
      label: tr('Mănușa. {0}. Deschide conectarea.', [text]),
      excludeSemantics: true,
      child: AppCard(
        color: source == DataSource.demo ? AppColors.warningBg : null,
        padding: EdgeInsets.zero,
        child: InkWell(
          onTap: openConnection,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Icon(icon, size: 30, color: color),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(tr('Mănușa'), style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
                      Text(text, style: TextStyle(fontSize: 17, color: color)),
                      if (lowBattery != null)
                        Text(tr('Baterie scăzută: {0} %', [lowBattery]), style: TextStyle(fontSize: 17, color: AppColors.badFg)),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(Symbols.chevron_right_rounded, color: AppColors.textMuted),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TremorCard extends ConsumerWidget {
  const _TremorCard({required this.active});
  final bool active;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tr = translationsOf(context);
    final live = active ? ref.watch(liveProvider) : ref.read(liveProvider);
    final threshold = ref.watch(settingsProvider.select((s) => s.alertThreshold));
    final history = live.history;
    final muted = TextStyle(fontSize: 15, color: AppColors.textMuted);
    final p = live.stale ? null : live.packet;
    return Opacity(
      opacity: p == null ? 0.45 : 1,
      child: AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 12,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SectionLabel(tr(S.tremor)),
                if (p != null)
                  SeverityChip(Severity.fromIndex(p.tremorIndex))
                else
                  Text(tr(S.noData), style: muted.copyWith(fontWeight: FontWeight.w800)),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                TremorRing(index: p?.tremorIndex, threshold: threshold, size: 96),
                const SizedBox(width: 18),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Cu text mărit, cifrele mari se micșorează cât să încapă pe rând.
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            if (p != null && p.hasTremor) ...[
                              Text(
                                Fmt.hz(p.frequencyHz),
                                style: const TextStyle(fontSize: 52, fontWeight: FontWeight.w800, height: 1, fontFeatures: tabular),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                'Hz',
                                style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: AppColors.textMuted),
                              ),
                            ] else
                              // Fără tremor sau fără date: o liniuță discretă, nu o cifră mare.
                              Text(
                                p == null ? '–' : tr(S.noTremor),
                                style: TextStyle(
                                  fontSize: p == null ? 44 : 22,
                                  fontWeight: FontWeight.w800,
                                  height: 1.1,
                                  color: AppColors.textMuted,
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(tr('frecvența tremorului'), style: muted),
                      Text.rich(
                        TextSpan(
                          text: tr('pragul tău: '),
                          style: muted.copyWith(color: AppColors.text, fontWeight: FontWeight.w700),
                          children: [
                            TextSpan(
                              text: '$threshold',
                              style: TextStyle(color: AppColors.recording),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            TrendChart(values: history, threshold: threshold, height: 64),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(child: Text(tr(S.last30s), style: muted)),
                const SizedBox(width: 12),
                if (p != null)
                  Flexible(
                    child: Text.rich(
                      TextSpan(
                        text: '${tr(S.stateLabel)} ',
                        style: muted,
                        children: [
                          TextSpan(
                            text: p.state.label,
                            style: TextStyle(color: AppColors.text, fontWeight: FontWeight.w800),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _FingersCard extends ConsumerWidget {
  const _FingersCard({required this.active});
  final bool active;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tr = translationsOf(context);
    final live = active ? ref.watch(liveProvider) : ref.read(liveProvider);
    final history = live.fingerHistory;
    final p = live.stale ? null : live.packet;
    final calibrated = p != null && p.fingers.any((f) => f != null);
    final fingers = p?.fingers ?? List<int?>.filled(S.fingerNames.length, null);
    return Opacity(
      opacity: p == null ? 0.45 : 1,
      child: AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 12,
              runSpacing: 8,
              children: [
                SectionLabel(tr(S.fingers)),
                Text(tr(S.bendPercent), style: TextStyle(fontSize: 15, color: AppColors.textMuted)),
              ],
            ),
            const SizedBox(height: 10),
            SizedBox(
              child: p != null && !calibrated
                  ? Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(tr(S.fingersNotCalibrated), textAlign: TextAlign.center, style: TextStyle(fontSize: 19)),
                        const SizedBox(height: 12),
                        OutlineBigButton(
                          icon: Symbols.back_hand_rounded,
                          title: tr(S.calibrateNow),
                          centered: true,
                          onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const CalibrateScreen())),
                        ),
                      ],
                    )
                  : Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        LayoutBuilder(
                          builder: (context, c) {
                            final largeText = MediaQuery.textScalerOf(context).scale(16) > 22;
                            if (c.maxWidth < 300 || largeText) {
                              return Column(
                                children: [
                                  LiveHand(fingers: fingers, width: 100),
                                  const SizedBox(height: 12),
                                  _FingerList(fingers: fingers),
                                ],
                              );
                            }
                            return Row(
                              children: [
                                LiveHand(fingers: fingers, width: 100),
                                const SizedBox(width: 16),
                                Expanded(child: _FingerList(fingers: fingers)),
                              ],
                            );
                          },
                        ),
                        const SizedBox(height: 8),
                        FingerChart(history: history, height: 36),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Lista degetelor: punctul de aceeași culoare ca pe mână, numele și procentul.
class _FingerList extends StatelessWidget {
  const _FingerList({required this.fingers});

  final List<int?> fingers;

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < S.fingerNames.length; i++)
          Semantics(
            label: fingers[i] == null
                ? tr('{0}: necalibrat', [tr(S.fingerNames[i])])
                : tr('{0}: {1} la sută îndoit', [tr(S.fingerNames[i]), fingers[i]]),
            excludeSemantics: true,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: fingers[i] == null ? null : fingerColor(i),
                      border: fingers[i] == null ? Border.all(color: AppColors.textMuted, width: 2) : null,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      tr(S.fingerNames[i]),
                      style: TextStyle(fontSize: 18, color: fingers[i] == null ? AppColors.textMuted : AppColors.text),
                    ),
                  ),
                  Text(
                    fingers[i] == null ? '—' : '${fingers[i]} %',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      fontFeatures: tabular,
                      color: fingers[i] == null ? AppColors.textMuted : AppColors.text,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
