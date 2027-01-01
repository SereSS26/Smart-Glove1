import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../core/fit_words.dart';
import '../core/responsive.dart';
import '../core/theme.dart';
import '../l10n/messages.dart';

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
  Widget build(BuildContext context) => _Chip(
    label: semanticsLabel ?? '$title: $value',
    selected: selected,
    onTap: onTap,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        leading,
        const SizedBox(width: 9),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(title, style: TextStyle(fontSize: 14, height: 1.25, color: AppColors.textMuted)),
            Text(value, style: const TextStyle(fontSize: 14.5, height: 1.25, fontWeight: FontWeight.w600)),
          ],
        ),
      ],
    ),
  );
}

/// Primul cartonaș din rând: pagina cu toate pe scurt. Doar un desen, fără cifre.
class SummaryChip extends StatelessWidget {
  const SummaryChip({super.key, required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => _Chip(
    label: label,
    selected: selected,
    onTap: onTap,
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(Symbols.back_hand_rounded, size: 21, fill: 1, color: AppColors.healthRed),
        for (final width in [23.0, 16.0])
          Container(
            width: width,
            height: 2.5,
            margin: const EdgeInsets.only(top: 3.5),
            decoration: ShapeDecoration(color: AppColors.borderStrong, shape: const StadiumBorder()),
          ),
      ],
    ),
  );
}

class _Chip extends StatelessWidget {
  const _Chip({required this.label, required this.selected, required this.onTap, required this.child});

  final String label;
  final bool? selected;
  final VoidCallback onTap;
  final Widget child;

  static const _radius = 17.0;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    label: label,
    excludeSemantics: true,
    onTap: onTap,
    child: DecoratedBox(
      decoration: ShapeDecoration(shape: smooth(_radius), shadows: AppShadows.card),
      child: Material(
        // Cel ales e alb plin; celelalte lasă să se vadă puțin fondul, ca sticla.
        color: selected ?? true ? AppColors.surface : Color.lerp(AppColors.background, AppColors.surface, 0.45),
        shape: smooth(_radius, side: BorderSide(color: AppColors.isDark ? AppColors.border : AppColors.surface, width: 1.2)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 60, minWidth: AppSizes.touchTarget),
            child: Padding(padding: const EdgeInsetsDirectional.fromSTEB(12, 8, 14, 8), child: child),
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
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 7, children: children),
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
  const Headline(this.title, {super.key, this.detail, this.color});

  final String title;
  final String? detail;
  final Color? color;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      FitWords.text(title, style: AppText.headline.copyWith(color: color)),
      if (detail != null) ...[const SizedBox(height: 4), FitWords.text(detail!, style: AppText.lead)],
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
                style: TextStyle(fontSize: 15.5, height: 1.28, fontWeight: FontWeight.w600, color: color),
              ),
            ),
            if (onTap != null) Icon(Icons.chevron_right_rounded, size: 20, color: AppColors.mutedDot.withValues(alpha: 0.8)),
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
                    style: TextStyle(fontFamily: UiMessages.fontFamily, fontSize: 17),
                  ),
              ],
            ),
            style: AppText.display(22, height: 1.22).copyWith(fontFeatures: tabular),
          ),
        ),
        if (detail != null) FitWords.text(detail!, style: TextStyle(fontSize: 14.5, height: 1.3, color: AppColors.textMuted)),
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

/// Explicația de la capătul unei pagini: ce înseamnă cifrele de mai sus.
class AboutText extends StatelessWidget {
  const AboutText({super.key, required this.title, required this.text});

  final String title;
  final String text;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Semantics(header: true, child: FitWords.text(title, style: AppText.section)),
      const SizedBox(height: 6),
      FitWords.text(text, style: TextStyle(fontSize: 17, height: 1.4, color: AppColors.textMuted)),
    ],
  );
}
