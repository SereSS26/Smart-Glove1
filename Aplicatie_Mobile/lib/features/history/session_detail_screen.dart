import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../l10n/messages.dart';
import '../../app.dart';
import '../../core/adaptive_row.dart';
import '../../core/fit_words.dart';
import '../../core/format.dart';
import '../../core/leave_guard.dart';
import '../../core/tests.dart';
import '../../core/strings.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/db/app_database.dart';
import '../../data/db/models.dart';
import '../../data/motor_state.dart';
import '../../services/ai_progress_report.dart';
import '../../services/export_service.dart';
import '../../services/tapping.dart';
import '../../state/motor_state_provider.dart';
import '../../state/providers.dart';
import '../../ui/ui.dart';
import '../../services/voice/voice_analysis.dart';
import '../../services/voice/voice_measures.dart';
import '../../services/voice/voice_texts.dart';
import '../tests/test_picker_screen.dart';
import '../tests/test_widgets.dart';
import '../tests/voice_details.dart';
import 'charts.dart';

/// Rezultatele unei sesiuni și ce a fost înaintea ei, pe aceeași scară: din ele se face raportul automat.
typedef SessionBackground = ({List<TestResultRecord> results, List<SessionRecord> previous, Map<TestKind, double> averages});

Future<SessionBackground> sessionBackground(AppDatabase db, SessionRecord s) async {
  final owner = await db.sessionOwner(s.id);
  final results = await db.testResults(s.id);
  final averages = <TestKind, double>{};
  for (final kind in {for (final r in results) ?TestKind.byId(r.test)}) {
    final before = (await db.resultsOf(
      kind.id,
      simulated: s.simulated,
      limit: 12,
      userId: owner,
    )).where((x) => x.startedAt.isBefore(s.startedAt) && (!kind.isVoice || VoiceAnalysis.isComparable(x.metrics))).take(5).toList();
    if (before.isNotEmpty) averages[kind] = before.map((e) => e.value).reduce((a, b) => a + b) / before.length;
  }
  final previous = (await db.sessions(
    simulated: s.simulated,
    limit: 40,
    userId: owner,
  )).where((x) => x.startedAt.isBefore(s.startedAt)).toList();
  return (results: results, previous: previous, averages: averages);
}

class _Detail {
  const _Detail(this.session, this.samples, this.events, this.background);
  final SessionRecord session;
  final List<SampleRecord> samples;
  final List<EventRecord> events;
  final SessionBackground background;

  List<TestResultRecord> get results => background.results;
}

