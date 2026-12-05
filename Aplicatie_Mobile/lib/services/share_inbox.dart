import 'dart:async';

import 'package:flutter/services.dart';

export 'image_reading/image_reading.dart' show readTextFromImage;

/// Ce a fost trimis către aplicație din altă aplicație: text sau poza unei rețete.
class SharedItem {
  const SharedItem({this.text, this.imagePath});
  final String? text;
  final String? imagePath;

  static SharedItem? fromMap(Object? m) {
    if (m is! Map) return null;
    final text = m['text'] as String?;
    final image = m['image'] as String?;
    if ((text == null || text.trim().isEmpty) && image == null) return null;
    return SharedItem(text: text, imagePath: image);
  }
}

/// „Trimite către Mănușa”: primește ce vine din `MainActivity` pe canalul `ro.manusa/share`.
class ShareInbox {
  ShareInbox() {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'shared') {
        final item = SharedItem.fromMap(call.arguments);
        if (item != null) {
          if (_items.hasListener) {
            _items.add(item);
          } else {
            _pending.add(item);
          }
        }
      }
    });
  }

  static const _channel = MethodChannel('ro.manusa/share');
  final _items = StreamController<SharedItem>.broadcast();
  final _pending = <SharedItem>[];

  /// Ce sosește cât timp aplicația e deschisă.
  Stream<SharedItem> get items => _items.stream;

  Future<void> releaseImage(String path) => _channel.invokeMethod<void>('releaseImage', path);

  /// Ce a deschis aplicația (o singură dată).
  Future<SharedItem?> take() async {
    if (_pending.isNotEmpty) return _pending.removeAt(0);
    try {
      return SharedItem.fromMap(await _channel.invokeMethod<Object?>('take'));
    } catch (_) {
      return null; // altă platformă sau teste
    }
  }
}
