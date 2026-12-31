import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../app.dart';
import '../../core/format.dart';
import '../../core/glove_source.dart';
import '../../core/tests.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/db/models.dart';
import '../../data/medications.dart';
import '../../data/settings_store.dart';
import '../../l10n/messages.dart';
import '../../services/history_stats.dart';
import '../../services/voice/voice_analysis.dart';
import '../../services/voice/voice_measures.dart';
import '../../services/voice/voice_texts.dart';
import '../../state/providers.dart';
import '../../state/reminder_providers.dart';
import '../../ui/ui.dart';
import '../connect/connect_screen.dart';
import '../connect/glove_status.dart';
import '../history/history_screen.dart';
import '../history/session_detail_screen.dart';
import '../tests/test_runner_screen.dart';

/// Ultimele cifre, din ce e deja salvat: media săptămânii, ultimul test vocal și ultimul tapping.
typedef LatestResults = ({int? week, TestResultRecord? voice, TestResultRecord? tapping});

final latestResultsProvider = FutureProvider.autoDispose<LatestResults>((ref) async {
  // Se refac după fiecare sesiune încheiată.
  await ref.watch(historyProvider.future);
  final db = ref.watch(databaseProvider);
  final demo = ref.watch(settingsProvider.select((s) => s.demoMode));
  final week = rangeFor(Period.week, 0, DateTime.now());
  // Testele vocale vechi foloseau altă scară.
  final voices = await db.resultsOf(TestKind.voice.id, simulated: demo, limit: 8);
  final taps = [
    for (final kind in [TestKind.tappingGlove, TestKind.tappingScreen]) ...await db.resultsOf(kind.id, simulated: demo, limit: 1),
  ]..sort((a, b) => b.startedAt.compareTo(a.startedAt));
  return (
    week: (await db.averageIndex(week.start, week.end, simulated: demo))?.round(),
    voice: voices.where((r) => VoiceAnalysis.isComparable(r.metrics)).firstOrNull,
    tapping: taps.firstOrNull,
  );
});

/// Rândul de sus: mănușa, dozele de azi, săptămâna, vocea și tapping-ul. Fiecare cartonaș duce la locul lui.
class LiveTopics extends ConsumerWidget {
  const LiveTopics({super.key, required this.margin});

  final double margin;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tr = translationsOf(context);
    final latest = ref.watch(latestResultsProvider).value;
    final plan = ref.watch(remindersDataProvider).value?.plan(DateTime.now()) ?? const <PlanEntry>[];
    final doses = plan.where((e) => e.isDose).toList();
    final taken = doses.where((e) => e.status == PlanStatus.done).length;
    final tabs = ref.read(patientTabProvider.notifier);

    void openTest(TestResultRecord? result, TestKind kind) => Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => switch (result?.sessionId) {
          final id? => SessionDetailScreen(sessionId: id),
          null => TestRunnerScreen(tests: [kind]),
        },
      ),
    );

    final week = latest?.week;
    final voice = latest?.voice, tapping = latest?.tapping;
    return TopicStrip(
      margin: margin,
      children: [
        const _GloveTopic(),
        TopicChip(
          leading: MiniRing(
            value: doses.isEmpty ? 0 : taken / doses.length,
            color: AppColors.ok,
            child: Icon(Symbols.pill_rounded, size: 17, fill: 1, color: AppColors.okFg),
          ),
          title: tr('Doze azi'),
          value: doses.isEmpty ? '—' : tr('{0} din {1}', [taken, doses.length]),
          onTap: () => tabs.go(Tabs.reminders),
        ),
        TopicChip(
          leading: MiniRing(
            value: (week ?? 0) / 100,
            color: week == null ? AppColors.track : Severity.fromIndex(week).dot,
            child: Icon(Symbols.ecg_heart_rounded, size: 17, fill: 1, color: AppColors.healthRedFg),
          ),
          title: tr('Săptămâna asta'),
          value: week == null ? '—' : '$week · ${Severity.fromIndex(week).label}',
          onTap: () {
            ref.read(historyViewProvider.notifier).show(Period.week);
            tabs.go(Tabs.history);
          },
        ),
        TopicChip(
          leading: MiniRing(
            value: (voice?.value ?? 0) / 100,
            color: AppColors.healthIndigo,
            child: Icon(Symbols.mic_rounded, size: 17, fill: 1, color: AppColors.healthIndigoFg),
          ),
          title: tr('Voce'),
          value: voice == null ? tr('Fă un test') : '${voice.value.round()} · ${VoiceBand.of(voice.value.round()).label}',
          onTap: () => openTest(voice, TestKind.voice),
        ),
        TopicChip(
          leading: Icon(Symbols.touch_app_rounded, size: 30, fill: 1, color: AppColors.healthTeal),
          title: tr('Tapping'),
          value: tapping == null ? tr('Fă un test') : ltr('${Fmt.decimal(tapping.value)}/s'),
          onTap: () => openTest(tapping, TestKind.tappingScreen),
        ),
      ],
    );
  }
}

/// Starea mănușii; apăsată, deschide conectarea. Se reconstruiește doar când se schimbă conexiunea sau bateria, nu la
/// fiecare pachet.
class _GloveTopic extends ConsumerWidget {
  const _GloveTopic();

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
      _ => (tr('Conectează'), Symbols.link_rounded, AppColors.accent),
    };
    return TopicChip(
      leading: IconBadge(icon, color: color, size: 32),
      title: tr('Mănușa'),
      value: text,
      semanticsLabel: tr('Mănușa. {0}. Deschide conectarea.', [text]),
      onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ConnectScreen())),
    );
  }
}
