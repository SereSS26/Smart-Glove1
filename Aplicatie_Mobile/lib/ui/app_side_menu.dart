import 'package:flutter/material.dart';

import '../core/fit_words.dart';
import '../core/strings.dart';
import '../core/theme.dart';
import '../services/feedback.dart';
import 'app_tab_bar.dart';
import 'logo.dart';

/// Meniul lateral, pentru tabletă și pentru telefonul ținut culcat: aceleași file ca în bara de jos.
class AppSideMenu extends StatelessWidget {
  const AppSideMenu({super.key, required this.tabs, required this.selected, required this.onSelected, required this.wide, this.action});

  final List<AppTab> tabs;
  final int selected;
  final ValueChanged<int> onSelected;

  /// Numele stau lângă iconițe; altfel, sub ele.
  final bool wide;

  /// Butonul de sub file (asistentul pacientului).
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final ltr = Directionality.of(context) == TextDirection.ltr;
    // Pe un telefon culcat înălțimea e puțină: rămân doar filele.
    final short = MediaQuery.sizeOf(context).height < 500;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.tabBar,
        border: BorderDirectional(end: BorderSide(color: AppColors.borderStrong, width: 0.6)),
      ),
      child: SafeArea(
        left: ltr,
        right: !ltr,
        child: SizedBox(
          width: wide ? 248 : 104,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!short) Padding(padding: EdgeInsets.fromLTRB(wide ? 18 : 0, 18, wide ? 18 : 0, 14), child: _brand()),
              Expanded(
                child: SingleChildScrollView(
                  padding: EdgeInsets.symmetric(horizontal: wide ? 12 : 8, vertical: short ? 8 : 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [for (var i = 0; i < tabs.length; i++) _tab(context, i)],
                  ),
                ),
              ),
              if (action != null) Padding(padding: EdgeInsets.fromLTRB(wide ? 12 : 8, 6, wide ? 12 : 8, short ? 8 : 16), child: action),
            ],
          ),
        ),
      ),
    );
  }

  Widget _brand() => ExcludeSemantics(
    child: wide
        ? const Row(
            children: [
              AppMark(size: 38, shadow: false),
              SizedBox(width: 12),
              Expanded(
                child: FitWords(
                  child: Text(S.appTitle, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, letterSpacing: -0.3)),
                ),
              ),
            ],
          )
        : const Center(child: AppMark(size: 38, shadow: false)),
  );

  Widget _tab(BuildContext context, int i) {
    final tab = tabs[i];
    final on = i == selected;
    final icon = Icon(tab.icon, size: 27, fill: on ? 1 : 0, color: on ? AppColors.accentDark : AppColors.mutedDot);
    final label = MediaQuery.withClampedTextScaling(
      maxScaleFactor: wide ? 1.6 : 1.3,
      child: FitWords.text(
        tab.label,
        textAlign: wide ? TextAlign.start : TextAlign.center,
        style: TextStyle(
          fontSize: wide ? 17 : 13,
          fontWeight: on ? FontWeight.w800 : FontWeight.w700,
          color: on ? AppColors.accentDark : AppColors.textMuted,
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Semantics(
        key: ValueKey('fila $i'),
        button: true,
        selected: on,
        label: '${tab.hint ?? tab.label}\n${MaterialLocalizations.of(context).tabLabel(tabIndex: i + 1, tabCount: tabs.length)}',
        excludeSemantics: true,
        onTap: () => onSelected(i),
        child: Material(
          color: on ? AppColors.accentSoft : Colors.transparent,
          borderRadius: BorderRadius.circular(AppSizes.tileRadius),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () {
              Haptics.selection();
              onSelected(i);
            },
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: wide ? AppSizes.touchTarget : 64),
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: wide ? 14 : 4, vertical: 6),
                child: wide
                    ? Row(
                        children: [
                          icon,
                          const SizedBox(width: 14),
                          Expanded(child: label),
                        ],
                      )
                    : Column(mainAxisAlignment: MainAxisAlignment.center, children: [icon, const SizedBox(height: 3), label]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
