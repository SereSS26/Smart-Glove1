import 'package:flutter/material.dart';

import '../l10n/messages.dart';
import 'adaptive_row.dart';
import 'fit_words.dart';
import 'theme.dart';

/// Ecran care umple înălțimea disponibilă, dar devine derulabil când conținutul e mai înalt (telefon mic sau text mărit).
class FillOrScroll extends StatelessWidget {
  const FillOrScroll({super.key, required this.padding, required this.child});

  final EdgeInsetsGeometry padding;
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => SingleChildScrollView(
      padding: padding,
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: constraints.maxHeight - padding.vertical),
        child: IntrinsicHeight(child: child),
      ),
    ),
  );
}

/// Cartonaș alb, cu margine subțire și o umbră abia văzută (pe tema întunecată: doar marginea).
class AppCard extends StatelessWidget {
  const AppCard({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.color});

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    // Material (nu Container), ca butoanele și comutatoarele din cartonaș să-și arate efectul la apăsare.
    return DecoratedBox(
      decoration: ShapeDecoration(shape: smooth(AppSizes.radius), shadows: AppShadows.card),
      child: Material(
        color: color ?? AppColors.surface,
        shape: smooth(AppSizes.radius, side: hairline()),
        clipBehavior: Clip.antiAlias,
        // Pe cartonașul alb, câmpurile de scris sunt gri; pe fondul gri al paginii, albe.
        child: InputDecorationTheme(
          data: Theme.of(context).inputDecorationTheme.copyWith(fillColor: AppColors.field),
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
  }
}

/// Iconiță albă pe un pătrat rotunjit, în culoarea categoriei. Stă mereu lângă un text care spune același lucru.
class IconBadge extends StatelessWidget {
  const IconBadge(this.icon, {super.key, this.color, this.size = 36});

  final IconData icon;

  /// Implicit: albastrul acțiunilor.
  final Color? color;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: ShapeDecoration(color: color ?? AppColors.accent, shape: smooth(size * 0.28)),
    child: Icon(icon, size: size * 0.6, fill: 1, color: Colors.white),
  );
}

/// Titlul unei secțiuni (ex. „Medicamentele mele”), cu iconița și culoarea categoriei, dacă are una.
class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key, this.icon, this.color});

  final String text;
  final IconData? icon;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final color = this.color ?? AppColors.text;
    final label = FitWords.text(text, style: Theme.of(context).textTheme.labelLarge?.copyWith(color: color));
    if (icon == null) return label;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 22, fill: 1, color: color),
        const SizedBox(width: 7),
        Flexible(child: label),
      ],
    );
  }
}

/// Pastila de severitate: punct colorat + cuvânt.
class SeverityChip extends StatelessWidget {
  const SeverityChip(this.severity, {super.key, this.prefix, this.label});

  final Severity severity;

  /// Text înaintea cuvântului (ex. indicele: „48 · moderat”).
  final String? prefix;

  /// Alt cuvânt decât cel al treptei (ex. la voce: „crescut”).
  final String? label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      decoration: ShapeDecoration(color: severity.background, shape: const StadiumBorder()),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 9,
            height: 9,
            decoration: BoxDecoration(color: severity.dot, shape: BoxShape.circle),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: FitWords.text(
              [?prefix, label ?? severity.label].join(' · '),
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: severity.foreground, fontFeatures: tabular),
            ),
          ),
        ],
      ),
    );
  }
}

/// Titlul mare al unei pagini, anunțat ca titlu și de cititorul de ecran.
class PageTitle extends StatelessWidget {
  const PageTitle(this.text, {super.key, this.subtitle});
  final String text;
  final String? subtitle;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    header: true,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FitWords.text(text, style: Theme.of(context).textTheme.headlineMedium),
        if (subtitle != null) ...[
          const SizedBox(height: 4),
          FitWords.text(subtitle!, style: TextStyle(fontSize: 17, height: 1.3, color: AppColors.textMuted)),
        ],
      ],
    ),
  );
}

