import 'package:flutter/material.dart';

import '../core/fit_words.dart';
import '../core/responsive.dart';
import '../core/theme.dart';

/// Un cartonaș mic: un desen, numele și cifra lui. Apăsat, deschide locul de unde vine cifra.
class TopicChip extends StatelessWidget {
  const TopicChip({
    super.key,
    required this.leading,
    required this.title,
    required this.value,
    required this.onTap,
    this.semanticsLabel,
    this.selected,
  });

  final Widget leading;
  final String title;
  final String value;
  final VoidCallback onTap;

  /// Implicit: numele și cifra.
  final String? semanticsLabel;

  /// Când cartonașul e un filtru: ales sau nu.
  final bool? selected;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    label: semanticsLabel ?? '$title: $value',
    excludeSemantics: true,
    onTap: onTap,
    child: DecoratedBox(
      decoration: ShapeDecoration(shape: smooth(20), shadows: AppShadows.card),
      child: Material(
        color: AppColors.surface,
        shape: smooth(20, side: selected ?? false ? BorderSide(color: AppColors.accent, width: 2) : hairline()),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 60, minWidth: 104),
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(12, 8, 16, 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  leading,
                  const SizedBox(width: 10),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        title,
                        style: TextStyle(fontSize: 14, height: 1.2, fontWeight: FontWeight.w600, color: AppColors.textMuted),
                      ),
                      Text(
                        value,
                        style: const TextStyle(fontSize: 16, height: 1.25, fontWeight: FontWeight.w800, fontFeatures: tabular),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// Rândul de cartonașe mici care se trage cu degetul, de la o margine a ecranului la cealaltă.
class TopicStrip extends StatelessWidget {
  const TopicStrip({super.key, required this.children, this.margin});

  final List<Widget> children;

  /// Primul cartonaș începe la linia conținutului de dedesubt. Implicit, marginea paginii în care stă rândul.
  final double? margin;

  @override
  Widget build(BuildContext context) {
    final page = margin == null ? PageMargin.maybeOf(context) : null;
    final strip = SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      clipBehavior: Clip.none,
      padding: EdgeInsets.symmetric(horizontal: margin ?? page ?? 0),
      child: IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 8, children: children),
      ),
    );
    return page == null ? strip : EdgeToEdge(margin: page, child: strip);
  }
}

/// Un cerc care se umple cât [value] (0–1), pentru cartonașele mici.
class MiniRing extends StatelessWidget {
  const MiniRing({super.key, required this.value, required this.color, this.size = 32, this.child});

  final double value;
  final Color color;
  final double size;
  final Widget? child;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: Stack(
      fit: StackFit.expand,
      children: [
        Padding(
          padding: EdgeInsets.all(size * 0.07),
          child: CircularProgressIndicator(
            value: value.clamp(0, 1),
            strokeWidth: size * 0.14,
            strokeCap: StrokeCap.round,
            color: color,
            backgroundColor: AppColors.track,
          ),
        ),
        if (child != null) Center(child: child),
      ],
    ),
  );
}

/// Concluzia spusă în cuvinte simple, direct pe fond, cu explicația dedesubt.
class Headline extends StatelessWidget {
  const Headline(this.title, {super.key, this.detail, this.color, this.size = 30});

  final String title;
  final String? detail;
  final Color? color;
  final double size;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      FitWords.text(
        title,
        style: TextStyle(fontSize: size, fontWeight: FontWeight.w800, height: 1.15, letterSpacing: -0.5, color: color),
      ),
      if (detail != null) ...[
        const SizedBox(height: 4),
        FitWords.text(detail!, style: TextStyle(fontSize: 17, height: 1.35, color: AppColors.textMuted)),
      ],
    ],
  );
}

/// O cifră cu numele ei colorat deasupra și o explicație dedesubt; stau câte două pe rând (vezi `MetricGrid`).
class Metric extends StatelessWidget {
  const Metric({super.key, required this.title, required this.value, required this.color, this.unit, this.detail, this.onTap});

  final String title;
  final String value;
  final String? unit;
  final String? detail;

  /// Culoarea numelui: una dintre culorile de text ale categoriilor.
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: FitWords.text(
                title,
                style: TextStyle(fontSize: 16, height: 1.25, fontWeight: FontWeight.w700, color: color),
              ),
            ),
            if (onTap != null) Icon(Icons.chevron_right_rounded, size: 22, color: AppColors.mutedDot),
          ],
        ),
        const SizedBox(height: 2),
        FitWords(
          child: Text.rich(
            TextSpan(
              text: value,
              children: [
                if (unit != null)
                  TextSpan(
                    text: '\u00A0$unit',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, letterSpacing: 0, color: AppColors.textMuted),
                  ),
              ],
            ),
            style: const TextStyle(fontSize: 26, height: 1.15, fontWeight: FontWeight.w800, letterSpacing: -0.5, fontFeatures: tabular),
          ),
        ),
        if (detail != null) FitWords.text(detail!, style: TextStyle(fontSize: 15, height: 1.3, color: AppColors.textMuted)),
      ],
    );
    if (onTap == null) return MergeSemantics(child: body);
    return Semantics(
      container: true,
      button: true,
      child: InkWell(borderRadius: BorderRadius.circular(AppSizes.tileRadius), onTap: onTap, child: body),
    );
  }
}
