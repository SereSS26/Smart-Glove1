import 'package:flutter/widgets.dart';

/// Pe iPad, fereastra de partajare trebuie ancorată de un punct de pe ecran, altfel nu se deschide.
/// Folosim mijlocul ecranului; pe telefoane (iPhone, Android) valoarea e ignorată.
Rect shareOrigin() {
  final views = WidgetsBinding.instance.platformDispatcher.views;
  if (views.isEmpty) return const Rect.fromLTWH(0, 0, 1, 1);
  final v = views.first;
  final size = v.physicalSize / v.devicePixelRatio;
  return Rect.fromCenter(center: Offset(size.width / 2, size.height / 2), width: 1, height: 1);
}
