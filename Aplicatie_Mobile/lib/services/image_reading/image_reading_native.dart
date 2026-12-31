import 'dart:io';

import 'package:flutter/services.dart';
import 'package:google_mlkit_barcode_scanning/google_mlkit_barcode_scanning.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'image_reading_types.dart';

const _iosVision = MethodChannel('ro.manusa.app/ios_vision');

Future<ImageTextResult> readImageText(String path) async {
  if (Platform.isIOS) {
    final res = await _iosVision.invokeMapMethod<String, dynamic>('recognizeText', {'path': path});
    final text = (res?['text'] as String?) ?? '';
    final conf = (res?['confidence'] as num?)?.toDouble();
    return ImageTextResult(text, confidence: conf);
  }
  final reader = TextRecognizer(script: TextRecognitionScript.latin);
  try {
    final result = await reader.processImage(InputImage.fromFilePath(path));
    final lines = [for (final block in result.blocks) ...block.lines]
      ..sort((a, b) {
        final dy = a.boundingBox.top - b.boundingBox.top;
        return dy.abs() < 12 ? a.boundingBox.left.compareTo(b.boundingBox.left) : dy.sign.toInt();
      });
    final rows = <List<TextLine>>[];
    for (final line in lines) {
      if (rows.isNotEmpty) {
        final box = rows.last.first.boundingBox;
        if (line.boundingBox.center.dy > box.top && line.boundingBox.center.dy < box.bottom) {
          rows.last.add(line);
          continue;
        }
      }
      rows.add([line]);
    }
    final text = rows
        .map((row) => (row..sort((a, b) => a.boundingBox.left.compareTo(b.boundingBox.left))).map((line) => line.text).join('  '))
        .join('\n');
    final confidence = lines.map((line) => line.confidence).whereType<double>().toList();
    return ImageTextResult(text, confidence: confidence.isEmpty ? null : 100 * confidence.reduce((a, b) => a + b) / confidence.length);
  } finally {
    await reader.close();
  }
}

/// Modelele sunt locale (Apple Vision pe iOS, Google ML Kit pe Android); nu trimitem imaginea unui server.
Future<List<String>> readImageCodes(String path) async {
  if (Platform.isIOS) {
    final res = await _iosVision.invokeListMethod<String>('detectBarcodes', {'path': path});
    return res ?? const [];
  }
  final scanner = BarcodeScanner(
    formats: [
      BarcodeFormat.qrCode,
      BarcodeFormat.dataMatrix,
      BarcodeFormat.ean13,
      BarcodeFormat.ean8,
      BarcodeFormat.upca,
      BarcodeFormat.code128,
    ],
  );
  try {
    final codes = await scanner.processImage(InputImage.fromFilePath(path));
    return codes.map((code) => code.rawValue).whereType<String>().where((s) => s.isNotEmpty).take(16).toList();
  } finally {
    await scanner.close();
  }
}

Future<String> readTextFromImage(String path) async => (await readImageText(path)).text;

/// Șterge poza făcută cu camera sau copiată din galerie de îndată ce a fost citită.
/// Atinge doar folderele temporare ale aplicației, niciodată galeria.
Future<void> discardPhoto(String path) async {
  final file = File(path);
  final temporary = [Directory.systemTemp.path, (await getTemporaryDirectory()).path];
  if (!temporary.any((dir) => p.isWithin(dir, file.path))) return;
  try {
    await file.delete();
  } on FileSystemException {
    // Deja ștearsă.
  }
}