/// Butonul rotund și mare de înapoi.
class RoundBackButton extends StatelessWidget {
  const RoundBackButton({super.key, this.onBack});
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final label = translationsOf(context)('Înapoi');
    return DecoratedBox(
      decoration: BoxDecoration(shape: BoxShape.circle, boxShadow: AppShadows.floating),
      child: Material(
        color: AppColors.surface,
        shape: CircleBorder(side: hairline()),
        // Separat de titlu: altfel cititorul de ecran le spune pe amândouă ca pe un singur buton.
        child: Semantics(
          container: true,
          button: true,
          label: label,
          child: Tooltip(
            message: label,
            excludeFromSemantics: true,
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onBack ?? () => Navigator.of(context).maybePop(),
              // Săgeata se întoarce singură la limbile scrise de la dreapta la stânga.
              child: SizedBox.square(
                dimension: AppSizes.touchTarget,
                child: Icon(Icons.arrow_back_ios_new_rounded, size: 22, color: AppColors.text),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Antetul ecranelor care nu se derulează (teste, asistent): butonul înapoi și titlul, pe același rând.
class BackHeader extends StatelessWidget {
  const BackHeader({super.key, required this.title, this.subtitle, this.trailing, this.onBack});

  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final header = Row(
      children: [
        RoundBackButton(onBack: onBack),
        const SizedBox(width: 14),
        Expanded(
          child: Semantics(
            container: true,
            header: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FitWords.text(title, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, height: 1.15, letterSpacing: -0.3)),
                if (subtitle != null) FitWords.text(subtitle!, style: TextStyle(fontSize: 16, color: AppColors.textMuted)),
              ],
            ),
          ),
        ),
      ],
    );
    return trailing == null ? header : AdaptiveRow(minChildWidth: 170, side: trailing!, child: header);
  }
}

/// Buton mare cu contur, iconiță pe fond albastru pal și o explicație sub titlu.
class OutlineBigButton extends StatelessWidget {
  const OutlineBigButton({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    required this.onPressed,
    this.centered = false,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback? onPressed;
  final bool centered;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    return OutlinedButton(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(AppSizes.buttonHeight),
        padding: const EdgeInsets.fromLTRB(12, 8, 16, 8),
        backgroundColor: AppColors.surface,
        foregroundColor: AppColors.text,
      ),
      child: Row(
        mainAxisAlignment: centered ? MainAxisAlignment.center : MainAxisAlignment.start,
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: ShapeDecoration(color: enabled ? AppColors.accentSoft : AppColors.track, shape: smooth(13)),
            child: Icon(icon, color: enabled ? AppColors.accentDark : AppColors.textMuted, size: 24),
          ),
          const SizedBox(width: 14),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                FitWords.text(
                  title,
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: enabled ? AppColors.text : AppColors.textMuted),
                ),
                if (subtitle != null)
                  FitWords.text(
                    subtitle!,
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w400, color: AppColors.textMuted),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Bandă care arată că datele sunt simulate.
class SimulatedBanner extends StatelessWidget {
  const SimulatedBanner(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      decoration: ShapeDecoration(
        color: AppColors.warningBg,
        shape: smooth(AppSizes.tileRadius, side: hairline(AppColors.warningBorder)),
      ),
      child: FitWords.text(
        text.toUpperCase(),
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, letterSpacing: 0.4, color: AppColors.warningFg),
      ),
    );
  }
}

/// Pastilă rotunjită din bara de sus (ex. starea conexiunii, alimentarea).
class StatusPill extends StatelessWidget {
  const StatusPill({super.key, required this.child, this.onTap, this.color});

  final Widget child;
  final VoidCallback? onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: color ?? AppColors.surface,
      shape: StadiumBorder(side: hairline()),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: AppSizes.touchTarget),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [Flexible(child: child)],
            ),
          ),
        ),
      ),
    );
  }
}
