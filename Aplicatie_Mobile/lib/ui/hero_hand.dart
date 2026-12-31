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
  });

  /// Null = nu vin date: mâna rămâne gri, cu o liniuță în palmă.
  final int? index;
  final int threshold;
  final List<int?> fingers;
  final double height;

  /// Cititorul de ecran spune și cât sunt îndoite degetele; altfel, cifrele lor sunt scrise în altă parte a paginii.
  final bool describeFingers;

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
            tween: ColorTween(end: v == null ? AppColors.track : Severity.fromIndex(v).dot),
            duration: duration,
            builder: (context, color, _) => CustomPaint(
              painter: _HeroPainter(
                color: color!,
                bend: [for (var i = 0; i < 2; i++) i < fingers.length ? fingers[i] : null],
                fill: [fingerColor(0), fingerColor(1)],
                track: Color.lerp(AppColors.track, AppColors.borderStrong, 0.5)!,
                page: AppColors.background,
                dark: AppColors.isDark,
                empty: v == null,
              ),
              child: Stack(
                children: [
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
            style: TextStyle(fontSize: 62, height: 1, letterSpacing: -2, fontWeight: FontWeight.w800, fontFeatures: tabular, color: ink),
          ),
          Text(
            tr('din 100'),
            textScaler: TextScaler.noScaling,
            style: TextStyle(fontSize: 16, height: 1.1, fontWeight: FontWeight.w700, color: ink),
          ),
        ],
      ),
    );
  }
}

class _HeroPainter extends CustomPainter {
  _HeroPainter({
    required this.color,
    required this.bend,
    required this.fill,
    required this.track,
    required this.page,
    required this.dark,
    required this.empty,
  });

  final Color color;
  final List<int?> bend;
  final List<Color> fill;
  final Color track, page;
  final bool dark, empty;

  static const _palm = Rect.fromLTRB(56, 90, 188, 206);
  static final _palmShape = RSuperellipse.fromRectAndCorners(
    _palm,
    topLeft: const Radius.circular(40),
    topRight: const Radius.circular(40),
    bottomLeft: const Radius.circular(64),
    bottomRight: const Radius.circular(64),
  );

  /// Mijlociul, inelarul și degetul mic: nu sunt măsurate, deci au culoarea palmei, mai deschisă.
  static const _others = [Rect.fromLTRB(91, 3, 120, 140), Rect.fromLTRB(126, 17, 155, 140), Rect.fromLTRB(161, 48, 187, 140)];
  static const _indexFinger = Rect.fromLTRB(56, 23, 85, 140);

  // Degetul mare e desenat drept, apoi rotit în jurul bazei lui.
  static const _thumb = Rect.fromLTRB(-15.5, -94, 15.5, 12);
  static const _thumbBase = Offset(76, 170);
  static const _thumbTurn = -46 * math.pi / 180;

  static RRect _capsule(Rect r) => RRect.fromRectAndRadius(r, Radius.circular(r.width / 2));

  static Paint _down(Rect r, Color top, Color bottom) =>
      Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [top, bottom]).createShader(r);

  /// Un deget măsurat: se umple dinspre palmă spre vârf. [hidden] = cât din el stă sub palmă.
  void _measured(Canvas canvas, Rect r, int i, double hidden) {
    final shape = _capsule(r);
    canvas.drawRRect(shape, Paint()..color = track);
    final value = bend[i];
    if (value == null || value <= 0) return;
    final level = r.bottom - hidden - (r.height - hidden) * value.clamp(0, 100) / 100;
    final part = Rect.fromLTRB(r.left, level, r.right, r.bottom);
    canvas.drawRRect(_capsule(part), _down(part, Color.lerp(fill[i], Colors.white, 0.22)!, fill[i]));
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
              color.withValues(alpha: dark ? 0.26 : 0.22),
              color.withValues(alpha: 0),
            ],
          ).createShader(glow),
      );
    }
    final (tip, root) = empty
        ? (track, track)
        : dark
        ? (Color.lerp(color, Colors.black, 0.42)!, Color.lerp(color, Colors.black, 0.6)!)
        : (Color.lerp(color, Colors.white, 0.68)!, Color.lerp(color, Colors.white, 0.46)!);
    for (final r in _others) {
      canvas.drawRRect(_capsule(r), _down(r, tip, root));
    }
    _measured(canvas, _indexFinger, 1, 50);
    canvas.save();
    canvas.translate(_thumbBase.dx, _thumbBase.dy);
    canvas.rotate(_thumbTurn);
    _measured(canvas, _thumb, 0, 36);
    canvas.restore();
    // O linie subțire desprinde palma de degete.
    canvas.drawRSuperellipse(
      _palmShape,
      Paint()
        ..color = empty ? page : Color.lerp(page, color, dark ? 0.2 : 0.16)!
        ..style = PaintingStyle.stroke
        ..strokeWidth = 7,
    );
    // Lumină sus, umbră jos: ca un obiect moale, nu ca o pată de culoare.
    canvas.drawRSuperellipse(
      _palmShape,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.1, -0.3),
          radius: 0.9,
          colors: [Color.lerp(color, Colors.white, empty ? 0 : 0.3)!, color, Color.lerp(color, Colors.black, empty ? 0 : 0.08)!],
          stops: const [0, 0.62, 1],
        ).createShader(_palm),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_HeroPainter old) =>
      old.color != color ||
      old.bend[0] != bend[0] ||
      old.bend[1] != bend[1] ||
      old.fill[0] != fill[0] ||
      old.track != track ||
      old.dark != dark ||
      old.empty != empty;
}
