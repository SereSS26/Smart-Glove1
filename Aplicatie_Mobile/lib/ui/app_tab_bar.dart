import 'package:flutter/material.dart';

import '../core/theme.dart';

/// O filă din bara de jos; [hint] e numele întreg, când eticheta e scurtată.
class AppTab {
  const AppTab(this.icon, this.label, {this.hint});
  final IconData icon;
  final String label;
  final String? hint;
}

/// Bara de jos. Numele filelor se văd întregi în orice limbă: pe un ecran îngust se micșorează toate la fel,
/// atât cât să încapă cel mai lung.
class AppTabBar extends StatelessWidget {
  const AppTabBar({super.key, required this.tabs, required this.selected, required this.onSelected});

  final List<AppTab> tabs;
  final int selected;
  final ValueChanged<int> onSelected;

  /// Cât mărește bara de navigare din Flutter etichetele, cel mult.
  static const _maxTextScale = 1.3;

  double _shrink(BuildContext context, TextStyle style, double room) {
    final painter = TextPainter(
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: _maxTextScale),
    );
    var widest = 0.0;
    for (final tab in tabs) {
      painter
        ..text = TextSpan(text: tab.label, style: style)
        ..layout();
      if (painter.width > widest) widest = painter.width;
    }
    painter.dispose();
    return widest > room ? room / widest : 1;
  }

  @override
  Widget build(BuildContext context) {
    final textScale = MediaQuery.textScalerOf(context).scale(15) / 15;
    final theme = NavigationBarTheme.of(context);
    final style = theme.labelTextStyle!;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: Border(top: BorderSide(color: AppColors.divider)),
      ),
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final shrink = _shrink(context, style.resolve({WidgetState.selected})!, constraints.maxWidth / tabs.length - 6);
              return NavigationBarTheme(
                data: theme.copyWith(
                  labelTextStyle: WidgetStateProperty.resolveWith((states) => style.resolve(states)!.apply(fontSizeFactor: shrink)),
                ),
                child: NavigationBar(
                  height: 72 + 64 * (textScale - 1).clamp(0, 1.5),
                  selectedIndex: selected,
                  onDestinationSelected: onSelected,
                  destinations: [
                    for (final tab in tabs)
                      NavigationDestination(
                        icon: Icon(tab.icon),
                        selectedIcon: Icon(tab.icon, fill: 1),
                        label: tab.label,
                        tooltip: tab.hint,
                      ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
