import 'package:flutter/material.dart';

import '../core/fit_words.dart';
import '../core/theme.dart';
import '../services/feedback.dart';

/// O variantă dintr-o alegere: valoarea, eticheta și, opțional, o iconiță.
class Choice<T> {
  const Choice(this.value, this.label, {this.icon});
  final T value;
  final String label;
  final IconData? icon;
}

/// Plăci mari, una lângă alta, cu iconiță și etichetă (ex. Bluetooth · Demo).
/// Cea aleasă are contur roz și fundal roz pal.
class ChoiceTiles<T> extends StatelessWidget {
  const ChoiceTiles({
    super.key,
    required this.options,
    required this.selected,
    required this.onChanged,
    this.height = AppSizes.touchTarget,
    this.minTileWidth = 112,
  });

  final List<Choice<T>> options;
  final T selected;
  final ValueChanged<T> onChanged;
  final double height;

  /// Sub lățimea asta, plăcile trec una sub alta.
  final double minTileWidth;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        final scale = MediaQuery.textScalerOf(context).scale(17) / 17;
        final columns = (c.maxWidth / (minTileWidth * scale)).floor().clamp(1, options.length);
        final width = (c.maxWidth - 12 * (columns - 1)) / columns;
        return Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [for (final option in options) SizedBox(width: width, child: _tile(option))],
        );
      },
    );
  }

  Widget _tile(Choice<T> o) {
    final on = o.value == selected;
    final fg = on ? AppColors.accentDark : AppColors.textMuted;
    return Semantics(
      selected: on,
      button: true,
      inMutuallyExclusiveGroup: true,
      child: Material(
        color: on ? AppColors.accentSoft : AppColors.surfaceRaised,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: on ? AppColors.accent : AppColors.border, width: on ? 2 : 1.4),
        ),
        child: InkWell(
          customBorder: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          onTap: () {
            if (o.value == selected) return;
            Haptics.selection();
            onChanged(o.value);
          },
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: height),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (o.icon != null) ...[Icon(o.icon, size: 22, color: fg), const SizedBox(width: 8)],
                  Flexible(
                    child: FitWords.text(
                      o.label,
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: fg),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Comutator segmentat: o „pastilă” albă alunecă peste un fond roz pal (ex. Zi · Săptămână · Lună).
class AppSegmented<T> extends StatelessWidget {
  const AppSegmented({
    super.key,
    required this.options,
    required this.selected,
    required this.onChanged,
    this.height = 64,
    this.minSegmentHeight = AppSizes.touchTarget,
  });

  final List<Choice<T>> options;
  final T selected;
  final ValueChanged<T> onChanged;
  final double height;

  /// Cel mai mic segment (implicit ținta de atingere a aplicației, 56).
  final double minSegmentHeight;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        final scale = MediaQuery.textScalerOf(context).scale(17) / 17;
        // Etichetele rămân la mărimea aleasă de utilizator; pe telefon mic trec pe rânduri.
        final stacked = c.maxWidth / options.length < 88 * scale;
        return Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(color: AppColors.track, borderRadius: BorderRadius.circular(18)),
          child: stacked
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < options.length; i++) ...[if (i > 0) const SizedBox(height: 8), _segment(context, options[i])],
                  ],
                )
              : Row(
                  children: [
                    for (var i = 0; i < options.length; i++) ...[
                      if (i > 0) const SizedBox(width: 8),
                      Expanded(child: _segment(context, options[i])),
                    ],
                  ],
                ),
        );
      },
    );
  }

  Widget _segment(BuildContext context, Choice<T> o) {
    final on = o.value == selected;
    return Semantics(
      selected: on,
      button: true,
      inMutuallyExclusiveGroup: true,
      child: AnimatedContainer(
        duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 100),
        curve: Curves.easeOutCubic,
        decoration: BoxDecoration(
          // Pe tema întunecată fundalul cardului e mai închis decât șina, deci varianta aleasă se colorează.
          color: on ? (AppColors.isDark ? AppColors.accentSoft : AppColors.surface) : Colors.transparent,
          borderRadius: BorderRadius.circular(14),
          boxShadow: on ? AppShadows.segment : null,
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () {
              if (o.value == selected) return;
              Haptics.selection();
              onChanged(o.value);
            },
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: (height - 8).clamp(minSegmentHeight, double.infinity)),
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                  child: FitWords.text(
                    o.label,
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: on ? AppColors.accentDark : AppColors.textMuted),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Valoare schimbată cu `−` și `+`, fără tastatură și fără cursor (mai ușor cu o mână care tremură).
class StepperField extends StatelessWidget {
  const StepperField({
    super.key,
    required this.value,
    required this.onMinus,
    required this.onPlus,
    required this.minusLabel,
    required this.plusLabel,
    this.valueWidth = 56,
  });

  final String value;
  final VoidCallback? onMinus;
  final VoidCallback? onPlus;
  final String minusLabel;
  final String plusLabel;
  final double valueWidth;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _StepButton(icon: Icons.remove_rounded, label: minusLabel, onPressed: onMinus),
        SizedBox(
          width: valueWidth,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, fontFeatures: tabular),
            ),
          ),
        ),
        _StepButton(icon: Icons.add_rounded, label: plusLabel, onPressed: onPlus),
      ],
    );
  }
}

class _StepButton extends StatelessWidget {
  const _StepButton({required this.icon, required this.label, required this.onPressed});

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: AppSizes.touchTarget,
      child: OutlinedButton(
        onPressed: onPressed == null
            ? null
            : () {
                Haptics.selection();
                onPressed!();
              },
        style: OutlinedButton.styleFrom(
          minimumSize: const Size.square(AppSizes.touchTarget),
          padding: EdgeInsets.zero,
          backgroundColor: AppColors.surfaceRaised,
          side: BorderSide(color: AppColors.borderStrong, width: 1.4),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          foregroundColor: AppColors.accentDark,
        ),
        child: Icon(icon, size: 26, semanticLabel: label),
      ),
    );
  }
}
