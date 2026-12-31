import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../l10n/messages.dart';
import '../../core/format.dart';
import '../../core/tests.dart';
import '../../core/theme.dart';
import '../../ui/ui.dart';

/// Iconița fiecărui test.
IconData testIcon(TestKind t) => switch (t) {
  TestKind.rest => Symbols.back_hand_rounded,
  TestKind.postural => Symbols.front_hand_rounded,
  TestKind.kinetic => Symbols.touch_app_rounded,
  TestKind.tappingGlove => Symbols.pinch_rounded,
  TestKind.tappingScreen => Symbols.smartphone_rounded,
  TestKind.spiral => Symbols.draw_rounded,
  TestKind.voice => Symbols.mic_rounded,
};

/// Eticheta scurtă din evaluare („1 · Repaus”).
String testShortName(TestKind t) => switch (t) {
  TestKind.rest => tr('Repaus'),
  TestKind.postural => tr('Postural'),
  TestKind.kinetic => tr('În mișcare'),
  TestKind.tappingGlove => tr('Tapping'),
  TestKind.tappingScreen => tr('Tapping pe ecran'),
  TestKind.spiral => tr('Spirală'),
  TestKind.voice => tr('Voce'),
};

/// Rezultatul pe scurt: „42” sau „3,2 atingeri/s”.
String formatTestValue(TestKind t, double v) => t.isScore ? '${v.round()}' : tr('{0} atingeri/s', [Fmt.decimal(v)]);

/// Culoarea fiecărui fel de test, aceeași peste tot: tremorul roșu, degetele turcoaz, spirala violet, vocea indigo.
Tint testTint(TestKind t) => switch (t) {
  TestKind.spiral => Tint.spiral,
  TestKind.voice => Tint.voice,
  _ when t.isTapping => Tint.fingers,
  _ => Tint.tremor,
};

/// Ce scrie sub numărul de secunde din inel.
String secondsLeftCaption(int left) => left == 1 ? tr('secundă rămasă') : tr('secunde rămase');

/// Inelul de timp al testului: se golește pe măsură ce trec secundele.
class CountdownRing extends StatelessWidget {
  const CountdownRing({
    super.key,
    required this.fraction,
    required this.label,
    required this.caption,
    required this.color,
    this.size = 200,
  });

  final double fraction;
  final String label;
  final String caption;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) =>
      HeroRing(fraction: fraction, value: label, caption: caption, color: color, size: size, liveRegion: true);
}

/// Bara de pași din evaluare: plin = gata, pe jumătate = pasul curent.
class StepBar extends StatelessWidget {
  const StepBar({super.key, required this.count, required this.current, required this.progress});

  final int count;
  final int current;

  /// Cât din pasul curent a trecut (0–1).
  final double progress;

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    return Semantics(
      label: tr('Pasul {0} din {1}', [current + 1, count]),
      excludeSemantics: true,
      child: Row(
        children: [
          for (var i = 0; i < count; i++) ...[
            if (i > 0) const SizedBox(width: 6),
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  value: i < current ? 1 : (i == current ? progress : 0),
                  minHeight: 8,
                  color: AppColors.accent,
                  backgroundColor: AppColors.track,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Testul de tapping pe ecran: două cercuri mari; cel de atins acum e plin.
class TapTargets extends StatelessWidget {
  const TapTargets({super.key, required this.next, required this.onHit, required this.onMiss, required this.enabled});

  /// 0 = cercul din stânga, 1 = cel din dreapta.
  final int next;
  final ValueChanged<int> onHit;
  final VoidCallback onMiss;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    Widget target(int i) {
      final active = enabled && i == next;
      return Semantics(
        button: true,
        label: i == 0 ? tr('Cercul din stânga') : tr('Cercul din dreapta'),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: enabled ? (_) => i == next ? onHit(i) : onMiss() : null,
          child: AnimatedContainer(
            duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 120),
            width: 132,
            height: 132,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: active ? AppColors.healthTeal : AppColors.healthTealSoft,
              border: Border.all(color: AppColors.healthTeal, width: 3),
            ),
            child: Icon(Symbols.touch_app_rounded, size: 44, fill: 1, color: active ? Colors.white : AppColors.healthTealFg),
          ),
        ),
      );
    }

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: enabled ? (_) => onMiss() : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [target(0), target(1)]),
      ),
    );
  }
}