final _detailProvider = FutureProvider.autoDispose.family<_Detail?, int>((ref, id) async {
  final db = ref.watch(databaseProvider);
  final s = await db.session(id);
  if (s == null) return null;
  return _Detail(s, await db.samples(id), await db.events(id), await sessionBackground(db, s));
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
    } catch (_) {
      showMessage(tr('Nu a mers. Încearcă din nou.'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete(int id) async {
    final ok = await confirmDialog(context, title: tr(S.deleteConfirm), confirmLabel: tr(S.delete), danger: true);
    if (!ok) return;
    await ref.read(databaseProvider).deleteSession(id);
    ref.invalidate(historyProvider);
    ref.invalidate(lastResultsProvider);
    if (mounted) Navigator.of(context).pop();
  }

  /// Antetul cu „înapoi” rămâne și când sesiunea se încarcă, lipsește sau nu se poate citi.
  Widget _missing(Widget child) => AppPage(title: tr(S.session), children: [child]);

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    final detail = ref.watch(_detailProvider(widget.sessionId));
    final threshold = ref.watch(settingsProvider.select((s) => s.alertThreshold));

    return Scaffold(
      body: detail.when(
        loading: () => _missing(const SkeletonCard(lines: 6)),
        error: (_, _) => _missing(
          ErrorCard(message: tr('Sesiunea nu s-a putut încărca.'), onRetry: () => ref.invalidate(_detailProvider(widget.sessionId))),
        ),
        data: (d) {
          if (d == null) return _missing(EmptyState(icon: Symbols.history_rounded, text: tr('Sesiunea nu mai există.')));
          final s = d.session;
          final duration = s.duration.inSeconds.clamp(1, 1 << 30);
          final alerts = d.events.where((e) => e.kind == EventKind.alert).toList();
          final motorSummary = MotorStateSummary.of(
            ref.watch(motorStateProvider),
            from: s.startedAt.subtract(const Duration(days: 7)),
            to: s.startedAt.add(const Duration(days: 1)),
          );
          final aiReport = AiProgressReportGenerator.generate(
            AiSessionContext(
              threshold: threshold,
              session: s,
              results: d.results,
              previousSessions: d.background.previous,
              previousTestAverages: d.background.averages,
              simulated: s.simulated,
              motorSummary: motorSummary,
            ),
          );
          return AppPage(
            title: tr(S.session),
            subtitle: [Fmt.longDate(s.startedAt), if (s.usesGlove) s.activity.label].join(' · '),
            trailing: s.simulated ? _Tag(tr(S.simulatedTag)) : null,
            children: [
              _SessionHero(session: s, samples: d.samples, results: d.results, threshold: threshold),
              AiReportCard(report: aiReport),
              // Testele fără mănușă nu au frecvență, medie și maxim: au doar rezultatul lor, mai jos.
              if (d.samples.isNotEmpty) ...[const SizedBox(height: 12), AppCard(child: SessionNumbers(session: s))],
              if (d.samples.isNotEmpty) ...[
                const SizedBox(height: 12),
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      AdaptiveRow(
                        minChildWidth: 140,
                        spacing: 8,
                        side: _AlertCount(alerts.length),
                        child: FitWords.text(tr(S.indexOverTime), style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w600)),
                      ),
                      const SizedBox(height: 8),
                      SessionChart(
                        values: [for (final x in d.samples) x.index.toDouble()],
                        times: [for (final x in d.samples) x.at.difference(s.startedAt)],
                        alertPositions: [for (final a in alerts) a.at.difference(s.startedAt).inSeconds / duration],
                        threshold: threshold,
                      ),
                      const SizedBox(height: 6),
                      // Graficul merge de la stânga la dreapta în toate limbile, deci și orele de sub el.
                      Row(
                        textDirection: TextDirection.ltr,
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
              if (d.results.isNotEmpty) ...[const SizedBox(height: 12), TestResultsCard(results: d.results)],
              if (s.note.isNotEmpty) ...[
                const SizedBox(height: 12),
                AppCard(
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(tr(S.note), style: TextStyle(fontSize: 16, color: AppColors.textMuted)),
                      FitWords.text(s.note, style: const TextStyle(fontSize: 18)),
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
                  style: TextButton.styleFrom(minimumSize: const Size.fromHeight(56), foregroundColor: AppColors.badFg),
                  onPressed: () => _delete(s.id),
                  icon: const Icon(Symbols.delete_rounded),
                  label: Text(tr(S.deleteSession), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

/// Rezultatul sesiunii, mare, în capul paginii: mâna cu media tremorului sau, la testele fără mănușă, inelul lor.
class _SessionHero extends StatelessWidget {
  const _SessionHero({required this.session, required this.samples, required this.results, required this.threshold});

  final SessionRecord session;
  final List<SampleRecord> samples;
  final List<TestResultRecord> results;
  final int threshold;

  int? _bend(int finger) {
    var sum = 0, count = 0;
    for (final s in samples) {
      if (finger < s.fingers.length && s.fingers[finger] != null) {
        sum += s.fingers[finger]!;
        count++;
      }
    }
    return count == 0 ? null : (sum / count).round();
  }

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    final only = results.length == 1 ? results.single : null;
    final kind = only == null ? null : TestKind.byId(only.test);
    final Widget hero;
    if (samples.isNotEmpty) {
      hero = HeroHand(index: session.avgIndex, threshold: threshold, fingers: [_bend(0), _bend(1)], describeFingers: true, height: 210);
    } else if (only != null && kind != null) {
      final score = kind.isScore;
      final severity = kind.isVoice ? VoiceBand.of(only.value).severity : Severity.fromIndex(only.value.round());
      hero = HeroRing(
        fraction: score ? only.value / 100 : only.value / 6,
        value: score ? '${only.value.round()}' : Fmt.decimal(only.value),
        caption: score ? tr('din 100') : tr('atingeri/s'),
        icon: testIcon(kind),
        color: score ? severity.dot : AppColors.healthTeal,
      );
    } else {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Center(child: hero),
    );
  }
}

/// Cifrele unei sesiuni cu mănușa: durata, frecvența, media și maximul.
class SessionNumbers extends StatelessWidget {
  const SessionNumbers({super.key, required this.session});
  final SessionRecord session;

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    final s = session;
    Metric index(String title, int value) =>
        Metric(title: tr(title), color: AppColors.healthRedFg, value: '$value', detail: Severity.fromIndex(value).label);
    return MetricGrid(
      spacing: 16,
      children: [
        Metric(title: tr(S.durationLabel), color: AppColors.accentDark, value: Fmt.duration(s.duration)),
        Metric(
          title: tr(S.avgFrequency),
          color: AppColors.healthRedFg,
          value: s.avgFrequency == null ? '—' : tr('{0} Hz', [Fmt.hz(s.avgFrequency!)]),
        ),
        index(S.avgIndex, s.avgIndex),
        index(S.maxIndex, s.maxIndex),
      ],
    );
  }
}

/// Rezultatele testelor unei evaluări; la tapping, mișcarea degetului.
class TestResultsCard extends StatelessWidget {
  const TestResultsCard({super.key, required this.results});
  final List<TestResultRecord> results;

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FitWords.text(
            results.length > 1 ? tr('Testele evaluării') : tr('Rezultatul testului'),
            style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          for (final (i, r) in results.indexed) ...[
            if (i > 0) Divider(color: AppColors.divider),
            Builder(
              builder: (context) {
                final k = TestKind.byId(r.test);
                final isVoice = k == TestKind.voice;
                final isSpiral = k == TestKind.spiral;
                final tremor = k?.isTremor ?? (!isVoice && !isSpiral);
                final value = (tremor || isVoice || isSpiral) ? r.value.round() : null;
                final voice = isVoice && VoiceAnalysis.isComparable(r.metrics) ? VoiceBand.of(r.value) : null;
                final subtitle = isVoice
                    ? voiceSummary(r.metrics)
                    : isSpiral
                    ? tr('deviație {0} % · oscilație {1} %', [
                        Fmt.fixed(r.metrics['radial_err_pct'] ?? 0, 1),
                        Fmt.fixed(r.metrics['osc_pct'] ?? 0, 2),
                      ])
                    : tremor
                    ? tr('maxim {0} · {1}', [
                        r.metrics['max'] ?? '—',
                        (r.metrics['freq'] ?? 0) > 0
                            ? tr('{0} Hz', [Fmt.hz((r.metrics['freq']!).toDouble())])
                            : tr('fără tremor măsurabil'),
                      ])
                    : '${tapCount(r.metrics['taps'] ?? 0)} · ${tr('{0} atingeri/s', [Fmt.decimal(r.value)])}';
                final name = Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FitWords.text(k?.title ?? r.test, style: const TextStyle(fontSize: 17.5, height: 1.28, fontWeight: FontWeight.w600)),
                    FitWords.text(subtitle, style: TextStyle(fontSize: 14.5, height: 1.3, color: AppColors.textMuted)),
                  ],
                );
                final chip = voice != null
                    ? SeverityChip(voice.severity, prefix: '$value', label: voice.label)
                    : value != null && !isVoice
                    ? SeverityChip(Severity.fromIndex(value), prefix: '$value')
                    : null;
                return Container(
                  constraints: const BoxConstraints(minHeight: 56),
                  alignment: AlignmentDirectional.centerStart,
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: chip == null ? name : AdaptiveRow(minChildWidth: 130, spacing: 10, side: chip, child: name),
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
            if (r.test == TestKind.voice.id && VoiceAnalysis.isComparable(r.metrics))
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                shape: const Border(),
                title: Text(tr('Detalii pentru medic'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                children: [VoiceMeasuresGrid(metrics: r.metrics)],
              ),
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
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: ShapeDecoration(color: AppColors.warningBg, shape: const StadiumBorder()),
      child: Text(
        text,
        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.warningFg),
      ),
    );
  }
}

/// Câte alerte au fost: punct roșu ca pe grafic, sau bifă verde când n-a fost niciuna.
class _AlertCount extends StatelessWidget {
  const _AlertCount(this.count);
  final int count;

  @override
  Widget build(BuildContext context) {
    translationsOf(context); // Se redesenează la schimbarea limbii.
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (count == 0)
          Icon(Symbols.check_circle_rounded, size: 18, fill: 1, color: AppColors.okFg)
        else
          Container(
            width: 11,
            height: 11,
            decoration: BoxDecoration(color: AppColors.recording, shape: BoxShape.circle),
          ),
        const SizedBox(width: 7),
        Flexible(
          child: FitWords.text(
            alertCount(count),
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: count == 0 ? AppColors.okFg : AppColors.recordingText),
          ),
        ),
      ],
    );
  }
}
