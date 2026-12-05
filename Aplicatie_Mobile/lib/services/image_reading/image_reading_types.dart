/// Rezultatul unui model OCR real; confidence este 0–100 când platforma îl oferă.
class ImageTextResult {
  const ImageTextResult(this.text, {this.confidence});
  final String text;
  final double? confidence;

  bool get unclear => text.replaceAll(RegExp(r'[^A-Za-zĂÂÎȘȚăâîșț]'), '').length < 3 || (confidence != null && confidence! < 55);
}
