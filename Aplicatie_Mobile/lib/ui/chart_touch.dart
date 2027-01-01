import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../services/feedback.dart';

/// Un punct de pe un grafic: unde e desenat și ce scrie în eticheta lui.
class ChartPoint {
  const ChartPoint(this.at, this.value, this.detail);

  final Offset at;

  /// Valoarea, cu unitatea ei; null = nemăsurat.
  final String? value;

  /// Ora sau ziua.
  final String detail;
}

/// Face un grafic citibil cu degetul: o linie urmează degetul, iar deasupra apare valoarea exactă, cu ora sau ziua.
/// Rămâne câteva secunde după ce degetul se ridică, ca să fie timp de citit, sau până se derulează pagina.
/// Cu cititorul de ecran, valorile se parcurg una câte una, glisând în sus și în jos.
class ChartTouch extends StatefulWidget {
  const ChartTouch({
    super.key,
    required this.semanticsLabel,
    required this.points,
    required this.color,
    required this.painter,
    required this.height,
    this.bars = false,
    this.onRead,
  });

  final String semanticsLabel;

  /// Punctele, de la stânga la dreapta, pentru un grafic de mărimea dată.
  final List<ChartPoint> Function(Size size) points;
  final Color color;
  final CustomPainter painter;
  final double height;

  /// Grafic cu bare: linia coboară până la vârful barei, pe sub cifra ei.
  final bool bars;

  /// Apare sau dispare eticheta cu valoarea.
  final ValueChanged<bool>? onRead;

  @override
  State<ChartTouch> createState() => _ChartTouchState();
}

class _ChartTouchState extends State<ChartTouch> {
  static const _stays = Duration(seconds: 4);

  final _callout = OverlayPortalController();
  Timer? _hide;
  int? _selected;
  ScrollPosition? _page;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final page = Scrollable.maybeOf(context)?.position;
    if (page == _page) return;
    _page?.isScrollingNotifier.removeListener(_clear);
    _page = page?..isScrollingNotifier.addListener(_clear);
  }

  @override
  void dispose() {
    _page?.isScrollingNotifier.removeListener(_clear);
    _hide?.cancel();
    super.dispose();
  }

  void _show(int i) {
    if (i != _selected) {
      Haptics.selection();
      if (_selected == null) widget.onRead?.call(true);
      setState(() => _selected = i);
    }
    _callout.show();
    _hide?.cancel();
    _hide = Timer(_stays, _clear);
  }

  void _clear() {
    _hide?.cancel();
    if (!mounted || _selected == null) return;
    _callout.hide();
    widget.onRead?.call(false);
    setState(() => _selected = null);
  }

  void _at(double x, List<ChartPoint> points) {
    var best = 0;
    for (var i = 1; i < points.length; i++) {
      if ((points[i].at.dx - x).abs() < (points[best].at.dx - x).abs()) best = i;
    }
    _show(best);
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    height: widget.height,
    width: double.infinity,
    child: LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        final points = widget.points(size);
        final i = _selected == null || points.isEmpty ? null : math.min(_selected!, points.length - 1);
        String read(int i) => '${points[i].detail}: ${points[i].value ?? '—'}';
        final guide = i == null ? null : _GuidePainter(points[i], widget.color, widget.bars);
        final last = points.length - 1, now = i ?? last;
        return Semantics(
          label: widget.semanticsLabel,
          value: points.isEmpty ? null : read(now),
          increasedValue: points.isEmpty ? null : read(math.min(now + 1, last)),
          decreasedValue: points.isEmpty ? null : read(math.max(now - 1, 0)),
          onIncrease: points.isEmpty ? null : () => _show(math.min(now + 1, last)),
          onDecrease: points.isEmpty ? null : () => _show(math.max(now - 1, 0)),
          child: ExcludeSemantics(
            child: OverlayPortal.overlayChildLayoutBuilder(
              controller: _callout,
              overlayChildBuilder: (context, info) =>
                  i == null ? const SizedBox.shrink() : _Callout(point: points[i], color: widget.color, info: info),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: points.isEmpty ? null : (d) => _at(d.localPosition.dx, points),
                onHorizontalDragStart: points.isEmpty ? null : (d) => _at(d.localPosition.dx, points),
                onHorizontalDragUpdate: points.isEmpty ? null : (d) => _at(d.localPosition.dx, points),
                child: CustomPaint(
                  size: size,
                  painter: widget.bars ? guide : widget.painter,
                  foregroundPainter: widget.bars ? widget.painter : guide,
                ),
              ),
            ),
          ),
        );
      },
    ),
  );
}

