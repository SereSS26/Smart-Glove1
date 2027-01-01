import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../core/theme.dart';

/// Sticlă mată: ce trece pe dedesubt se vede neclar, iar textul de deasupra rămâne ușor de citit.
/// Cu „contrast mărit” din telefon, fondul e plin.
class Glass extends StatelessWidget {
  const Glass({super.key, required this.child, this.shape = const RoundedRectangleBorder(), this.floating = true, this.strength = 1});

  final OutlinedBorder shape;
  final Widget child;

  /// Cu umbră și contur, ca o piesă care plutește.
  final bool floating;

  /// 0 = nu se vede deloc (nimic nu e dedesubt), 1 = sticlă întreagă.
  final double strength;

  @override
  Widget build(BuildContext context) {
    final solid = MediaQuery.highContrastOf(context);
    final alpha = solid ? 1.0 : (AppColors.isDark ? 0.78 : 0.76);
    final panel = DecoratedBox(
      decoration: ShapeDecoration(
        color: AppColors.tabBar.withValues(alpha: alpha * strength),
        // O margine luminoasă, ca muchia sticlei.
        shape: floating ? shape.copyWith(side: BorderSide(color: AppColors.isDark ? AppColors.borderStrong : Colors.white)) : shape,
      ),
      child: Material(type: MaterialType.transparency, child: child),
    );
    final glass = strength == 0
        ? panel
        : ClipPath(
            clipper: ShapeBorderClipper(shape: shape, textDirection: Directionality.of(context)),
            child: solid
                ? panel
                : BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 16 * strength, sigmaY: 16 * strength),
                    child: panel,
                  ),
          );
    if (!floating) return glass;
    return DecoratedBox(
      decoration: ShapeDecoration(shape: shape, shadows: AppShadows.floating),
      child: glass,
    );
  }
}
