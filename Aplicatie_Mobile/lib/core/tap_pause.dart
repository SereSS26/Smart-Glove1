import 'dart:async';

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// O mână care tremură apasă ușor de două ori. Dacă prima atingere a schimbat ecranul, a doua ar ajunge pe ce tocmai a
/// apărut sub deget: ar mai deschide o pagină, ar închide testul sau ar răspunde la o întrebare necitită. De aceea, o
/// clipă după ce se deschide ori se închide ceva și după fiecare buton mare, atingerile nu ajung nicăieri.
class TapPause extends NavigatorObserver {
  static const length = Duration(milliseconds: 400);

  Timer? _timer;
  bool get active => _timer?.isActive ?? false;

  void start() {
    _timer?.cancel();
    _timer = Timer(length, () {});
  }

  void dispose() => _timer?.cancel();

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (previousRoute != null) start();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) => start();

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) => start();
}

/// Oprește atingerile cât ține [pause]. Cititorul de ecran nu trece pe aici: la el, apăsarea dublă e voită.
class TapPauseArea extends SingleChildRenderObjectWidget {
  const TapPauseArea({super.key, required this.pause, required Widget super.child});

  final TapPause pause;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderTapPauseArea(pause);
}

class _RenderTapPauseArea extends RenderProxyBox {
  _RenderTapPauseArea(this.pause);

  final TapPause pause;

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) => pause.active || super.hitTest(result, position: position);
}

/// Pauza de după ce s-a schimbat ce e pe ecran fără să se deschidă alt ecran: altă filă, altă pagină din Rezumat.
void pauseTaps(BuildContext context) => context.findAncestorRenderObjectOfType<_RenderTapPauseArea>()?.pause.start();

/// [action] și pauza de după ea.
VoidCallback? steady(BuildContext context, VoidCallback? action) => action == null
    ? null
    : () {
        pauseTaps(context);
        action();
      };

/// O acțiune care durează (citește datele, face un document) nu mai pornește o dată cât încă merge, oricât s-ar apăsa.
class OneAtATime {
  bool _running = false;

  Future<void> call(Future<void> Function() action) async {
    if (_running) return;
    _running = true;
    try {
      await action();
    } finally {
      _running = false;
    }
  }
}
