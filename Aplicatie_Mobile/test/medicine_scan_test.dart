import 'package:flutter_test/flutter_test.dart';
import 'package:manusa_app/data/medicine_catalog.dart';
import 'package:manusa_app/data/medications.dart';
import 'package:manusa_app/data/prescription_parser.dart';
import 'package:manusa_app/services/image_reading/image_reading_types.dart';

void main() {
  test('catalogue GTINs have valid check digits and traced Romanian sources', () {
    expect(MedicineCatalog.entries, hasLength(8));
    for (final entry in MedicineCatalog.entries) {
      expect(medicineGtin(entry.ean), entry.gtin);
      expect(Uri.parse(entry.sourceUrl).host, 'www.drmax.ro');
      final med = entry.toParsedMed().toMedication();
      expect(med.dose, 0);
      expect(med.times, isEmpty);
      expect(med.stock, -1);
      expect(med.packSize, 0, reason: 'pack count is not remaining stock');
      expect(med.note, contains(entry.label));
      expect(med.note, contains(entry.maker));
      expect(med.note, isNot(contains('https://')));
    }
  });

  test('EAN, GS1 DataMatrix AI01 and Digital Link identify the same product', () {
    const gtin = '07613326029247';
    for (final code in [
      '7613326029247',
      gtin,
      ']d201${gtin}1728123110TEST\u001d21SERIAL',
      '(01)$gtin(17)281231(10)TEST(21)SERIAL',
      'https://id.gs1.org/01/$gtin/21/EXAMPLE',
    ]) {
      expect(medicineGtin(code), gtin);
      expect(MedicineCatalog.byCode(code)?.name, 'Madopar');
    }
    expect(MedicineCatalog.byCim('w58811002')?.name, 'Madopar');
  });

  test('unknown, corrupted and arbitrary URL codes never become a medicine name', () {
    expect(medicineGtin('7613326029248'), isNull);
    expect(MedicineCatalog.byCode('00000000000017'), isNull);
    expect(MedicineCatalog.byCode('https://example.test/?gtin=7613326029247'), isNull);
    expect(parseMedicinePackage('7613326029248\nGTIN 00000000000017'), isEmpty);
  });

  test('a readable package outside the GTIN catalogue is an unverified OCR proposal', () {
    final meds = parseMedicinePackage('XYZAL\n5 mg\nComprimate filmate\n20 comprimate');
    expect(meds, hasLength(1));
    expect(meds.single.name.toLowerCase(), 'xyzal');
    expect(meds.single.strength, isEmpty);
    expect(meds.single.source, contains('5 mg'));
    expect(meds.single.uncertain, containsAll(['name', 'strength', 'dose', 'times', 'stock']));
    final med = meds.single.toMedication();
    expect(med.dose, 0);
    expect(med.times, isEmpty);
    expect(med.stock, -1);
    expect(med.note, 'Citit din: „Xyzal”');
  });

  test('patient and clinician details are not extracted as medicines', () {
    const text = 'Pacient: Ion Popescu 500 mg\nCNP: 1961215123456\nMedic: Dr. Pavel 1 cp\nData: 05.12.2026\nAdresa: Strada Exemplu 20';
    expect(parsePrescription(text), isEmpty);
    expect(parseMedicinePackage(text), isEmpty);
  });

  test('misread numeric strength stays only in the transcription, never the medication or note', () {
    final package = parseMedicinePackage('Madopar\n209 mg + 59 mg\n30 comprimate').single;
    expect(package.name, 'Madopar');
    expect(package.strength, isEmpty);
    expect(package.source, contains('209 mg + 59 mg'));
    expect(package.uncertain, contains('strength'));
    expect(package.toMedication().note, 'Citit din: „Madopar”');
    expect(package.toMedication().strength, isEmpty);
    final prescription = parsePrescription('Madopar 209 mg + 59 mg 1 cp la 08:15').single;
    markOcrProposal(prescription);
    expect(prescription.strength, isEmpty);
    expect(prescription.toMedication().note, 'Citit din: „Madopar”');
    expect(MedicineCatalog.byCode('7613326029247')!.toParsedMed().toMedication().strength, '200 mg/50 mg');
  });

  test('suggested note includes only the medication label and explicitly read duration', () {
    final meds = parsePrescription('Pacient: Ion Popescu\nMedic: Dr Pavel\nXyzal 5 mg 1 cp la 08:15 timp de 10 zile');
    final parsed = meds.single;
    expect(parsed.suggestedNote, 'Xyzal 5 mg');
    final medication = parsed.toMedication();
    expect(medication.note, 'Citit din: „Xyzal 5 mg” · timp de 10 zile');
    expect(medication.note, isNot(contains('Ion')));
    expect(medication.note, isNot(contains('Pavel')));
    expect(Medication.fromRow(medication.copyWith(id: 1).toRow()).note, medication.note);
  });

  test('inferred clock times are never saved as an explicit prescription schedule', () {
    final guessed = parsePrescription('Xyzal 5 mg 1 cp de 3 ori pe zi').single;
    expect(guessed.uncertain, contains('times'));
    expect(guessed.toMedication().times, isEmpty);
    final explicit = parsePrescription('Xyzal 5 mg 1 cp la 08:15 si 20:30').single;
    expect(explicit.toMedication().times, ['08:15', '20:30']);
    expect(explicit.toMedication().dose, 1);
    expect(explicit.toMedication().stock, -1);
  });

  test('low confidence or no readable letters is explicitly unclear', () {
    expect(const ImageTextResult('Xyzal 5mg', confidence: 40).unclear, isTrue);
    expect(const ImageTextResult('123 456 789').unclear, isTrue);
    expect(const ImageTextResult('Xyzal 5 mg', confidence: 95).unclear, isFalse);
  });

  test('dicționarul extins Parkinson corectează confuzii OCR și recunoaște cutii fără concentrație citită', () {
    expect(MedicineCatalog.knownParkinsonNames.length, greaterThanOrEqualTo(30));
    expect(MedicineCatalog.matchKnownParkinsonName('Mad0par'), 'Madopar');
    expect(MedicineCatalog.matchKnownParkinsonName('Stalev0'), 'Stalevo');
    expect(MedicineCatalog.matchKnownParkinsonName('M1rapexin'), 'Mirapexin');
    expect(MedicineCatalog.matchKnownParkinsonName('Sinemet'), 'Sinemet');
    expect(MedicineCatalog.matchKnownParkinsonName('Xyz'), isNull);

    final boxOnly = parseMedicinePackage('STALEV0\nComprimate filmate');
    expect(boxOnly, hasLength(1));
    expect(boxOnly.single.name, 'Stalevo');
    expect(boxOnly.single.strength, isEmpty);
    expect(boxOnly.single.uncertain, containsAll(['name', 'strength', 'dose', 'times', 'stock']));
  });
}
