import 'package:flutter/material.dart';

import '../l10n/messages.dart';
import '../core/fit_words.dart';
import '../core/theme.dart';

/// „Cu 12 % mai bine decât săptămâna trecută”; null = nu e cu ce compara. La tremor, mai puțin înseamnă mai bine.
String? tremorComparison(int? percent, String before) => switch (percent) {
  null => null,
  0 => tr('La fel ca {0}', [before]),
  final v when v < 0 => tr('Cu {0} % mai bine decât {1}', [-v, before]),
  final v => tr('Cu {0} % mai rău decât {1}', [v, before]),
};

/// Diferența față de perioada anterioară: săgeată + procent + cuvânt („▼ 12 % · mai bine”).
/// La tremor, mai puțin înseamnă mai bine ([lowerIsBetter]); la tapping, invers.
class DeltaBadge extends StatelessWidget {
  const DeltaBadge({super.key, required this.percent, this.lowerIsBetter = true, this.showWord = true});

  final int percent;
  final bool lowerIsBetter;
  final bool showWord;

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    final better = percent == 0 ? null : (percent < 0) == lowerIsBetter;
    final bg = better == null ? AppColors.track : (better ? AppColors.okBg : AppColors.badBg);
    final fg = better == null ? AppColors.textMuted : (better ? AppColors.okFg : AppColors.badFg);
    final word = better == null ? tr('la fel') : (better ? tr('mai bine') : tr('mai rău'));
    final text = percent == 0 ? '0\u00A0%' : '${percent.abs()}\u00A0%';
    return Semantics(
      label: percent == 0
          ? tr('la fel ca înainte')
          : tr('{0} cu {1} la sută, {2}', [percent < 0 ? tr('scade') : tr('crește'), percent.abs(), word]),
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: ShapeDecoration(color: bg, shape: const StadiumBorder()),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (percent != 0) Icon(percent < 0 ? Icons.arrow_downward_rounded : Icons.arrow_upward_rounded, size: 16, color: fg),
            const SizedBox(width: 2),
            Flexible(
              child: FitWords.text(
                showWord && percent != 0 ? '$text · $word' : text,
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: fg),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Cifre câte două pe rând (patru pe tabletă); fiecare rând e cât cea mai înaltă, deci textul mărit nu e tăiat.
class MetricGrid extends StatelessWidget {
  const MetricGrid({super.key, required this.children, this.spacing = 10});

  final List<Widget> children;
  final double spacing;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        final scale = MediaQuery.textScalerOf(context).scale(17) / 17;
        if (c.maxWidth < 300 || c.maxWidth / scale < 310) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < children.length; i++) ...[if (i > 0) SizedBox(height: spacing), children[i]],
            ],
          );
        }
        final columns = c.maxWidth / scale >= 700 && children.length >= 4 ? 4 : 2;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < children.length; i += columns) ...[
              if (i > 0) SizedBox(height: spacing),
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var j = i; j < i + columns; j++) ...[
                      if (j > i) SizedBox(width: spacing),
                      Expanded(child: j < children.length ? children[j] : const SizedBox.shrink()),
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

/// Stare goală: ilustrație simplă, o propoziție și, dacă are sens, un buton.
class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.text, this.actionLabel, this.onAction});

  final IconData icon;
  final String text;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 88,
            height: 88,
            decoration: BoxDecoration(color: AppColors.accentSoft, shape: BoxShape.circle),
            child: Icon(icon, size: 42, color: AppColors.accentDark),
          ),
          const SizedBox(height: 14),
          FitWords.text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 18, height: 1.4, color: AppColors.textMuted),
          ),
          if (actionLabel != null) ...[
            const SizedBox(height: 14),
            OutlinedButton(
              onPressed: onAction,
              child: FitWords.text(actionLabel!, textAlign: TextAlign.center),
            ),
          ],
        ],
      ),
    );
  }
}