/// Un grafic cu cifrele lui deasupra. Cât timp se citește o valoare, cifrele dispar: eticheta ei le ia locul.
class ChartWithHeader extends StatefulWidget {
  const ChartWithHeader({super.key, required this.header, required this.chart});

  final Widget header;
  final Widget Function(ValueChanged<bool> onRead) chart;

  @override
  State<ChartWithHeader> createState() => _ChartWithHeaderState();
}

class _ChartWithHeaderState extends State<ChartWithHeader> {
  bool _reading = false;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      AnimatedOpacity(
        opacity: _reading ? 0 : 1,
        alwaysIncludeSemantics: true,
        duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 160),
        child: IgnorePointer(ignoring: _reading, child: widget.header),
      ),
      widget.chart((reading) => setState(() => _reading = reading)),
    ],
  );
}

/// Linia care urmează degetul și cercul de pe valoarea aleasă.
class _GuidePainter extends CustomPainter {
  _GuidePainter(this.point, this.color, this.bars);

  final ChartPoint point;
  final Color color;
  final bool bars;

  @override
  void paint(Canvas canvas, Size size) {
    final x = point.at.dx;
    canvas.drawLine(
      Offset(x, 0),
      Offset(x, bars ? point.at.dy : size.height),
      Paint()
        ..color = AppColors.mutedDot
        ..strokeWidth = 1.2,
    );
    if (bars || point.value == null) return;
    canvas.drawCircle(point.at, 8, Paint()..color = AppColors.surface);
    canvas.drawCircle(point.at, 5.5, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_GuidePainter old) => old.point.at != point.at || old.point.value != point.value || old.color != color;
}

/// Eticheta care plutește deasupra graficului, fără să iasă din ecran.
class _Callout extends StatelessWidget {
  const _Callout({required this.point, required this.color, required this.info});

  final ChartPoint point;
  final Color color;
  final OverlayChildLayoutInfo info;

  @override
  Widget build(BuildContext context) {
    final top = MatrixUtils.transformPoint(info.childPaintTransform, Offset(point.at.dx, 0));
    return IgnorePointer(
      child: ExcludeSemantics(
        child: CustomSingleChildLayout(
          delegate: _AboveFinger(top, MediaQuery.paddingOf(context).top),
          child: MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.6,
            child: DecoratedBox(
              decoration: ShapeDecoration(color: AppColors.track, shape: smooth(14)),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 7, 14, 9),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(point.value ?? '—', style: AppText.display(26, height: 1.15).copyWith(fontFeatures: tabular)),
                    Text(point.detail, style: TextStyle(fontSize: 14.5, height: 1.25, color: AppColors.text)),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AboveFinger extends SingleChildLayoutDelegate {
  _AboveFinger(this.anchor, this.safeTop);

  final Offset anchor;
  final double safeTop;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) => constraints.loosen();

  @override
  Offset getPositionForChild(Size size, Size child) => Offset(
    (anchor.dx - child.width / 2).clamp(8, math.max(8, size.width - child.width - 8)),
    math.max(safeTop + 4, anchor.dy - child.height - 6),
  );

  @override
  bool shouldRelayout(_AboveFinger old) => old.anchor != anchor || old.safeTop != safeTop;
}
