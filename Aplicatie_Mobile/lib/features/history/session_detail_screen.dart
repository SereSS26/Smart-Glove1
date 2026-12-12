import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../l10n/messages.dart';
import '../../app.dart';
import '../../core/format.dart';
import '../../core/tests.dart';
import '../../core/strings.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/db/models.dart';
import '../../data/motor_state.dart';
import '../../services/ai_progress_report.dart';
import '../../services/export_service.dart';
import '../../state/providers.dart';
import '../../ui/ui.dart';
import '../tests/test_picker_screen.dart';
import 'charts.dart';

class _Detail {
  const _Detail(this.session, this.samples, this.events, this.results, this.previousSessions, this.previousTestAverages);
  final SessionRecord session;
  final List<SampleRecord> samples;
  final List<EventRecord> events;
  final List<TestResultRecord> results;
  final List<SessionRecord> previousSessions;
  final Map<TestKind, double> previousTestAverages;
}

final _detailProvider = FutureProvider.autoDispose.family<_Detail?, int>((ref, id) async {
  final db = ref.watch(databaseProvider);
  final s = await db.session(id);
  if (s == null) return null;
  final all = await db.sessions(simulated: s.simulated, limit: 20);
  final previous = all.where((x) => x.id != s.id && x.startedAt.isBefore(s.startedAt)).take(7).toList();
  final results = await db.testResults(id);
  final prevAverages = <TestKind, double>{};
  for (final r in results) {
    final k = TestKind.byId(r.test);
    if (k == null || prevAverages.containsKey(k)) continue;
    final hist = (await db.resultsOf(k.id, simulated: s.simulated, limit: 12))
        .where((x) => x.startedAt.isBefore(s.startedAt))
        .take(5)
        .toList();
    if (hist.isNotEmpty) {
      prevAverages[k] = hist.map((e) => e.value).reduce((a, b) => a + b) / hist.length;
    }
  }
  return _Detail(s, await db.samples(id), await db.events(id), results, previous, prevAverages);
});

/// Rezumatul unei sesiuni, graficul ei și trimiterea raportului.
class SessionDetailScreen extends ConsumerStatefulWidget {
  const SessionDetailScreen({super.key, required this.sessionId, this.readOnly = false});

  final int sessionId;
  final bool readOnly;

  @override
  ConsumerState<SessionDetailScreen> createState() => _SessionDetailScreenState();
}

