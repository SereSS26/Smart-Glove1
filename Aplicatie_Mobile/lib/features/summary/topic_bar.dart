import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../core/format.dart';
import '../../core/glove_source.dart';
import '../../core/strings.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/medications.dart';
import '../../data/settings_store.dart';
import '../../l10n/messages.dart';
import '../../services/history_stats.dart';
import '../../services/voice/voice_measures.dart';
import '../../services/voice/voice_texts.dart';
import '../../state/providers.dart';
import '../../state/reminder_providers.dart';
import '../../ui/ui.dart';
import '../connect/connect_screen.dart';
import '../connect/glove_status.dart';
import '../history/history_screen.dart';
import 'summary_data.dart';

/// Rândul de sus al Rezumatului: cartonașul ales e alb plin, iar sub el se vede pagina lui. Rămâne pe loc la derulare;
/// conținutul se stinge pe sub el.
class TopicBar extends ConsumerStatefulWidget {
  const TopicBar({super.key, required this.margin});

  final double margin;

  @override
  ConsumerState<TopicBar> createState() => _TopicBarState();
}

class _TopicBarState extends ConsumerState<TopicBar> {
  final _keys = {for (final topic in SummaryTopic.values) topic: GlobalKey()};

  /// Cartonașul ales trece întreg pe ecran, oriunde ar fi fost deschis.
  void _reveal(SummaryTopic topic) => WidgetsBinding.instance.addPostFrameCallback((_) {
    final chip = _keys[topic]!.currentContext;
    if (chip == null || !chip.mounted) return;
    Scrollable.ensureVisible(
      chip,
      alignment: 0.5,
      duration: MediaQuery.disableAnimationsOf(chip) ? Duration.zero : const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
    );
  });

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    final page = AppColors.background;
    final chosen = ref.watch(summaryTopicProvider);
    ref.listen(summaryTopicProvider, (_, topic) => _reveal(topic));
    final recent = ref.watch(recentTestsProvider).value;
    final doses = (ref.watch(todayPlanProvider) ?? const []).where((e) => e.isDose).toList();
    final taken = doses.where((e) => e.status == PlanStatus.done).length;
    final voice = recent?.voice.firstOrNull?.value.round(), tapping = recent?.tapping.firstOrNull?.value;

    Widget chip(SummaryTopic topic, {required Widget leading, required String title, required String value}) => TopicChip(
      key: _keys[topic],
      leading: leading,
      title: title,
      value: value,
      selected: topic == chosen,
      onTap: () => ref.read(summaryTopicProvider.notifier).open(topic),
    );

    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [page, page, page.withValues(alpha: 0)],
          stops: const [0, 0.6, 1],
        ),
      ),
      child: Padding(
        padding: EdgeInsets.only(top: MediaQuery.paddingOf(context).top + 8, bottom: 14),
        child: TopicStrip(
          margin: widget.margin,
          children: [
            SummaryChip(
              key: _keys[SummaryTopic.overview],
              label: tr(S.tabSummary),
              selected: chosen == SummaryTopic.overview,
              onTap: () => ref.read(summaryTopicProvider.notifier).open(SummaryTopic.overview),
            ),
            KeyedSubtree(
              key: _keys[SummaryTopic.tremor],
              child: _TremorChip(
                selected: chosen == SummaryTopic.tremor,
                onTap: () => ref.read(summaryTopicProvider.notifier).open(SummaryTopic.tremor),
              ),
            ),
            chip(
              SummaryTopic.doses,
              leading: MiniRing(
                value: doses.isEmpty ? 0 : taken / doses.length,
                color: AppColors.healthCyan,
                child: Icon(Symbols.pill_rounded, size: 16, fill: 1, color: AppColors.healthCyanFg),
              ),
              title: tr('Doze azi'),
              value: doses.isEmpty ? '—' : tr('{0} din {1}', [taken, doses.length]),
            ),
            chip(
              SummaryTopic.voice,
              leading: MiniRing(
                value: (voice ?? 0) / 100,
                color: AppColors.healthIndigo,
                child: Icon(Symbols.mic_rounded, size: 16, fill: 1, color: AppColors.healthIndigoFg),
              ),
              title: tr('Voce'),
              value: voice == null ? tr('Fă un test') : '$voice · ${VoiceBand.of(voice).label}',
            ),
            chip(
              SummaryTopic.tapping,
              leading: Icon(Symbols.touch_app_rounded, size: 29, fill: 1, color: AppColors.healthTeal),
              title: tr('Tapping'),
              value: tapping == null ? tr('Fă un test') : ltr('${Fmt.decimal(tapping)}/s'),
            ),
            const _GloveChip(),
          ],
        ),
      ),
    );
  }
}

/// Tremorul de acum sau, fără mănușă, media săptămânii. Într-un cont adevărat, un tremor inventat se spune că e inventat.
class _TremorChip extends ConsumerWidget {
  const _TremorChip({required this.selected, required this.onTap});

  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tr = translationsOf(context);
    final now = ref.watch(liveProvider.select((live) => live.stale ? null : live.packet?.tremorIndex));
    final index = now ?? ref.watch(historyDataProvider((Period.week, 0))).value?.stats.mean?.round();
    final invented = now != null && !ref.watch(gloveCountsProvider);
    return TopicChip(
      leading: Icon(Symbols.back_hand_rounded, size: 29, fill: 1, color: AppColors.healthRed),
      title: tr(S.tremor),
      value: index == null ? '—' : '$index · ${invented ? tr('simulat') : Severity.fromIndex(index).label}',
      selected: selected,
      onTap: onTap,
    );
  }
}

/// Starea mănușii; apăsată, deschide conectarea. Se reconstruiește doar când se schimbă conexiunea sau bateria, nu la
/// fiecare pachet.
class _GloveChip extends ConsumerWidget {
  const _GloveChip();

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
    final status = gloveStatusLabel(link, receiving: !stale);
    final (String text, IconData icon, Color color) = switch (link) {
      _ when source == DataSource.demo => (tr('Date simulate'), Symbols.auto_awesome_rounded, AppColors.mod),
      GloveLink(issue: _?) => (status, Symbols.bluetooth_disabled_rounded, AppColors.mod),
      GloveLink(connection: GloveConnection.connected) when stale => (status, Symbols.sensors_off_rounded, AppColors.mod),
      GloveLink(connection: GloveConnection.connected) when lowBattery != null => (
        tr('Baterie scăzută: {0} %', [lowBattery]),
        Symbols.battery_alert_rounded,
        AppColors.bad,
      ),
      GloveLink(connection: GloveConnection.connected) => ('${tr('Live')} · ${source.label}', Symbols.sensors_rounded, AppColors.ok),
      GloveLink(connection: GloveConnection.connecting) => (status, Symbols.sync_rounded, AppColors.mod),
      _ => (tr('Conectează'), Symbols.link_rounded, AppColors.accentIcon),
    };
    return TopicChip(
      leading: IconBadge(icon, color: color, size: 30),
      title: tr('Mănușa'),
      value: text,
      selected: false,
      semanticsLabel: tr('Mănușa. {0}. Deschide conectarea.', [text]),
      onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ConnectScreen())),
    );
  }
}
