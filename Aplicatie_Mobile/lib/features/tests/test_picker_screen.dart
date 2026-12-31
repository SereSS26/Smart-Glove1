import 'dart:math' show min;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../l10n/messages.dart';
import '../../app.dart';
import '../../core/adaptive_row.dart';
import '../../core/fit_words.dart';
import '../../core/glove_source.dart';
import '../../core/tests.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/db/models.dart';
import '../../state/providers.dart';
import '../connect/connect_screen.dart';
import '../session/session_screen.dart';
import 'spiral_test_screen.dart';
import 'test_runner_screen.dart';
import 'test_widgets.dart';
import 'voice_test_screen.dart';

/// Ultimul rezultat al fiecărui test (pentru „ultima dată: 42”).
final lastResultsProvider = FutureProvider.autoDispose<Map<TestKind, TestResultRecord>>((ref) async {
  ref.watch(authProvider);
  final db = ref.watch(databaseProvider);
  final simulated = ref.watch(settingsProvider.select((s) => s.demoMode));
  final out = <TestKind, TestResultRecord>{};
  for (final t in TestKind.values) {
    final r = await db.resultsOf(t.id, simulated: simulated, limit: 1);
    if (r.isNotEmpty) out[t] = r.first;
  }
  return out;
});

/// „Ce verificăm azi?”: o singură alegere mare (evaluarea completă), apoi testele una câte una, ca plăci,
/// și înregistrarea liberă. Fără mănușă, testele care au nevoie de ea apar estompate și duc spre conectare.
class TestPickerScreen extends ConsumerWidget {
  const TestPickerScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tr = translationsOf(context);
    final last = ref.watch(lastResultsProvider).value ?? const {};
    final connected = ref.watch(connectionProvider) == GloveConnection.connected && !ref.watch(liveProvider).stale;

    void openConnection() => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ConnectScreen()));
    void needGlove(String message) => showMessage(message, actionLabel: tr('Conectează'), onAction: openConnection);

    void run(List<TestKind> tests) {
      if (tests.length == 1 && tests.first == TestKind.voice) {
        Navigator.of(context).pushReplacement(MaterialPageRoute<void>(builder: (_) => const VoiceTestScreen()));
        return;
      }
      if (tests.length == 1 && tests.first == TestKind.spiral) {
        Navigator.of(context).pushReplacement(MaterialPageRoute<void>(builder: (_) => const SpiralTestScreen()));
        return;
      }
      if (tests.any((t) => t.needsGlove) && !connected) {
        needGlove(tr('Conectează mănușa ca să faci testul. Tapping pe ecran, spirala și testul vocal merg și fără ea.'));
        return;
      }
      Navigator.of(context).pushReplacement(MaterialPageRoute<void>(builder: (_) => TestRunnerScreen(tests: tests)));
    }

    Future<void> free() async {
      if (!connected) {
        needGlove(tr('Conectează mănușa ca să înregistrezi.'));
        return;
      }
      await ref.read(sessionProvider.notifier).start();
      if (context.mounted) Navigator.of(context).pushReplacement(MaterialPageRoute<void>(builder: (_) => const SessionScreen()));
    }

    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(AppSizes.pagePadding, 16, AppSizes.pagePadding, 12),
          children: [
            BackHeader(title: tr('Ce verificăm azi?')),
            const SizedBox(height: 8),
            if (!connected) ...[_GloveBanner(onTap: openConnection), const SizedBox(height: 8)],
            _AssessmentCard(last: last, onStart: () => run(TestKind.assessment)),
            const SizedBox(height: 12),
            Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: SectionLabel(tr('Sau un singur test'))),
            const SizedBox(height: 6),
            _TestGrid(
              tiles: [
                for (final t in TestKind.values)
                  _TestTile(
                    icon: testIcon(t),
                    title: t.title,
                    seconds: t.seconds,
                    noGlove: !t.needsGlove,
                    enabled: connected || !t.needsGlove,
                    onTap: () => run([t]),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            _TestRow(
              icon: Symbols.radio_button_checked_rounded,
              title: tr('Înregistrare liberă'),
              subtitle: tr('cât vrei · cu note și momente marcate'),
              enabled: connected,
              onTap: free,
            ),
          ],
        ),
      ),
    );
  }
}

/// Apare doar când mănușa nu e conectată: o singură atingere duce la conectare.
class _GloveBanner extends StatelessWidget {
  const _GloveBanner({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    final fg = AppColors.warningFg;
    return Material(
      color: AppColors.warningBg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: AppColors.warningBorder),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: AppSizes.touchTarget),
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(14, 8, 8, 8),
            child: Row(
              children: [
                Icon(Symbols.link_off_rounded, color: fg),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    tr('Mănușa nu e conectată'),
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: fg),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  tr('Conectează'),
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: fg),
                ),
                Icon(Symbols.chevron_right_rounded, color: fg),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Alegerea principală: evaluarea completă, cu un singur buton mare.
class _AssessmentCard extends StatelessWidget {
  const _AssessmentCard({required this.last, required this.onStart});

