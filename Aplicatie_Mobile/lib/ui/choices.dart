import 'package:flutter/cupertino.dart' show CupertinoSwitch;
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
/// Cea aleasă are contur albastru și fundal albastru pal.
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
        shape: smooth(
          AppSizes.tileRadius,
          side: BorderSide(color: on ? AppColors.accent : AppColors.borderStrong, width: on ? 2 : 1),
        ),
        child: InkWell(
          customBorder: smooth(AppSizes.tileRadius),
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
                    child: FitWords(
                      child: Text(
                        o.label,
                        textAlign: TextAlign.center,
                        // Pe două rânduri, iconița rămâne lângă cuvinte.
                        textWidthBasis: TextWidthBasis.longestLine,
                        style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: fg),
                      ),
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

/// Comutator segmentat: varianta aleasă alunecă de la una la alta pe un fond gri (ex. Zi · Săptămână · Lună).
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
        // Etichetele rămân cam la mărimea aleasă de utilizator: dacă un cuvânt ar trebui micșorat mai mult, trec pe rânduri.
        final room = (c.maxWidth - 6) / options.length - 16;
        final stacked = widestOf(context, options.map((o) => o.label), _style(true)).word * 0.86 > room;
        return DecoratedBox(
          decoration: ShapeDecoration(color: AppColors.track, shape: stacked ? smooth(24) : const StadiumBorder()),
          child: Padding(
            padding: const EdgeInsets.all(3),
            child: stacked
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final (i, option) in options.indexed) ...[
                        if (i > 0) const SizedBox(height: 4),
                        DecoratedBox(
                          decoration: option.value == selected ? _thumb(smooth(21)) : const BoxDecoration(),
                          child: _segment(option, smooth(21)),
                        ),
                      ],
                    ],
                  )
                : Stack(
                    children: [
                      Positioned.fill(child: _slidingThumb(context)),
                      Row(children: [for (final option in options) Expanded(child: _segment(option, const StadiumBorder()))]),
                    ],
                  ),
          ),
        );
      },
    );
  }

  static TextStyle _style(bool on) =>
      TextStyle(fontSize: 17, fontWeight: on ? FontWeight.w800 : FontWeight.w700, color: on ? AppColors.text : AppColors.textMuted);

  static ShapeDecoration _thumb(ShapeBorder shape) => ShapeDecoration(color: AppColors.segment, shape: shape, shadows: AppShadows.segment);

  Widget _slidingThumb(BuildContext context) {
    final at = options.indexWhere((o) => o.value == selected);
    if (at < 0) return const SizedBox.shrink();
    return AnimatedAlign(
      duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      alignment: AlignmentDirectional(options.length < 2 ? 0 : -1 + 2 * at / (options.length - 1), 0),
      child: FractionallySizedBox(
        widthFactor: 1 / options.length,
        heightFactor: 1,
        child: DecoratedBox(decoration: _thumb(const StadiumBorder())),
      ),
    );
  }

  Widget _segment(Choice<T> o, ShapeBorder shape) {
    final on = o.value == selected;
    return Semantics(
      selected: on,
      button: true,
      inMutuallyExclusiveGroup: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          customBorder: shape,
          onTap: () {
            if (on) return;
            Haptics.selection();
            onChanged(o.value);
          },
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: (height - 6).clamp(minSegmentHeight, double.infinity)),
            child: Center(
              heightFactor: 1,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                child: FitWords.text(o.label, textAlign: TextAlign.center, style: _style(on)),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Comutatorul pornit/oprit. Fără [onChanged] e doar desenul: rândul întreg îl schimbă și spune starea cititorului de ecran.
class AppSwitch extends StatelessWidget {
  const AppSwitch({super.key, required this.value, this.onChanged, this.label});

  final bool value;
  final ValueChanged<bool>? onChanged;

  /// Ce pornește și ce oprește, pentru cititorul de ecran.
  final String? label;

  @override
  Widget build(BuildContext context) {
    final drawing = ExcludeSemantics(
      child: IgnorePointer(
        child: CupertinoSwitch(
          value: value,
          onChanged: (_) {},
          activeTrackColor: AppColors.connected,
          inactiveTrackColor: AppColors.switchOff,
        ),
      ),
    );
    final change = onChanged;
    if (change == null) return drawing;
    void toggle() {
      Haptics.selection();
      change(!value);
    }

    return Semantics(
      container: true,
      toggled: value,
      label: label,
      onTap: toggle,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onTap: toggle,
        child: SizedBox(
          width: 68,
          height: AppSizes.touchTarget,
          child: Center(child: drawing),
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
          shape: const CircleBorder(),
          foregroundColor: AppColors.accentDark,
        ),
        child: Icon(icon, size: 26, semanticLabel: label),
      ),
    );
  }
}
