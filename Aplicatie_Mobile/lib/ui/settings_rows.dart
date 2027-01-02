import 'package:flutter/material.dart';

import '../core/fit_words.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import '../services/feedback.dart';
import 'choices.dart';

/// Grup de rânduri într-un cartonaș, cu linii subțiri între ele (Setări).
class SettingsGroup extends StatelessWidget {
  const SettingsGroup({super.key, required this.children, this.icons = false});

  final List<Widget> children;

  /// Rândurile au iconițe: linia dintre ele începe de la text.
  final bool icons;

  @override
  Widget build(BuildContext context) {
    return Material(
      clipBehavior: Clip.antiAlias,
      color: CardTone.of(context),
      shape: smooth(AppSizes.radius),
      child: Column(
        children: [
          for (var i = 0; i < children.length; i++) ...[if (i > 0) Divider(indent: icons ? 62 : 16, endIndent: 16), children[i]],
        ],
      ),
    );
  }
}

/// Iconița (dacă are), titlul și explicația unui rând.
class RowLabel extends StatelessWidget {
  const RowLabel({super.key, required this.title, this.subtitle, this.icon, this.iconColor, this.color});

  final String title;
  final String? subtitle;
  final IconData? icon;
  final Color? iconColor;
  final Color? color;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      if (icon != null) ...[IconBadge(icon!, color: iconColor, size: 32), const SizedBox(width: 14)],
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            FitWords.text(title, style: TextStyle(fontSize: 17.5, height: 1.28, color: color ?? AppColors.text)),
            if (subtitle != null) FitWords.text(subtitle!, style: TextStyle(fontSize: 14.5, height: 1.3, color: AppColors.textMuted)),
          ],
        ),
      ),
    ],
  );
}

/// Rând care deschide alt ecran: titlu, explicație și săgeată.
class NavRow extends StatelessWidget {
  const NavRow({
    super.key,
    required this.title,
    this.subtitle,
    required this.onTap,
    this.icon,
    this.iconColor,
    this.danger = false,
    this.arrow = true,
  });

  final String title;
  final String? subtitle;
  final VoidCallback onTap;
  final IconData? icon;
  final Color? iconColor;
  final bool danger;

  /// Fără săgeată, când în dreapta stă altceva (un comutator).
  final bool arrow;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: AppSizes.touchTarget),
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 12, 8),
          child: Row(
            children: [
              Expanded(
                child: RowLabel(
                  title: title,
                  subtitle: subtitle,
                  icon: icon,
                  iconColor: danger ? AppColors.danger : iconColor,
                  color: danger ? AppColors.badFg : null,
                ),
              ),
              if (arrow) const RowChevron(),
            ],
          ),
        ),
      ),
    );
  }
}

/// Săgeata mică de la capătul unui rând sau al unui nume care se deschide.
class RowChevron extends StatelessWidget {
  const RowChevron({super.key, this.size = 22, this.color});

  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) =>
      Icon(Icons.chevron_right_rounded, size: size, color: color ?? AppColors.mutedDot.withValues(alpha: 0.75));
}

/// Rând cu comutator pornit/oprit.
class SwitchRow extends StatelessWidget {
  const SwitchRow({super.key, required this.title, this.subtitle, this.icon, this.iconColor, required this.value, required this.onChanged});

  final String title;
  final String? subtitle;
  final IconData? icon;
  final Color? iconColor;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    void toggle() {
      Haptics.selection();
      onChanged(!value);
    }

    return Semantics(
      container: true,
      toggled: value,
      child: InkWell(
        onTap: toggle,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: AppSizes.touchTarget),
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 12, 8),
            child: Row(
              children: [
                Expanded(
                  child: RowLabel(title: title, subtitle: subtitle, icon: icon, iconColor: iconColor),
                ),
                const SizedBox(width: 8),
                AppSwitch(value: value),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