  final Map<TestKind, TestResultRecord> last;
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    final tremor = [for (final t in TestKind.assessment.where((t) => t.isTremor)) last[t]?.value].whereType<double>().toList();
    final average = tremor.isEmpty ? null : (tremor.reduce((a, b) => a + b) / tremor.length).round();
    const white = Colors.white;
    final soft = Colors.white.withValues(alpha: 0.88);
    final buttonText = AppColors.isDark ? const Color(0xFF7A1F47) : const Color(0xFFA3214F);
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 14),
      decoration: BoxDecoration(gradient: AppColors.gradient, borderRadius: BorderRadius.circular(24), boxShadow: AppShadows.button),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FitWords.text(
            tr('Evaluare completă'),
            style: const TextStyle(fontSize: 23, fontWeight: FontWeight.w800, color: white, height: 1.15),
          ),
          const SizedBox(height: 2),
          Text(
            tr('4 teste · 3 min'),
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: soft),
          ),
          if (average != null) ...[
            const SizedBox(height: 6),
            FitWords.text(
              tr('Ultima: tremor {0} · {1}', [average, Severity.fromIndex(average).label]),
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: white),
            ),
          ],
          const SizedBox(height: 12),
          Material(
            color: AppColors.isDark ? const Color(0xFFFFE3EE) : white,
            borderRadius: BorderRadius.circular(18),
            child: InkWell(
              borderRadius: BorderRadius.circular(18),
              onTap: onStart,
              child: Container(
                height: 52,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Symbols.play_arrow_rounded, fill: 1, color: buttonText),
                    const SizedBox(width: 8),
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          tr('Începe evaluarea'),
                          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: buttonText),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Plăcile testelor, câte două pe rând (aerisite, ușor de atins și fără cuvinte tăiate).
class _TestGrid extends StatelessWidget {
  const _TestGrid({required this.tiles});
  final List<Widget> tiles;

  @override
  Widget build(BuildContext context) {
    const gap = 10.0;
    return LayoutBuilder(
      builder: (context, constraints) {
        final perRow = AdaptiveRow.columns(context, constraints.maxWidth, 125).clamp(1, 2);
        return Column(
          children: [
            for (var start = 0; start < tiles.length; start += perRow) ...[
              if (start > 0) const SizedBox(height: gap),
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Un test rămas singur pe ultimul rând se întinde pe toată lățimea.
                    for (var i = start; i < min(start + perRow, tiles.length); i++) ...[
                      if (i > start) const SizedBox(width: gap),
                      Expanded(child: tiles[i]),
                    ],
                  ],
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

/// Un test: iconița, numele scurt și durata. Estompat când are nevoie de mănușă și ea nu e conectată.
class _TestTile extends StatelessWidget {
  const _TestTile({
    required this.icon,
    required this.title,
    required this.seconds,
    required this.enabled,
    required this.onTap,
    this.noGlove = false,
  });

  final IconData icon;
  final String title;
  final int seconds;
  final bool enabled;
  final bool noGlove;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    return Semantics(
      button: true,
      label: '$title, $seconds s',
      excludeSemantics: true,
      child: Opacity(
        opacity: enabled ? 1 : 0.5,
        child: DecoratedBox(
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(20), boxShadow: AppShadows.card),
          child: Material(
            color: AppColors.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
              side: BorderSide(color: AppColors.cardBorder),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(color: AppColors.accentSoft, borderRadius: BorderRadius.circular(11)),
                          child: Icon(icon, size: 22, color: AppColors.accentDark),
                        ),
                        const Spacer(),
                        Text(
                          '$seconds s',
                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.textMuted, fontFeatures: tabular),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    FitWords.text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, height: 1.15)),
                    if (noGlove) ...[
                      const SizedBox(height: 2),
                      Text(
                        tr('fără mănușă'),
                        style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.okFg),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TestRow extends StatelessWidget {
  const _TestRow({required this.icon, required this.title, required this.subtitle, required this.onTap, this.enabled = true});

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: enabled ? 1 : 0.5,
      child: DecoratedBox(
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(20), boxShadow: AppShadows.card),
        child: Material(
          color: AppColors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: BorderSide(color: AppColors.cardBorder),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 64),
              child: Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(12, 10, 10, 10),
                child: Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(color: AppColors.accentSoft, borderRadius: BorderRadius.circular(14)),
                      child: Icon(icon, color: AppColors.accentDark),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          FitWords.text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                          FitWords.text(subtitle, style: TextStyle(fontSize: 15, color: AppColors.textMuted)),
                        ],
                      ),
                    ),
                    Icon(Symbols.chevron_right_rounded, color: AppColors.textMuted, size: 26),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
