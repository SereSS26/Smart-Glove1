import 'package:flutter/material.dart';

import '../l10n/messages.dart';
import 'adaptive_row.dart';
import 'fit_words.dart';
import 'tap_pause.dart';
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

/// Cartonaș alb, plat, cu colțuri mari. Cu [glow], fondul paginii din jurul lui prinde culoarea categoriei.
class AppCard extends StatelessWidget {
  const AppCard({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.color, this.glow, this.onTap});

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? color;
  final Color? glow;

  /// Tot cartonașul e un buton.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    // Material (nu Container), ca butoanele și comutatoarele din cartonaș să-și arate efectul la apăsare.
    final card = Material(
      color: glow == null ? color ?? CardTone.of(context) : Color.lerp(CardTone.of(context), glow, AppColors.isDark ? 0.08 : 0.035),
      shape: smooth(AppSizes.radius),
      clipBehavior: Clip.antiAlias,
      // Pe cartonașul alb, câmpurile de scris sunt gri; pe fondul gri al paginii, albe.
      child: InputDecorationTheme(
        data: Theme.of(context).inputDecorationTheme.copyWith(fillColor: AppColors.field),
        child: onTap == null
            ? Padding(padding: padding, child: child)
            : Pressable(
                onTap: onTap,
                child: Padding(padding: padding, child: child),
              ),
      ),
    );
    if (glow == null) return card;
    return DecoratedBox(
      decoration: ShapeDecoration(shape: smooth(AppSizes.radius), shadows: AppShadows.glow(glow!)),
      child: card,
    );
  }
}

/// Un rând sau un cartonaș întreg care se apasă. Cititorul de ecran îl anunță ca buton, cu tot textul lui și numai cu al lui.
class Pressable extends StatelessWidget {
  const Pressable({super.key, required this.onTap, required this.child, this.borderRadius, this.customBorder});

  /// Null = doar se citește.
  final VoidCallback? onTap;
  final Widget child;
  final BorderRadius? borderRadius;
  final ShapeBorder? customBorder;

  @override
  Widget build(BuildContext context) => Semantics(
    container: onTap != null,
    button: onTap == null ? null : true,
    child: InkWell(onTap: onTap, borderRadius: borderRadius, customBorder: customBorder, child: child),
  );
}

/// Culoarea cartonașelor dintr-un loc. Foile de jos o schimbă: pe tema întunecată, cartonașele lor sunt mai deschise.
class CardTone extends InheritedWidget {
  const CardTone({super.key, required this.color, required super.child});

  final Color color;

  static Color of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<CardTone>()?.color ?? AppColors.surface;

  @override
  bool updateShouldNotify(CardTone old) => old.color != color;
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
    decoration: ShapeDecoration(color: color ?? AppColors.accentIcon, shape: smooth(size * 0.27)),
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
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: severity.foreground, fontFeatures: tabular),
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

/// Butonul rotund de înapoi, de sticlă. Cercul e mai mic decât locul în care se poate apăsa.
class RoundBackButton extends StatelessWidget {
  const RoundBackButton({super.key, this.onBack});
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final label = translationsOf(context)('Înapoi');
    // Separat de titlu: altfel cititorul de ecran le spune pe amândouă ca pe un singur buton.
    return Semantics(
      container: true,
      button: true,
      label: label,
      child: Tooltip(
        message: label,
        excludeFromSemantics: true,
        child: GlassCircleButton(
          onTap: onBack ?? () => Navigator.of(context).maybePop(),
          // Săgeata se întoarce singură la limbile scrise de la dreapta la stânga.
          child: Icon(Icons.arrow_back_ios_new_rounded, size: 20, color: AppColors.text),
        ),
      ),
    );
  }
}

/// Un cerc alb care plutește, cu o iconiță. Se poate apăsa pe tot pătratul din jur.
class GlassCircleButton extends StatelessWidget {
  const GlassCircleButton({super.key, required this.child, required this.onTap, this.size = 46});

  final Widget child;
  final VoidCallback? onTap;
  final double size;