class _SessionDetailScreenState extends ConsumerState<SessionDetailScreen> {
  bool _busy = false;

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
    } catch (e) {
      showMessage(tr('Nu a mers: {0}', [e]));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete(int id) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        content: Text(tr(S.deleteConfirm), style: TextStyle(fontSize: 19)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(tr(S.cancel), style: TextStyle(fontSize: 18)),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              minimumSize: const Size(110, 56),
              backgroundColor: AppColors.recording,
              foregroundColor: AppColors.isDark ? AppPalette.dark.onAccent : Colors.white,
            ),
            onPressed: () => Navigator.pop(c, true),
            child: Text(tr(S.delete), style: TextStyle(fontSize: 18)),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await ref.read(databaseProvider).deleteSession(id);
    ref.invalidate(historyProvider);
    ref.invalidate(lastResultsProvider);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    final detail = ref.watch(_detailProvider(widget.sessionId));
    final threshold = ref.watch(settingsProvider.select((s) => s.alertThreshold));

    return Scaffold(
      body: SafeArea(
        child: detail.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => Center(child: Text('$e')),
          data: (d) {
            if (d == null) return Center(child: Text(tr('Sesiunea nu mai există.')));
            final s = d.session;
            final duration = s.duration.inSeconds.clamp(1, 1 << 30);
            final alerts = d.events.where((e) => e.kind == EventKind.alert).toList();
            final motorSummary = MotorStateStore.summarize(
              ref.watch(motorStateProvider),
              from: s.startedAt.subtract(const Duration(days: 7)),
              to: s.startedAt.add(const Duration(days: 1)),
            );
            final aiReport = AiProgressReportGenerator.generate(
              AiSessionContext(
                threshold: threshold,
                session: s,
                results: d.results,
                previousSessions: d.previousSessions,
                previousTestAverages: d.previousTestAverages,
                simulated: s.simulated,
                motorSummary: motorSummary,
              ),
            );
            return ListView(
              padding: const EdgeInsets.fromLTRB(AppSizes.pagePadding, 16, AppSizes.pagePadding, 24),
              children: [
                BackHeader(
                  title: tr(S.session),
                  subtitle: '${Fmt.longDate(s.startedAt)} · ${s.activity.label}',
                  trailing: s.simulated ? _Tag(tr(S.simulatedTag)) : null,
                ),
                const SizedBox(height: 14),
                AiReportCard(report: aiReport),
                const SizedBox(height: 12),
                MetricGrid(
                  children: [
                    MetricTile(label: tr(S.durationLabel), value: Fmt.duration(s.duration)),
                    MetricTile(label: tr(S.avgFrequency), value: s.avgFrequency == null ? '—' : tr('{0} Hz', [Fmt.hz(s.avgFrequency!)])),
                    MetricTile(label: tr(S.avgIndex), value: '${s.avgIndex}', sub: Severity.fromIndex(s.avgIndex).label),
                    MetricTile(label: tr(S.maxIndex), value: '${s.maxIndex}', sub: Severity.fromIndex(s.maxIndex).label),
                  ],
                ),
                if (d.samples.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  AppCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(tr(S.indexOverTime), style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
                            ),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 11,
                                    height: 11,
                                    decoration: BoxDecoration(color: AppColors.recording, shape: BoxShape.circle),
                                  ),
                                  const SizedBox(width: 7),
                                  Flexible(
                                    child: Text(
                                      alerts.length == 1 ? tr('1 alertă') : '${alerts.length} ${tr(S.alerts)}',
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.recordingText),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        SessionChart(
                          values: [for (final x in d.samples) x.index.toDouble()],
                          alertPositions: [for (final a in alerts) a.at.difference(s.startedAt).inSeconds / duration],
                          threshold: threshold,
                        ),
                        const SizedBox(height: 6),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            for (final f in [0.0, 0.5, 1.0])
                              Text(
                                f == 0 ? '0' : Fmt.duration(Duration(seconds: (duration * f).round())),
                                style: TextStyle(fontSize: 15, color: AppColors.textMuted),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
                if (d.results.isNotEmpty) ...[const SizedBox(height: 12), _TestResults(results: d.results)],
                if (s.note.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  AppCard(
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(tr(S.note), style: TextStyle(fontSize: 16, color: AppColors.textMuted)),
                        Text(s.note, style: const TextStyle(fontSize: 18)),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 18),
                if (d.samples.isNotEmpty || d.results.isNotEmpty)
                  GradientButton(
                    label: tr(S.sendPdf),
                    icon: Symbols.send_rounded,
                    onPressed: _busy ? null : () => _run(() => ExportService.sharePdf(s, d.samples, d.events, aiReport: aiReport)),
                  ),
                if (d.samples.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  OutlineBigButton(
                    icon: Symbols.download_rounded,
                    title: tr(S.exportCsv),
                    centered: true,
                    onPressed: _busy ? null : () => _run(() => ExportService.shareCsv(s, d.samples)),
                  ),
                ],
                if (!widget.readOnly) ...[
                  const SizedBox(height: 10),
                  TextButton.icon(
                    style: TextButton.styleFrom(minimumSize: const Size.fromHeight(56), foregroundColor: AppColors.recording),
                    onPressed: () => _delete(s.id),
                    icon: const Icon(Symbols.delete_rounded),
                    label: Text(tr(S.deleteSession), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Rezultatele testelor unei evaluări; la tapping, mișcarea degetului.
class _TestResults extends StatelessWidget {
  const _TestResults({required this.results});
  final List<TestResultRecord> results;

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(tr('Testele evaluării'), style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          for (final r in results) ...[
            Builder(
              builder: (context) {
                final k = TestKind.byId(r.test);
                final isVoice = k == TestKind.voice;
                final isSpiral = k == TestKind.spiral;
                final tremor = k?.isTremor ?? (!isVoice && !isSpiral);
                final value = (tremor || isVoice || isSpiral) ? r.value.round() : null;
                final subtitle = isVoice
                    ? tr('Jitter {0}% · Shimmer {1}% · HNR {2} dB', [
                        (r.metrics['jitter_pct'] ?? 0).toStringAsFixed(2),
                        (r.metrics['shimmer_pct'] ?? 0).toStringAsFixed(2),
                        (r.metrics['hnr_db'] ?? 0).toStringAsFixed(1),
                      ])
                    : isSpiral
                    ? tr('deviație {0} % · oscilație {1} %', [
                        (r.metrics['radial_err_pct'] ?? 0).toStringAsFixed(1),
                        (r.metrics['osc_pct'] ?? 0).toStringAsFixed(2),
                      ])
                    : tremor
                    ? tr('maxim {0} · {1}', [
                        r.metrics['max'] ?? '—',
                        (r.metrics['freq'] ?? 0) > 0
                            ? tr('{0} Hz', [Fmt.hz((r.metrics['freq']!).toDouble())])
                            : tr('fără tremor măsurabil'),
                      ])
                    : tr('{0} atingeri · {1} atingeri/s', [r.metrics['taps'] ?? 0, Fmt.decimal(r.value)]);
                return ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 56),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(k?.title ?? r.test, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                            Text(subtitle, style: TextStyle(fontSize: 15, color: AppColors.textMuted)),
                          ],
                        ),
                      ),
                      if (value != null) SeverityChip(Severity.fromIndex(value), prefix: '$value'),
                    ],
                  ),
                );
              },
            ),
            if (r.test == TestKind.tappingGlove.id && r.trace.length > 4)
              TrendChart(
                values: [for (final v in r.trace) v.toDouble()],
                height: 56,
                lastDot: false,
                semanticsLabel: tr('Mișcarea degetului la tapping'),
              ),
            Divider(color: AppColors.divider),
          ],
        ],
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: AppColors.warningBg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.warningBorder),
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AppColors.warningFg),
      ),
    );
  }
}
