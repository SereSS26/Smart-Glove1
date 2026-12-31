import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/fit_words.dart';
import '../core/theme.dart';
import '../services/feedback.dart';
import 'glass.dart';

/// O filă; [hint] e numele întreg, când eticheta e scurtată.
class AppTab {
  const AppTab(this.icon, this.label, {this.hint});
  final IconData icon;
  final String label;
  final String? hint;
}

/// Bara de file: o capsulă de sticlă care plutește deasupra conținutului. Numele filelor se văd întregi în orice limbă:
/// pe un ecran îngust se micșorează toate la fel, atât cât să încapă cel mai lung.
class AppTabBar extends StatelessWidget {
  const AppTabBar({super.key, required this.tabs, required this.selected, required this.onSelected, this.action});

  final List<AppTab> tabs;
  final int selected;
  final ValueChanged<int> onSelected;

  /// Butonul de lângă file (asistentul): rotund, lângă capsulă, sau lung, deasupra ei, când nu e loc.
  final Widget Function({required bool round})? action;

  /// Textul din telefon poate mări etichetele, cel mult atât.
  static const _maxTextScale = 1.3;
  static const _side = 12.0;
  static const _gap = 8.0;

  /// Lățimea butonului rotund.
  static const actionSize = 66.0;

  static TextStyle _style(bool on) => TextStyle(
    fontSize: 12.5,
    height: 1.2,
    letterSpacing: 0,
    fontWeight: on ? FontWeight.w800 : FontWeight.w700,
    color: on ? AppColors.accentDark : AppColors.text,
  );

  /// Cât de mult trebuie micșorate etichetele ca să încapă toate în [room].
  double _shrink(BuildContext context, double room) {
    final widest = widestOf(context, tabs.map((t) => t.label), _style(true), maxScale: _maxTextScale).line;
    return widest > room ? room / widest : 1;
  }

  @override
  Widget build(BuildContext context) {
    final safe = MediaQuery.paddingOf(context);
    return Padding(
      // Pe iPhone, bara coboară puțin peste zona barei de jos a sistemului.
      padding: EdgeInsets.fromLTRB(safe.left + _side, 6, safe.right + _side, math.max(safe.bottom - 12, 10)),
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: LayoutBuilder(
            builder: (context, constraints) {
              double shrink(double width) => _shrink(context, (width - 8) / tabs.length - 2);
              final beside = constraints.maxWidth - actionSize - _gap;
              if (action case final action? when shrink(beside) >= 0.83) {
                return IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(child: _capsule(context, shrink(beside))),
                      const SizedBox(width: _gap),
                      SizedBox(width: actionSize, child: action(round: true)),
                    ],
                  ),
                );
              }
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (action != null) ...[action!(round: false), const SizedBox(height: _gap)],
                  _capsule(context, shrink(constraints.maxWidth)),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _capsule(BuildContext context, double shrink) {
    final still = MediaQuery.disableAnimationsOf(context);
    return Glass(
      shape: const StadiumBorder(),
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Stack(
          children: [
            // Fila aleasă are un fond care alunecă de la una la alta.
            Positioned.fill(
              child: AnimatedAlign(
                duration: still ? Duration.zero : const Duration(milliseconds: 260),
                curve: Curves.easeOutCubic,
                alignment: AlignmentDirectional(tabs.length < 2 ? 0 : -1 + 2 * selected / (tabs.length - 1), 0),
                child: FractionallySizedBox(
                  widthFactor: 1 / tabs.length,
                  heightFactor: 1,
                  child: DecoratedBox(
                    decoration: ShapeDecoration(
                      color: AppColors.isDark ? AppColors.surfaceRaised : AppColors.track,
                      shape: const StadiumBorder(),
                    ),
                  ),
                ),
              ),
            ),
            Row(children: [for (var i = 0; i < tabs.length; i++) Expanded(child: _tab(context, i, shrink))]),
          ],
        ),
      ),
    );
  }

  Widget _tab(BuildContext context, int i, double shrink) {
    final tab = tabs[i];
    final on = i == selected;
    void select() {
      if (!on) Haptics.selection();
      onSelected(i);
    }

    return Semantics(
      key: ValueKey('fila $i'),
      button: true,
      selected: on,
      label: '${tab.hint ?? tab.label}\n${MaterialLocalizations.of(context).tabLabel(tabIndex: i + 1, tabCount: tabs.length)}',
      excludeSemantics: true,
      onTap: select,
      child: InkWell(
        customBorder: const StadiumBorder(),
        // Sub cursorul de mouse, mai palidă decât fila aleasă.
        hoverColor: AppColors.text.withValues(alpha: 0.03),
        onTap: select,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(tab.icon, size: 27, fill: on ? 1 : 0, color: on ? AppColors.accentDark : AppColors.text),
              const SizedBox(height: 1),
              MediaQuery.withClampedTextScaling(
                maxScaleFactor: _maxTextScale,
                child: FitWords.text(
                  tab.label,
                  textAlign: TextAlign.center,
                  style: _style(on).apply(fontSizeFactor: shrink),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
