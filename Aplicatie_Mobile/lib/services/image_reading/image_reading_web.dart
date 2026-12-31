import 'dart:convert';
import 'dart:js_interop';

import 'image_reading_types.dart';

@JS('manusaReadImageText')
external JSPromise<JSString> _readImageText(JSString path);
@JS('manusaReadImageCodes')
external JSPromise<JSString> _readImageCodes(JSString path);
@JS('manusaReleaseImage')
external void _releaseImage(JSString path);

Future<ImageTextResult> readImageText(String path) async {
  final json = jsonDecode((await _readImageText(path.toJS).toDart).toDart) as Map<String, dynamic>;
  return ImageTextResult(json['text'] as String? ?? '', confidence: (json['confidence'] as num?)?.toDouble());
}

Future<List<String>> readImageCodes(String path) async =>
    (jsonDecode((await _readImageCodes(path.toJS).toDart).toDart) as List<dynamic>).whereType<String>().toList();
Future<String> readTextFromImage(String path) async => (await readImageText(path)).text;
Future<void> discardPhoto(String path) async => _releaseImage(path.toJS);
