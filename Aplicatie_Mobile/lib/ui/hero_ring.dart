import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/theme.dart';

/// Inelul mare al unui rezultat fără mână desenată (vocea, spirala, tapping-ul, timpul rămas): se umple cât [fraction],
/// cu cifra în mijloc.
class HeroRing extends StatelessWidget {
  const HeroRing({
    super.key,
    required this.fraction,
    required this.value,
    required this.color,
    this.caption,
    this.icon,
    this.size = 190,
    this.semanticsLabel,
    this.liveRegion = false,
  });

  final double fraction;
  final String value;
  final String? caption;

  /// Iconița categoriei, deasupra cifrei.
  final IconData? icon;
  final Color color;
  final double size;
  final String? semanticsLabel;
  final bool liveRegion;

  @override
  Widget build(BuildContext context) => Semantics(
    label: semanticsLabel ?? [value, ?caption].join(' '),
    liveRegion: liveRegion,
    excludeSemantics: true,
    child: SizedBox.square(
      dimension: size,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: fraction.clamp(0, 1)),
        duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 600),
        curve: Curves.easeOutCubic,
        builder: (context, filled, child) =>
            CustomPaint(painter: _HeroRingPainter(filled, color, AppColors.track, AppColors.isDark), child: child),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) Icon(icon, size: size * 0.14, fill: 1, color: color),
              // Cifra crește odată cu inelul, nu cu textul din telefon; altfel ar trece peste el.
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: size * 0.62),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    value,
                    textScaler: TextScaler.noScaling,
                    style: TextStyle(
                      fontSize: size * 0.32,
                      height: 1.05,
                      letterSpacing: -1.5,
                      fontWeight: FontWeight.w800,
                      fontFeatures: tabular,
                    ),
                  ),
                ),
              ),
              if (caption != null)
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: size * 0.56),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      caption!,
                      textScaler: TextScaler.noScaling,
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: AppColors.textMuted),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _HeroRingPainter extends CustomPainter {
  _HeroRingPainter(this.fraction, this.color, this.track, this.dark);

  final double fraction;
  final Color color, track;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = size.width * 0.115;
    final rect = Rect.fromCircle(center: size.center(Offset.zero), radius: (size.width - stroke) / 2);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = stroke;
    canvas.drawArc(rect, 0, 2 * math.pi, false, paint..color = track);
    if (fraction <= 0) return;
    canvas.drawArc(
      rect,
      -math.pi / 2,
      2 * math.pi * fraction,
      false,
      paint
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color.lerp(color, Colors.white, dark ? 0.08 : 0.2)!, color],
        ).createShader(Offset.zero & size),
    );
  }

  @override
  bool shouldRepaint(_HeroRingPainter old) => old.fraction != fraction || old.color != color || old.track != track || old.dark != dark;
}
