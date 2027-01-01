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
        child: RingCenter(size: size, icon: icon, color: color, value: value, caption: caption),
      ),
    ),
  );
}

/// Mijlocul unui inel mare: iconița, cifra și ce înseamnă ea. Cresc odată cu inelul, nu cu textul din telefon; altfel ar
/// trece peste el.
class RingCenter extends StatelessWidget {
  const RingCenter({super.key, required this.size, required this.value, required this.color, this.icon, this.caption});

  final double size;
  final String value;
  final String? caption;
  final IconData? icon;
  final Color color;

  @override
  Widget build(BuildContext context) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) Icon(icon, size: size * 0.13, fill: 1, color: color),
        ConstrainedBox(
          constraints: BoxConstraints(maxWidth: size * 0.62),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              textDirection: TextDirection.ltr, // numerele se citesc la fel în orice limbă
              textScaler: TextScaler.noScaling,
              style: AppText.display(size * 0.31, height: 1.05).copyWith(letterSpacing: -1.5, fontFeatures: tabular),
            ),
          ),
        ),
        if (caption != null)
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: size * 0.54),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                caption!,
                textScaler: TextScaler.noScaling,
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500, color: AppColors.textMuted),
              ),
            ),
          ),
      ],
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
    final stroke = size.width * 0.125;
    final center = size.center(Offset.zero);
    final radius = (size.width - stroke) / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = stroke;
    canvas.drawArc(rect, 0, 2 * math.pi, false, paint..color = track);
    if (fraction <= 0) return;
    // Culoarea se deschide spre capătul care înaintează; el are o umbră mică pe drumul din fața lui.
    final sweep = 2 * math.pi * fraction, cap = stroke / 2 / radius;
    final start = Color.lerp(color, Colors.black, 0.05)!, end = Color.lerp(color, Colors.white, dark ? 0.14 : 0.24)!;
    final at = center + Offset.fromDirection(sweep - math.pi / 2, radius);
    canvas.save();
    canvas.clipPath(
      Path()
        ..fillType = PathFillType.evenOdd
        ..addOval(Rect.fromCircle(center: center, radius: radius + stroke / 2))
        ..addOval(Rect.fromCircle(center: center, radius: radius - stroke / 2)),
    );
    canvas.drawCircle(
      at + Offset.fromDirection(sweep, stroke * 0.14),
      stroke * 0.5,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.26)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, stroke * 0.16),
    );
    canvas.restore();
    canvas.drawArc(
      rect,
      -math.pi / 2,
      sweep,
      false,
      paint
        ..shader = SweepGradient(
          colors: [start, end],
          stops: [cap / (2 * math.pi), math.min((cap + sweep) / (2 * math.pi), 1)],
          transform: GradientRotation(-math.pi / 2 - cap),
        ).createShader(rect),
    );
    // Aproape plin, capătul trece peste începutul degradeului și i-ar lua culoarea.
    if (fraction > 0.9) canvas.drawCircle(at, stroke / 2, Paint()..color = end);
  }

  @override
  bool shouldRepaint(_HeroRingPainter old) => old.fraction != fraction || old.color != color || old.track != track || old.dark != dark;
}
