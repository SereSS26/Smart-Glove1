/// Fișiere CSV care se deschid corect în Excel în română: separator „;”, virgulă zecimală, UTF-8.
abstract final class Csv {
  static String build(List<List<Object?>> rows) => [for (final row in rows) row.map(cell).join(';')].join('\n');

  /// Textul care începe cu `=`, `+`, `-` sau `@` ar fi rulat ca formulă de Excel, deci primește un apostrof.
  /// Numerele aplicației rămân numere.
  static String cell(Object? value) {
    if (value == null) return '';
    if (value is int) return '$value';
    if (value is double) return value.toStringAsFixed(2).replaceAll('.', ',');
    var text = '$value';
    if (text.isNotEmpty && '=+-@\t\r'.contains(text[0])) text = "'$text";
    return text.contains(RegExp('[;"\n\r]')) ? '"${text.replaceAll('"', '""')}"' : text;
  }
}
