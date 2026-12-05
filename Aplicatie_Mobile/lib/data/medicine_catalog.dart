import 'medications.dart';
import 'prescription_parser.dart';

/// Validates the complete GTIN, including its check digit. The canonical key is GTIN-14.
String? medicineGtin(String raw) {
  var value = raw.trim();
  if (value.length > 4096) return null;
  value = value.replaceFirst(RegExp(r'^\](?:d2|Q3|C1)'), '');
  final uri = Uri.tryParse(value);
  if (uri != null && (uri.scheme == 'https' || uri.scheme == 'http')) {
    final parts = uri.pathSegments;
    for (var i = 0; i + 1 < parts.length; i++) {
      if (parts[i] == '01') return _validGtin(parts[i + 1]);
    }
    return null; // Never follow a QR link or guess a code from an arbitrary URL.
  }
  final human = RegExp(r'^\(01\)(\d{14})(?:\(|\s|$)').firstMatch(value);
  if (human != null) return _validGtin(human.group(1)!);
  if (RegExp(r'^01\d{14}').hasMatch(value)) return _validGtin(value.substring(2, 16));
  return _validGtin(value);
}

String? _validGtin(String value) {
  if (!RegExp(r'^(?:\d{8}|\d{12}|\d{13}|\d{14})$').hasMatch(value) || RegExp(r'^0+$').hasMatch(value)) return null;
  final digits = value.split('').map(int.parse).toList();
  var sum = 0;
  var weight = 3;
  for (var i = digits.length - 2; i >= 0; i--) {
    sum += digits[i] * weight;
    weight = weight == 3 ? 1 : 3;
  }
  if ((10 - sum % 10) % 10 != digits.last) return null;
  return value.padLeft(14, '0');
}

class MedicineIdentity {
  const MedicineIdentity({
    required this.ean,
    required this.name,
    required this.strength,
    required this.maker,
    required this.units,
    required this.sourceUrl,
    this.form = MedForm.tablet,
    this.cim,
  });
  final String ean, name, strength, maker, sourceUrl;
  final String? cim;
  final int units;
  final MedForm form;
  String get gtin => ean.padLeft(14, '0');
  String get label => '$name $strength';

  /// A package identifies a product, never the patient's dose, schedule or remaining stock.
  ParsedMed toParsedMed() => ParsedMed(
    name: name,
    strength: strength,
    form: form,
    dose: 0,
    times: const [],
    uncertain: {'name', 'dose', 'times', 'stock'},
    suggestedNote: '$label · $maker',
    source:
        'Identificare după cod; verifică denumirea pe cutie.\n$label · $maker · ambalaj $units ${form.plural}.\nSursă: Dr.Max România, verificată la 05.12.2026.\n$sourceUrl',
  );
}

/// A deliberately small, factual, offline catalogue. No photos, leaflets or dosing advice.
/// Source coverage and reuse notices: docs/SCAN_RECOGNITION.md.
abstract final class MedicineCatalog {
  static const verifiedAt = '2026-12-05';
  static const entries = <MedicineIdentity>[
    MedicineIdentity(
      ean: '7613326029247',
      name: 'Madopar',
      strength: '200 mg/50 mg',
      maker: 'Roche',
      units: 30,
      cim: 'W58811002',
      sourceUrl: 'https://www.drmax.ro/madopar-200-mg-50-mg-30-comprimate-roche',
    ),
    MedicineIdentity(
      ean: '5690528192650',
      name: 'Ropinirol KRKA',
      strength: '2 mg',
      maker: 'KRKA',
      units: 28,
      sourceUrl: 'https://www.drmax.ro/ropinirol-2mg-ct-28cpr-cu-elib-prel',
    ),
    MedicineIdentity(
      ean: '8595112672914',
      name: 'Glepark',
      strength: '0,18 mg',
      maker: 'Glenmark',
      units: 30,
      sourceUrl: 'https://www.drmax.ro/glepark-0-18mg-30-comprimate-glenmark',
    ),
    MedicineIdentity(
      ean: '5690528529029',
      name: 'Azilect',
      strength: '1 mg',
      maker: 'Teva',
      units: 30,
      sourceUrl: 'https://www.drmax.ro/azilect-1mg-ct-30cpr-teva-pharma',
    ),
    MedicineIdentity(
      ean: '8594739716858',
      name: 'Pramipexol Zentiva',
      strength: '0,7 mg',
      maker: 'Zentiva',
      units: 30,
      sourceUrl: 'https://www.drmax.ro/pramipexol-0-7-mg-ct-30-cpr-film-zentiva',
    ),
    MedicineIdentity(
      ean: '5053058001395',
      name: 'Levodopa/Carbidopa/Entacapona Teva',
      strength: '150 mg/37,5 mg/200 mg',
      maker: 'Teva',
      units: 100,
      sourceUrl: 'https://www.drmax.ro/levodopa-carbidopa-entacapona-150-37-5-200mg-ct-100cpr',
    ),
    MedicineIdentity(
      ean: '5944702204470',
      name: 'Paracetamol Terapia',
      strength: '500 mg',
      maker: 'Terapia',
      units: 20,
      sourceUrl: 'https://www.drmax.ro/paracetamol-500-mg-20-comprimate-terapia',
    ),
    MedicineIdentity(
      ean: '8595566460372',
      name: 'Ibuprofen Dr.Max',
      strength: '400 mg',
      maker: 'Dr.Max',
      units: 10,
      form: MedForm.capsule,
      sourceUrl: 'https://www.drmax.ro/dr-max-ibuprofen-400mg-10-capsule-moi',
    ),
  ];

  static MedicineIdentity? byCode(String raw) {
    final gtin = medicineGtin(raw);
    if (gtin == null) return null;
    for (final entry in entries) {
      if (entry.gtin == gtin) return entry;
    }
    return null;
  }

  static MedicineIdentity? byCim(String raw) {
    for (final entry in entries) {
      if (entry.cim != null && entry.cim == raw.trim().toUpperCase()) return entry;
    }
    return null;
  }
}