  @override
  Widget build(BuildContext context) => InkWell(
    customBorder: const CircleBorder(),
    onTap: onTap,
    child: SizedBox.square(
      dimension: AppSizes.touchTarget,
      child: Center(
        child: Container(
          width: size,
          height: size,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: AppColors.floating, shape: BoxShape.circle, boxShadow: AppShadows.floating),
          child: child,
        ),
      ),
    ),
  );
}

/// Un buton rotund de sticlă cu o iconiță, din capul unei pagini; numele lui apare la apăsare lungă și la cititorul de ecran.
class RoundIconButton extends StatelessWidget {
  const RoundIconButton({super.key, required this.icon, required this.label, required this.onPressed, this.size = 46, this.busy = false});

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final double size;

  /// Lucrează: în locul iconiței se învârte o rotiță.
  final bool busy;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    button: true,
    enabled: onPressed != null,
    label: label,
    child: Tooltip(
      message: label,
      excludeFromSemantics: true,
      child: GlassCircleButton(
        size: size,
        onTap: onPressed,
        child: busy
            ? SizedBox.square(dimension: size * 0.45, child: const CircularProgressIndicator(strokeWidth: 2.4))
            : Icon(icon, size: size * 0.52, color: onPressed == null ? AppColors.mutedDot : AppColors.text),
      ),
    ),
  );
}

/// O capsulă albă care plutește, cu iconiță și text: butoanele din capul paginii care au nevoie de un nume.
class GlassCapsuleButton extends StatelessWidget {
  const GlassCapsuleButton({super.key, required this.icon, required this.label, required this.onPressed, this.semanticsLabel});

  final IconData icon;
  final String label;
  final String? semanticsLabel;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    button: true,
    label: semanticsLabel ?? label,
    excludeSemantics: true,
    onTap: onPressed,
    child: InkWell(
      customBorder: const StadiumBorder(),
      onTap: onPressed,
      // Ca la butoanele rotunde: se vede mai mic decât locul în care se poate apăsa.
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: AppSizes.touchTarget),
        child: Center(
          widthFactor: 1,
          heightFactor: 1,
          child: Container(
            constraints: const BoxConstraints(minHeight: 46),
            padding: const EdgeInsetsDirectional.fromSTEB(14, 6, 18, 6),
            decoration: ShapeDecoration(color: AppColors.floating, shape: const StadiumBorder(), shadows: AppShadows.floating),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 22, color: AppColors.text),
                const SizedBox(width: 8),
                Flexible(
                  child: FitWords.text(label, style: const TextStyle(fontSize: 17, height: 1.2, fontWeight: FontWeight.w500)),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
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
                FitWords.text(title, style: AppText.display(24, weight: FontWeight.w700, height: 1.15)),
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

/// Buton mare, secundar: o capsulă albă (gri pe un cartonaș), cu iconiță albastră și o explicație sub titlu.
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
      onPressed: steady(context, onPressed),
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(AppSizes.buttonHeight),
        padding: const EdgeInsetsDirectional.fromSTEB(18, 9, 18, 9),
        // Pe cartonașul alb, gri; pe fondul gri al paginii, alb (aceeași regulă ca la câmpurile de scris).
        backgroundColor: Theme.of(context).inputDecorationTheme.fillColor,
        foregroundColor: AppColors.text,
      ),
      child: Row(
        mainAxisAlignment: centered ? MainAxisAlignment.center : MainAxisAlignment.start,
        children: [
          Icon(icon, color: enabled ? AppColors.accentIcon : AppColors.textMuted, size: 25, fill: 1),
          const SizedBox(width: 13),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                FitWords.text(
                  title,
                  style: TextStyle(fontSize: 17.5, fontWeight: FontWeight.w500, color: enabled ? AppColors.text : AppColors.textMuted),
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
      decoration: ShapeDecoration(color: AppColors.warningBg, shape: const StadiumBorder()),
      child: FitWords.text(
        text,
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 14, height: 1.25, fontWeight: FontWeight.w600, color: AppColors.warningFg),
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
      shape: const StadiumBorder(),
      child: Pressable(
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
