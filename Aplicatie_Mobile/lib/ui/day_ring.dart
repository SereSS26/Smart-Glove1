import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../core/theme.dart';
import 'hero_ring.dart';

/// Inelul zilei: câte un arc pentru fiecare doză sau test, în culoarea stării lui. Se citește ca un ceas, de sus în dreapta.
/// Aceleași stări sunt scrise și în lista de sub el.
class DayRing extends StatelessWidget {
  const DayRing({super.key, required this.parts, required this.size, this.value, this.caption});

  /// Culoarea fiecărui arc; null = urmează.
  final List<Color?> parts;
  final double size;

  /// Cât s-a făcut („2/5”) și ce se numără, în mijlocul inelului mare; fără ele, o pastilă.
  final String? value, caption;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: CustomPaint(
      size: Size.square(size),
      painter: _DayPainter([for (final part in parts) part ?? AppColors.track], AppColors.isDark),
      child: SizedBox.square(
        dimension: size,
        child: value == null
            ? Icon(Symbols.pill_rounded, size: size * 0.36, fill: 1, color: AppColors.healthCyan)
            : RingCenter(size: size, icon: Symbols.pill_rounded, color: AppColors.healthCyan, value: value!, caption: caption),
      ),
    ),
  );
}

class _DayPainter extends CustomPainter {
  _DayPainter(this.colors, this.dark);

  final List<Color> colors;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    if (colors.isEmpty) return;
    final stroke = size.width * 0.15;
    final rect = Rect.fromCircle(center: size.center(Offset.zero), radius: (size.width - stroke) / 2);
    final slot = 2 * math.pi / colors.length;
    // Capetele rotunjite ies din arc cu jumătate de grosime; peste ele rămâne un spațiu cât să se vadă despărțirea.
    final cap = stroke / rect.width;
    final gap = colors.length == 1 ? 0.0 : 2 * cap + 0.09;
    for (final (i, color) in colors.indexed) {
      final sweep = math.max(slot - gap, 0.02);
      canvas.drawArc(
        rect,
        -math.pi / 2 + i * slot + gap / 2,
        sweep,
        false,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color.lerp(color, Colors.white, dark ? 0.06 : 0.16)!, color],
          ).createShader(Offset.zero & size)
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(_DayPainter old) => old.colors.length != colors.length || old.colors.indexed.any((e) => e.$2 != colors[e.$1]);
}
