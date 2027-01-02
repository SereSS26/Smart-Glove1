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
import '../../ui/ui.dart';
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

    // Mesajul cu „Conectează” rămâne pe ecran și după ce pagina asta se închide.
    final navigator = Navigator.of(context);
    void openConnection() => navigator.push(MaterialPageRoute<void>(builder: (_) => const ConnectScreen()));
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
      body: AppPage(
        title: tr('Ce verificăm azi?'),
        children: [
          if (!connected) ...[_GloveBanner(onTap: openConnection), const SizedBox(height: 8)],
          _AssessmentCard(last: last, onStart: () => run(TestKind.assessment)),
          const SizedBox(height: 26),
          Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: SectionLabel(tr('Sau un singur test'))),
          const SizedBox(height: 12),
          TileGrid(
            tileWidth: 125,
            maxColumns: 3,
            children: [
              for (final t in TestKind.values) _TestTile(test: t, enabled: connected || !t.needsGlove, onTap: () => run([t])),
            ],
          ),
          const SizedBox(height: 12),
          Opacity(
            opacity: connected ? 1 : 0.5,
            child: OutlineBigButton(
              icon: Symbols.radio_button_checked_rounded,
              title: tr('Înregistrare liberă'),
              subtitle: tr('cât vrei · cu note și momente marcate'),
              onPressed: free,
            ),
          ),
        ],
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
      shape: smooth(20),
      clipBehavior: Clip.antiAlias,
      child: Pressable(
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
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: fg),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  tr('Conectează'),
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: fg),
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

/// Alegerea principală: evaluarea completă, pe un cartonaș colorat, cu un singur buton mare.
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
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
      decoration: ShapeDecoration(
        shape: smooth(AppSizes.radius + 4),
        // Tot albastrul butoanelor, mai închis spre colț: textul alb se citește bine peste tot.
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF0073E6), Color(0xFF0052BD)],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AdaptiveRow(
            minChildWidth: 170,
            side: const ExcludeSemantics(child: HandPulseLogo(size: 104, strokeWidth: 2.2)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr('Evaluare').toUpperCase(),
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: white.withValues(alpha: 0.92)),
                ),
                const SizedBox(height: 3),
                FitWords.text(tr('Cum e mâna ta azi?'), style: AppText.display(25, color: white)),
                const SizedBox(height: 5),
                FitWords.text(tr('4 teste · 3 min'), style: const TextStyle(fontSize: 16, color: white)),
                if (average != null)
                  FitWords.text(
                    tr('Ultima: tremor {0} · {1}', [average, Severity.fromIndex(average).label]),
                    style: const TextStyle(fontSize: 16, color: white),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: white, foregroundColor: AppPalette.light.accentDark),
            onPressed: onStart,
            icon: const Icon(Symbols.play_arrow_rounded, fill: 1),
            label: FitWords.text(tr('Începe evaluarea'), textAlign: TextAlign.center),
          ),
        ],
      ),
    );
  }
}

/// Un test: iconița, numele scurt și durata. Estompat când are nevoie de mănușă și ea nu e conectată.
class _TestTile extends StatelessWidget {
  const _TestTile({required this.test, required this.enabled, required this.onTap});

  final TestKind test;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    return Opacity(
      opacity: enabled ? 1 : 0.5,
      child: AppTile(
        semanticsLabel: '${test.title}, ${test.seconds} s',
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Row(
              children: [
                Icon(testIcon(test), size: 28, fill: 1, color: testTint(test).color),
                const Spacer(),
                Text(
                  '${test.seconds} s',
                  style: TextStyle(fontSize: 15, color: AppColors.textMuted, fontFeatures: tabular),
                ),
              ],
            ),
            const SizedBox(height: 8),
            FitWords.text(test.title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600, height: 1.2)),
            if (!test.needsGlove) Text(tr('fără mănușă'), style: TextStyle(fontSize: 14.5, height: 1.35, color: AppColors.okFg)),
          ],
        ),
      ),
    );
  }
}
