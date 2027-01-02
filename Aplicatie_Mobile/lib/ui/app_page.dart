import 'dart:math' as math;

import 'package:flutter/cupertino.dart' show CupertinoSliverRefreshControl;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';

import '../core/responsive.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import 'glass.dart';

/// O pagină care se derulează: titlul mare urcă odată cu conținutul, iar sus rămân butonul înapoi și titlul mic, pe sticlă.
/// Conținutul stă la mijloc, cel mult [maxWidth], dar derularea merge pe toată lățimea ecranului.
class AppPage extends StatefulWidget {
  const AppPage({
    super.key,
    required this.title,
    required this.children,
    this.subtitle,
    this.trailing,
    this.showBack = true,
    this.onBack,
    this.maxWidth = 720,
    this.bottom = 24,
    this.onRefresh,
    this.controller,
    this.keyboardDismissBehavior = ScrollViewKeyboardDismissBehavior.manual,
  });

  final String title;
  final String? subtitle;

  /// Ce stă sus, în dreapta: pe rândul butonului înapoi, deasupra titlului mare. Rămâne pe loc la derulare.
  final Widget? trailing;

  /// Fără butonul înapoi: filele și detaliul din dreapta, pe tabletă.
  final bool showBack;
  final VoidCallback? onBack;
  final List<Widget> children;
  final double maxWidth;
  final double bottom;
  final RefreshCallback? onRefresh;
  final ScrollController? controller;
  final ScrollViewKeyboardDismissBehavior keyboardDismissBehavior;

  @override
  State<AppPage> createState() => _AppPageState();
}

class _AppPageState extends State<AppPage> {
  /// Cât s-a derulat și dacă titlul mare a trecut cu totul pe sub bară.
  final _scrolled = ValueNotifier<(double, bool)>((0, false));
  double _titleHeight = 40;

  @override
  void dispose() {
    _scrolled.dispose();
    super.dispose();
  }

  /// Sus e un rând cu butoane; altfel, pagina începe direct cu titlul.
  bool get _toolbar => widget.showBack || widget.trailing != null;

  bool _track(ScrollMetrics metrics, int depth) {
    if (depth != 0 || metrics.axis != Axis.vertical) return false;
    final now = (metrics.pixels, metrics.pixels > _titleHeight - (_toolbar ? 4 : 26));
    final scheduler = SchedulerBinding.instance;
    if (scheduler.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      // Lista s-a corectat singură în timpul așezării: bara se redesenează la cadrul următor.
      scheduler.addPostFrameCallback((_) => mounted ? _scrolled.value = now : null);
    } else {
      _scrolled.value = now;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final safe = MediaQuery.paddingOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final side = AppBreakpoints.page(constraints.maxWidth, maxWidth: widget.maxWidth).left;
        final left = math.max(side, safe.left + 12), right = math.max(side, safe.right + 12);
        final title = _Measured(
          onHeight: (height) => _titleHeight = height,
          child: PageTitle(widget.title, subtitle: widget.subtitle),
        );
        return PageMargin(
          value: math.min(left, right),
          child: NotificationListener<ScrollMetricsNotification>(
            onNotification: (n) => _track(n.metrics, n.depth),
            child: NotificationListener<ScrollNotification>(
              onNotification: (n) => _track(n.metrics, n.depth),
              child: CustomScrollView(
                controller: widget.controller,
                keyboardDismissBehavior: widget.keyboardDismissBehavior,
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  if (widget.onRefresh case final refresh?) PullToRefresh(onRefresh: refresh, top: safe.top + 8),
                  ValueListenableBuilder(
                    valueListenable: _scrolled,
                    builder: (context, scrolled, _) => _PinnedOverlay(
                      covers: _toolbar || scrolled.$2,
                      child: _TopBar(
                        title: widget.title,
                        offset: scrolled.$1,
                        passed: scrolled.$2,
                        showBack: widget.showBack,
                        onBack: widget.onBack,
                        trailing: widget.trailing,
                        margin: math.min(left, 28) - 4,
                      ),
                    ),
                  ),
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(left, safe.top + (_toolbar ? 64 : 14), right, safe.bottom + widget.bottom),
                    sliver: SliverList.list(children: [title, const SizedBox(height: 14), ...widget.children]),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Trasă în jos de sus, pagina se reîncarcă; rotița apare în locul descoperit, sub bara telefonului.
class PullToRefresh extends StatelessWidget {
  const PullToRefresh({super.key, required this.onRefresh, this.top = 0});

  final RefreshCallback onRefresh;
  final double top;

  @override
  Widget build(BuildContext context) => CupertinoSliverRefreshControl(
    onRefresh: onRefresh,
    refreshIndicatorExtent: 56,
    builder: (context, mode, pulled, trigger, extent) => Padding(
      padding: EdgeInsets.only(top: top),
      child: OverflowBox(
        alignment: Alignment.topCenter,
        maxHeight: extent,
        child: CupertinoSliverRefreshControl.buildRefreshIndicator(context, mode, pulled, trigger, extent),
      ),
    ),
  );
}

/// Butonul cel mai important al ecranului, mereu la vedere: stă jos, iar pagina se pierde treptat pe sub el.
/// Se pune în `Scaffold.bottomNavigationBar`, cu `extendBody: true`; așa lista își lasă singură loc până deasupra lui.
class BottomAction extends StatelessWidget {
  const BottomAction({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final safe = MediaQuery.paddingOf(context);
    final side = AppBreakpoints.page(MediaQuery.sizeOf(context).width).left;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: const [0, 0.4],
          colors: [AppColors.background.withValues(alpha: 0), AppColors.background],
        ),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(math.max(side, safe.left + 12), 28, math.max(side, safe.right + 12), math.max(safe.bottom, 16)),
        child: child,
      ),
    );
  }
}

/// Bara de sus. Până la derulare se vede doar butonul înapoi, direct pe fond.
class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.title,
    required this.offset,
    required this.passed,
    required this.showBack,
    required this.margin,
    this.onBack,
    this.trailing,
  });

  final String title;
  final double offset, margin;
  final bool passed, showBack;
  final VoidCallback? onBack;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    // Fără rândul cu butoane, bara apare abia când trece titlul: altfel l-ar acoperi pe jumătate.
    final toolbar = showBack || trailing != null;
    final strength = toolbar ? (offset / 14).clamp(0.0, 1.0) : (passed ? 1.0 : 0.0);
    return DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: AppColors.border.withValues(alpha: strength), width: 0.5),
        ),
      ),
      child: Glass(
        floating: false,
        strength: strength,
        child: Padding(
          padding: EdgeInsets.fromLTRB(margin, top, margin, 0),
          child: SizedBox(
            height: toolbar ? 60 : 48,
            child: NavigationToolbar(
              leading: showBack ? Center(widthFactor: 1, child: RoundBackButton(onBack: onBack)) : null,
              middle: ExcludeSemantics(
                child: AnimatedOpacity(
                  opacity: passed ? 1 : 0,
                  duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 160),
                  child: MediaQuery.withClampedTextScaling(
                    maxScaleFactor: 1.3,
                    // Scris doar când se vede: altfel titlul ar fi de două ori pe ecran.
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        passed ? title : '',
                        style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: AppColors.text),
                      ),
                    ),
                  ),
                ),
              ),
              trailing: trailing,
            ),
          ),
        ),
      ),
    );
  }
}

