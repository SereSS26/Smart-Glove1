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

/// Cartonaș alb cu colțuri de 24 și umbră moale rozalie (pe tema întunecată: margine fină).
class AppCard extends StatelessWidget {
  const AppCard({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.color});

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    // Material (nu Container), ca butoanele și comutatoarele din cartonaș să-și arate efectul la apăsare.
    return DecoratedBox(
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(AppSizes.radius), boxShadow: AppShadows.card),
      child: Material(
        color: color ?? AppColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppSizes.radius),
          side: BorderSide(color: AppColors.cardBorder),
        ),
        clipBehavior: Clip.antiAlias,
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

/// Etichetă de secțiune cu majuscule rărite (ex. „TREMOR”, „DEGETE”).
class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return FitWords.text(text.toUpperCase(), style: Theme.of(context).textTheme.labelLarge?.copyWith(color: AppColors.textMuted));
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
      decoration: BoxDecoration(color: severity.background, borderRadius: BorderRadius.circular(999)),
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

/// Titlul unei file, anunțat ca titlu și de cititorul de ecran.
class PageTitle extends StatelessWidget {
  const PageTitle(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) =>
      Semantics(container: true, header: true, child: FitWords.text(text, style: Theme.of(context).textTheme.headlineMedium));
}

/// Antetul ecranelor secundare: buton mare de înapoi + titlu.
class BackHeader extends StatelessWidget {
  const BackHeader({super.key, required this.title, this.subtitle, this.trailing, this.onBack, this.showBack = true});

  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onBack;

  /// Fără butonul înapoi (ex. detaliul din dreapta, pe tabletă).
  final bool showBack;

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    final header = Row(
      children: [
        if (showBack) ...[
          DecoratedBox(
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), boxShadow: AppShadows.card),
            child: SizedBox(
              width: AppSizes.touchTarget,
              height: AppSizes.touchTarget,
              child: Material(
                color: AppColors.surface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: BorderSide(color: AppColors.cardBorder),
                ),
                // Separat de titlu: altfel cititorul de ecran le spune pe amândouă ca pe un singur buton.
                child: Semantics(
                  container: true,
                  button: true,
                  label: tr('Înapoi'),
                  child: Tooltip(
                    message: tr('Înapoi'),
                    excludeFromSemantics: true,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: onBack ?? () => Navigator.of(context).maybePop(),
                      // Săgeata se întoarce singură la limbile scrise de la dreapta la stânga.
                      child: Icon(Icons.arrow_back_rounded, size: 26, color: AppColors.text),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 14),
        ],
        Expanded(
          child: Semantics(
            container: true,
            header: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FitWords.text(title, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, height: 1.15)),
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

/// Buton mare cu contur, iconiță pe fond roz pal și o explicație sub titlu.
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
        side: BorderSide(color: AppColors.borderStrong, width: 1.4),
        backgroundColor: AppColors.surface,
        foregroundColor: AppColors.text,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      ),
      child: Row(
        mainAxisAlignment: centered ? MainAxisAlignment.center : MainAxisAlignment.start,
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(color: enabled ? AppColors.accentSoft : AppColors.track, borderRadius: BorderRadius.circular(13)),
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
      decoration: BoxDecoration(
        color: AppColors.warningBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.warningBorder),
      ),
      child: FitWords.text(
        text.toUpperCase(),
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, letterSpacing: 0.9, color: AppColors.warningFg),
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
      shape: StadiumBorder(side: BorderSide(color: AppColors.border)),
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
