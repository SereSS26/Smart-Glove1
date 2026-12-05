import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:manusa_app/core/theme.dart';
import 'package:manusa_app/data/db/app_database.dart';
import 'package:manusa_app/data/medication_repository.dart';
import 'package:manusa_app/data/medications.dart';
import 'package:manusa_app/features/reminders/medication_form.dart';
import 'package:manusa_app/services/notification_service.dart';
import 'package:manusa_app/state/providers.dart';
import 'package:manusa_app/state/reminder_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class RecordingNotifications extends NotificationService {
  bool fail = false;
  List<PlannedNote> scheduled = [];
  @override
  bool get ready => true;
  @override
  Future<void> reschedule(List<PlannedNote> notes) async {
    if (fail) throw StateError('scheduling refused');
    scheduled = notes;
  }
}

Medication medicine({
  String name = 'Medicament verificat',
  double dose = 0,
  double stock = -1,
  List<String> times = const ['09:15', '20:30'],
}) => Medication(name: name, dose: dose, stock: stock, packSize: 0, times: times, note: 'după masă', createdAt: DateTime(2026, 12, 5));

void main() {
  sqfliteFfiInit();
  test('numele, nota și orele persistă; doza și stocul nespecificate nu sunt inventate', () async {
    final db = await AppDatabase.open(inMemoryDatabasePath, factory: databaseFactoryFfi);
    final repo = MedicationRepository(db.raw, userId: 'patient-a');
    final saved = await repo.save(medicine());
    final loaded = (await repo.medication(saved.id!))!;
    expect(loaded.userId, 'patient-a');
    expect(loaded.note, 'după masă');
    expect(loaded.times, ['09:15', '20:30']);
    expect(loaded.dailyFrequency, 2);
    expect(loaded.hasDose, false);
    expect(loaded.hasStock, false);
    expect(loaded.doseShort, 'conform rețetei');
    expect(loaded.daysLeft, isNull);
    expect(loaded.lowStock, false);
    final notes = plannedNotes(meds: [loaded], reminders: [], prefs: const ReminderPrefs(), now: DateTime(2026, 12, 5));
    expect(notes.map((n) => n.time), ['09:15', '20:30']);
    expect(notes.every((n) => n.body == 'Conform rețetei · după masă'), true);
    await repo.markTaken(saved.id!, DateTime(2026, 12, 5, 9, 15));
    expect((await repo.medication(saved.id!))!.stock, -1);
    await db.close();
  });
  test('importul duplicat și lotul invalid sunt atomice; editarea păstrează id-ul', () async {
    final db = await AppDatabase.open(inMemoryDatabasePath, factory: databaseFactoryFfi);
    final repo = MedicationRepository(db.raw);
    final first = await repo.save(medicine());
    await expectLater(
      repo.saveAll([medicine(name: 'Alt medicament'), medicine(name: '  MEDICAMENT   VERIFICAT ')]),
      throwsA(isA<MedicationSaveException>()),
    );
    expect(await repo.medications(), hasLength(1));
    await expectLater(
      repo.saveAll([medicine(name: 'Alt medicament'), medicine(name: 'Fără oră', times: [])]),
      throwsA(isA<MedicationSaveException>()),
    );
    expect(await repo.medications(), hasLength(1));
    final edited = await repo.save(first.copyWith(note: 'notă editată', times: ['10:00']));
    expect(edited.id, first.id);
    expect((await repo.medications()).single.note, 'notă editată');
    expect((await repo.medications()).single.times, ['10:00']);
    await db.close();
  });
  test('anularea unei doze restituie cantitatea dedusă înainte de editarea dozei', () async {
    final db = await AppDatabase.open(inMemoryDatabasePath, factory: databaseFactoryFfi);
    final repo = MedicationRepository(db.raw);
    final med = await repo.save(medicine(dose: 1, stock: 10));
    final at = DateTime(2026, 12, 5, 9, 15);
    await repo.markTaken(med.id!, at);
    final after = (await repo.medication(med.id!))!;
    await repo.save(after.copyWith(dose: 2));
    await repo.undo(med.id!, at);
    expect((await repo.medication(med.id!))!.stock, 10);
    await repo.undo(med.id!, at);
    expect((await repo.medication(med.id!))!.stock, 10);
    await db.close();
  });
  test('eșecul notificărilor nu repetă salvarea; retry reprogramează orele existente', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = await AppDatabase.open(inMemoryDatabasePath, factory: databaseFactoryFfi);
    final repo = MedicationRepository(db.raw);
    final notes = RecordingNotifications()..fail = true;
    final container = ProviderContainer(
      overrides: [
        prefsProvider.overrideWithValue(prefs),
        medicationRepositoryProvider.overrideWithValue(repo),
        notificationsProvider.overrideWithValue(notes),
      ],
    );
    final saved = await container.read(remindersActionsProvider).save(medicine());
    expect(saved.id, isNotNull);
    expect(await repo.medications(), hasLength(1));
    expect(container.read(reminderScheduleErrorProvider), isNotNull);
    notes.fail = false;
    await container.read(remindersActionsProvider).reschedule();
    expect(container.read(reminderScheduleErrorProvider), isNull);
    expect(notes.scheduled.map((n) => n.time), ['09:15', '20:30']);
    expect(await repo.medications(), hasLength(1));
    container.dispose();
    await db.close();
  });
  testWidgets('frecvența creează ore goale și nota este editabilă chiar în review compact', (tester) async {
    final font = FontLoader('Atkinson');
    for (final w in ['Regular', 'Medium', 'Bold', 'ExtraBold']) {
      font.addFont(rootBundle.load('assets/fonts/AtkinsonHyperlegibleNext-$w.ttf'));
    }
    await font.load();
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(() {
      tester.view.reset();
      tester.platformDispatcher.clearAllTestValues();
    });
    Medication current = medicine(times: []);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Scaffold(
          body: SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: MedicationFields(initial: current, compact: true, onChanged: (m) => current = m),
            ),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    final note = find.widgetWithText(TextField, 'după masă');
    await tester.ensureVisible(note);
    await tester.enterText(note, 'cu apă');
    expect(current.note, 'cu apă');
    final semantics = tester.ensureSemantics();
    final plus = find.bySemanticsLabel('Mai multe administrări pe zi');
    await tester.ensureVisible(plus);
    await tester.tap(plus);
    await tester.pump();
    expect(current.times, isEmpty, reason: 'nu generăm ore la alegerea frecvenței');
    expect(find.text('Administrarea 1: Alege ora'), findsOneWidget);
    expect(find.text('Administrarea 2: Alege ora'), findsOneWidget);
    expect(tester.takeException(), isNull);
    semantics.dispose();
  });
}