/// Spune ce înălțime are [child], la fiecare așezare.
class _Measured extends SingleChildRenderObjectWidget {
  const _Measured({required this.onHeight, required Widget super.child});

  final ValueChanged<double> onHeight;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderMeasured(onHeight);
}

class _RenderMeasured extends RenderProxyBox {
  _RenderMeasured(this.onHeight);

  final ValueChanged<double> onHeight;

  @override
  void performLayout() {
    super.performLayout();
    onHeight(size.height);
  }
}

/// Rămâne sus, peste conținut, fără să-i ia din loc. Derularea știe de ea: ce e adus în vedere (un câmp în care se scrie,
/// un buton la care ajunge cititorul de ecran) se oprește sub bară, nu în spatele ei.
class _PinnedOverlay extends SingleChildRenderObjectWidget {
  const _PinnedOverlay({required this.covers, required Widget super.child});

  /// Cât bara încă nu se vede, nu acoperă nimic: butoanele de lângă titlu rămân întregi și pentru cititorul de ecran.
  final bool covers;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderPinnedOverlay(covers);

  @override
  void updateRenderObject(BuildContext context, _RenderPinnedOverlay renderObject) => renderObject.covers = covers;
}

class _RenderPinnedOverlay extends RenderSliverSingleBoxAdapter {
  _RenderPinnedOverlay(this._covers);

  bool _covers;
  set covers(bool value) {
    if (value == _covers) return;
    _covers = value;
    markNeedsLayout();
  }

  @override
  double childMainAxisPosition(RenderBox child) => 0;

  @override
  void performLayout() {
    child!.layout(constraints.asBoxConstraints(), parentUsesSize: true);
    final height = child!.size.height;
    final shown = _covers ? math.min(height, constraints.remainingPaintExtent) : 0.0;
    geometry = SliverGeometry(
      paintOrigin: constraints.overlap,
      paintExtent: shown,
      layoutExtent: 0,
      maxPaintExtent: height,
      maxScrollObstructionExtent: height,
      hitTestExtent: shown,
      hasVisualOverflow: true,
    );
  }
}
