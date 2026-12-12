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

  /// Dicționar extins de denumiri comerciale și substanțe active (DCI) frecvente în Parkinson în România.
  /// Folosit de parserul OCR pentru a corecta litere confundate de cameră (ex. 0/O, 1/l/I) și a recunoaște
  /// cutii chiar și fără cod de bare în catalogul GTIN. Nu inventează doze, ore sau concentrații.
  static const knownParkinsonNames = <String>[
    'Madopar',
    'Nakom',
    'Sinemet',
    'Stalevo',
    'Duodopa',
    'Isicom',
    'Levodopa',
    'Carbidopa',
    'Benserazidă',
    'Entacaponă',
    'Comtan',
    'Opicaponă',
    'Ongentys',
    'Azilect',
    'Rasagilină',
    'Selegilină',
    'Jumex',
    'Safinamidă',
    'Xadago',
    'Requip',
    'Ropinirol',
    'Mirapexin',
    'Glepark',
    'Pramipexol',
    'Oprymea',
    'Sifrol',
    'Neupro',
    'Rotigotină',
    'Amantadină',
    'Viregyt',
    'PK-Merz',
    'Romparkin',
    'Trihexifenidil',
    'Biperiden',
    'Akineton',
  ];

  /// Încearcă potrivirea unui nume citit prin OCR (cu toleranță la 1 confuzie OCR, ex. Mad0par → Madopar).
  static String? matchKnownParkinsonName(String raw) {
    final cleaned = _norm(raw).replaceAll('0', 'o').replaceAll('1', 'i').replaceAll('5', 's');
    if (cleaned.length < 5) return null;
    for (final canonical in knownParkinsonNames) {
      final target = _norm(canonical);
      if (cleaned == target) return canonical;
      if ((cleaned.length - target.length).abs() <= 1 && _levenshtein(cleaned, target) <= 1) {
        return canonical;
      }
    }
    return null;
  }

  static String _norm(String s) {
    const from = 'ăâîșşțţĂÂÎȘŞȚŢ';
    const to = 'aaissttAAISSTT';
    final b = StringBuffer();
    for (final r in s.runes) {
      final c = String.fromCharCode(r);
      final i = from.indexOf(c);
      b.write(i >= 0 ? to[i] : c);
    }
    return b.toString().toLowerCase().trim();
  }

  static int _levenshtein(String a, String b) {
    if (a == b) return 0;
    final prev = List<int>.generate(b.length + 1, (i) => i);
    final curr = List<int>.filled(b.length + 1, 0);
    for (var i = 1; i <= a.length; i++) {
      curr[0] = i;
      for (var j = 1; j <= b.length; j++) {
        final cost = a[i - 1] == b[j - 1] ? 0 : 1;
        final del = prev[j] + 1;
        final ins = curr[j - 1] + 1;
        final sub = prev[j - 1] + cost;
        curr[j] = del < ins ? (del < sub ? del : sub) : (ins < sub ? ins : sub);
      }
      for (var j = 0; j <= b.length; j++) {
        prev[j] = curr[j];
      }
    }
    return prev[b.length];
  }
}
