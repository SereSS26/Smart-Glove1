import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../l10n/messages.dart';

/// Culoarea fiecărui deget, aceeași pe mână, în listă și pe grafic: mare turcoaz, arătător albastru.
Color fingerColor(int i) => i.isEven ? AppColors.healthTeal : AppColors.accent;

/// Mâna mare din mijlocul ecranului: indicele de tremor stă în palmă, iar degetul mare și arătătorul se umplu cât sunt
/// îndoite. Culoarea palmei spune cât de puternic e tremorul; același lucru îl spun și cuvintele de sub ea.
class HeroHand extends StatelessWidget {
  const HeroHand({
    super.key,
    required this.index,
    required this.threshold,
    required this.fingers,
    required this.height,
    this.describeFingers = false,
    this.number = true,
  });

  /// Null = nu vin date: mâna rămâne gri, cu o liniuță în palmă.
  final int? index;
  final int threshold;
  final List<int?> fingers;
  final double height;

  /// Cititorul de ecran spune și cât sunt îndoite degetele; altfel, cifrele lor sunt scrise în altă parte a paginii.
  final bool describeFingers;

  /// Cifra din palmă; lipsește de pe desenul mic, unde e scrisă alături.
  final bool number;

  static const _grid = Size(210, 208);
  static const _palmCenter = Offset(122, 148);

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    final v = index;
    final unit = height / _grid.height;
    final duration = MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 280);
    return Semantics(
      label: [
        v == null ? tr('Indice de tremor: fără date') : tr('Indice de tremor {0} din 100; pragul tău este {1}', [v, threshold]),
        if (describeFingers && fingers.any((f) => f != null))
          tr('Mâna: {0}', [
            [
              for (final (i, name) in [tr('degetul mare'), tr('arătătorul')].indexed)
                '$name ${i < fingers.length && fingers[i] != null ? tr('{0} la sută', [fingers[i]]) : tr('necalibrat')}',
            ].join(', '),
          ]),
      ].join('. '),
      excludeSemantics: true,
      child: SizedBox(
        height: height,
        width: height * _grid.width / _grid.height,
        // Cifra se rostogolește spre valoarea nouă, iar culoarea trece lin de la o treaptă la alta.
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: (v ?? 0).toDouble()),
          duration: duration,
          curve: Curves.easeOutCubic,
          builder: (context, shown, _) => TweenAnimationBuilder<Color?>(
            tween: ColorTween(end: v == null ? AppColors.borderStrong : Severity.fromIndex(v).dot),
            duration: duration,
            builder: (context, color, _) => CustomPaint(
              painter: _HeroPainter(
                color: color!,
                bend: [for (var i = 0; i < 2; i++) i < fingers.length ? fingers[i] : null],
                page: AppColors.background,
                dark: AppColors.isDark,
                empty: v == null,
              ),
              child: Stack(
                children: [
                  if (number)
                    Positioned.fromRect(
                      rect: Rect.fromCenter(center: _palmCenter * unit, width: 106 * unit, height: 78 * unit),
                      child: _number(tr, v == null ? null : shown.round()),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _number(MessageLookup tr, int? shown) {
    // Pe verde, portocaliu și roșu aprins, cifrele negre se citesc cel mai bine, pe ambele teme.
    final ink = index == null ? AppColors.textMuted : const Color(0xFF111113);
    return FittedBox(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            shown == null ? '–' : '$shown',
            textScaler: TextScaler.noScaling,
            style: TextStyle(fontSize: 62, height: 1, letterSpacing: -2, fontWeight: FontWeight.w600, fontFeatures: tabular, color: ink),
          ),
          Text(
            tr('din 100'),
            textScaler: TextScaler.noScaling,
            style: TextStyle(fontSize: 16, height: 1.1, fontWeight: FontWeight.w600, color: ink),
          ),
        ],
      ),
    );
  }
}

/// Mâna, ca un singur obiect moale: lumină în palmă, umbră spre margini. Degetul mare și arătătorul se umplu cât sunt
/// îndoite; mijlociul, inelarul și degetul mic nu sunt măsurate, deci rămân la fel.
class _HeroPainter extends CustomPainter {
  _HeroPainter({required this.color, required this.bend, required this.page, required this.dark, required this.empty});

  final Color color;
  final List<int?> bend;
  final Color page;
  final bool dark, empty;

  static const _index = Rect.fromLTRB(56, 23, 85.5, 120);
  static const _others = [Rect.fromLTRB(90.5, 3, 120, 120), Rect.fromLTRB(125, 15, 154.5, 120), Rect.fromLTRB(159.5, 46, 188, 120)];

  // Degetul mare e desenat drept, apoi rotit în jurul bazei lui.
  static const _thumb = Rect.fromLTRB(-15.5, -94, 15.5, 12);
  static const _thumbBase = Offset(76, 170);
  static const _thumbTurn = -46 * math.pi / 180;

  static Path _capsule(Rect r) => Path()..addRRect(RRect.fromRectAndRadius(r, Radius.circular(r.width / 2)));

  static final _thumbPath = _capsule(_thumb)
      .transform((Matrix4.translationValues(_thumbBase.dx, _thumbBase.dy, 0)..rotateZ(_thumbTurn)).storage);

  static final _hand = () {
    // Palma: muchia din dreapta coboară din degetul mic, iar jos se rotunjește până la baza degetului mare.
    var hand = Path()
      ..moveTo(56, 88)
      ..lineTo(188, 88)
      ..lineTo(188, 128)
      ..cubicTo(188, 176, 162, 206, 124, 206)
      ..cubicTo(100, 206, 88, 203, 75, 190.5)
      ..lineTo(50, 166.4)
      ..lineTo(56, 130)
      ..close();
    Path add(Path part) => Path.combine(PathOperation.union, hand, part);
    for (final finger in [_index, ..._others]) {
      hand = add(_capsule(finger));
    }
    // Între două degete, adâncitura e rotunjită jos, ca la o mână adevărată.
    for (final (left, right) in [(85.5, 90.5), (120.0, 125.0), (154.5, 159.5)]) {
      hand = add(Path()..addRect(Rect.fromLTRB(left - 1, 84, right + 1, 120)));
      hand = Path.combine(PathOperation.difference, hand, _capsule(Rect.fromLTRB(left, 40, right, 94)));
    }
    hand = add(_thumbPath);
    // Pielea dintre degetul mare și arătător, în loc de un colț ascuțit.
    return add(
      Path()
        ..moveTo(57, 106)
        ..lineTo(57, 131)
        ..lineTo(38, 113)
        ..quadraticBezierTo(55, 129, 57, 106)
        ..close(),
    );
  }();

  /// Partea goală a unui deget măsurat, deschisă la culoare. [hidden] = cât din deget intră în palmă.
  void _unfilled(Canvas canvas, Rect r, int i, double hidden) {
    final value = (bend[i] ?? 0).clamp(0, 100) / 100;
    final level = r.top + (r.height - hidden) * (1 - value);
    final full = _capsule(Rect.fromLTRB(r.left - 1, level, r.right + 1, r.bottom + r.width));
    canvas.drawPath(
      Path.combine(PathOperation.difference, _capsule(r), full),
      Paint()..color = Color.lerp(page, color, dark ? 0.34 : 0.3)!.withValues(alpha: 0.82),
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / HeroHand._grid.width, size.height / HeroHand._grid.height);
    if (!empty) {
      // O lumină foarte slabă în jurul mâinii, în culoarea ei.
      const glow = Rect.fromLTRB(-40, -20, 270, 260);
      canvas.drawOval(
        glow,
        Paint()
          ..shader = RadialGradient(
            colors: [
              color.withValues(alpha: dark ? 0.26 : 0.2),
              color.withValues(alpha: 0),
            ],
          ).createShader(glow),
      );
    }
    canvas.drawPath(
      _hand,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(0.18, 0.3),
          radius: 0.78,
          colors: [Color.lerp(color, Colors.white, empty ? 0 : 0.26)!, color, Color.lerp(color, Colors.black, empty ? 0 : 0.05)!],
          stops: const [0, 0.62, 1],
        ).createShader(Offset.zero & HeroHand._grid),
    );
    canvas.save();
    canvas.clipPath(_hand);
    if (!empty && bend.any((b) => b != null)) {
      _unfilled(canvas, _index, 1, 34);
      canvas.save();
      canvas.translate(_thumbBase.dx, _thumbBase.dy);
      canvas.rotate(_thumbTurn);
      _unfilled(canvas, _thumb, 0, 40);
      canvas.restore();
    }
    // Umbra de pe margine: mâna pare rotunjită, nu decupată.
    canvas.drawPath(
      _hand,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 11
        ..color = Color.lerp(color, Colors.black, dark ? 0.5 : 0.3)!.withValues(alpha: empty ? 0.12 : 0.34)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
    );
    canvas.restore();
    canvas.restore();
  }

  @override
  bool shouldRepaint(_HeroPainter old) =>
      old.color != color || old.bend[0] != bend[0] || old.bend[1] != bend[1] || old.page != page || old.dark != dark || old.empty != empty;
}
