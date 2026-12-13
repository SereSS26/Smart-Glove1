import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// Pe iPad, fereastra de partajare trebuie ancorată de un punct de pe ecran, altfel nu se deschide.
/// Folosim mijlocul ecranului; pe telefoane (iPhone, Android) valoarea e ignorată.
Rect shareOrigin() {
  final views = WidgetsBinding.instance.platformDispatcher.views;
  if (views.isEmpty) return const Rect.fromLTWH(0, 0, 1, 1);
  final v = views.first;
  final size = v.physicalSize / v.devicePixelRatio;
  return Rect.fromCenter(center: Offset(size.width / 2, size.height / 2), width: 1, height: 1);
}

/// Un fișier de trimis prin meniul de partajare. Pe telefon se scrie în folderul temporar `exports/`;
/// în browser (unde nu există fișiere locale) rămâne în memorie.
Future<XFile> shareFile(String name, Uint8List bytes, String mimeType) async {
  if (kIsWeb) return XFile.fromData(bytes, name: name, mimeType: mimeType);
  final dir = Directory(p.join((await getTemporaryDirectory()).path, 'exports'));
  if (!await dir.exists()) await dir.create(recursive: true);
  final f = File(p.join(dir.path, name));
  await f.writeAsBytes(bytes);
  return XFile(f.path, mimeType: mimeType);
}

/// Șterge rapoartele PDF/CSV temporare din cache (apelat la deconectare pentru confidențialitate).
Future<void> cleanTempExports() async {
  if (kIsWeb) return;
  try {
    final dir = Directory(p.join((await getTemporaryDirectory()).path, 'exports'));
    if (await dir.exists()) {
      await dir.delete(recursive: true);
    }
  } catch (_) {}
}
