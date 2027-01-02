import 'package:flutter/material.dart';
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

import 'helpers.dart' show loadFonts;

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
  group('alte ore pentru același medicament', () {
    final created = DateTime(2026, 12, 1), yesterday = DateTime(2026, 12, 19);
    DateTime on(int day, int hour, [int minute = 0]) => DateTime(2026, 12, day, hour, minute);

    /// Un medicament luat la 08:00 și 20:00 de la 1 decembrie, în afară de seara de 5 și dimineața de 6.
    Future<(MedicationRepository, Medication)> taken(List<String> times) async {
      final db = await AppDatabase.open(inMemoryDatabasePath, factory: databaseFactoryFfi);
      addTearDown(db.close);
      final repo = MedicationRepository(db.raw);
      final med = await repo.save(Medication(name: 'Madopar', dose: 1, stock: 100, times: times, createdAt: created));
      for (var d = created; !d.isAfter(yesterday); d = DateTime(d.year, d.month, d.day + 1)) {
        for (final t in times) {
          final at = atTime(d, t);
          if (at == on(6, 8)) {
            await repo.skip(med.id!, at);
          } else if (at != on(5, 20)) {
            await repo.markTaken(med.id!, at, at: at.add(const Duration(minutes: 5)));
          }
        }
      }
      return (repo, med);
    }

    Future<List<(DateTime, bool)>> past(MedicationRepository repo, DateTime now) async => [
      for (final d in pastDoses(
        meds: await repo.medications(),
        intakes: await repo.intakesBetween(created, DateTime(2027)),
        from: created,
        to: DateTime(2027),
        now: now,
      ))
        (d.at, d.taken),
    ]..sort((a, b) => a.$1.compareTo(b.$1));

    Future<List<(String, PlanStatus)>> plan(MedicationRepository repo, DateTime now) async => [
      for (final e in dayPlan(
        meds: await repo.medications(),
        reminders: const [],
        intakes: await repo.intakesBetween(dayOf(now), dayOf(now).add(const Duration(days: 1))),
        testDone: false,
        day: dayOf(now),
        now: now,
      ))
        (e.time, e.status),
    ];

    test('zilele trecute rămân cum au fost, și ce s-a luat, și ce nu', () async {
      final (repo, med) = await taken(['08:00', '20:00']);
      final now = on(20, 13);
      await repo.markTaken(med.id!, on(20, 8), at: on(20, 8, 5));
      final before = await past(repo, now);
      expect(before, hasLength(39));
      expect(before.where((d) => !d.$2).map((d) => d.$1), [on(5, 20), on(6, 8)]);

      await repo.save(med.copyWith(times: ['09:00', '21:00']), now: now);
      expect(await past(repo, now), before);
      expect(await plan(repo, now), [('08:00', PlanStatus.done), ('21:00', PlanStatus.upcoming)]);
      // De a doua zi se numără după orele noi.
      expect((await past(repo, on(21, 22))).skip(39), [(on(20, 21), false), (on(21, 9), false), (on(21, 21), false)]);

      // Încă o schimbare în aceeași zi nu strică nimic.
      await repo.save((await repo.medication(med.id!))!.copyWith(times: ['21:30']), now: now.add(const Duration(minutes: 5)));
      expect(await past(repo, now), before);
    });

    test('o doză adăugată în program nu apare nebifată în zilele de dinainte', () async {
      final (repo, med) = await taken(['08:00']);
      await repo.save(med.copyWith(times: ['08:00', '20:00']), now: on(20, 7));
      final doses = await past(repo, on(20, 7));
      expect(doses, hasLength(19));
      expect(doses.where((d) => !d.$2), hasLength(1));
    });

    test('doza luată deja azi trece la ora nouă: nu se cere încă o dată, iar anularea pune stocul la loc', () async {
      final (repo, med) = await taken(['08:00', '20:00']);
      await repo.markTaken(med.id!, on(20, 8), at: on(20, 8, 5));
      final stock = (await repo.medication(med.id!))!.stock;
      await repo.save((await repo.medication(med.id!))!.copyWith(times: ['08:30', '20:00']), now: on(20, 8, 10));
      expect(await plan(repo, on(20, 8, 31)), [('08:30', PlanStatus.done), ('20:00', PlanStatus.upcoming)]);
      await repo.undo(med.id!, on(20, 8, 30));
      expect((await repo.medication(med.id!))!.stock, stock + 1);
      expect((await plan(repo, on(20, 8, 31))).first, ('08:30', PlanStatus.due));
    });

    test('doza încă neluată se ia la ora nouă; cea de prânz nu ține loc de cea de seară', () async {
      final (repo, med) = await taken(['08:00', '20:00']);
      await repo.snooze(med.id!, on(20, 8), on(20, 8, 20));
      await repo.save(med.copyWith(times: ['11:00', '20:00']), now: on(20, 8, 10));
      expect(await plan(repo, on(20, 10, 45)), [('11:00', PlanStatus.due), ('20:00', PlanStatus.upcoming)]);

      await repo.markTaken(med.id!, on(20, 11), at: on(20, 11));
      await repo.save((await repo.medication(med.id!))!.copyWith(times: ['19:00']), now: on(20, 12));
      expect(await plan(repo, on(20, 12)), [('11:00', PlanStatus.done), ('19:00', PlanStatus.upcoming)]);
    });

    test('doza nebifată de azi, de la ora veche, se poate bifa și mai târziu', () async {
      final (repo, med) = await taken(['08:00', '14:00']);
      await repo.save(med.copyWith(times: ['08:30', '14:30']), now: on(20, 13));
      expect(await plan(repo, on(20, 13)), [('08:00', PlanStatus.missed), ('14:30', PlanStatus.upcoming)]);
      await repo.markTaken(med.id!, on(20, 8));
      expect((await plan(repo, on(20, 13))).first, ('08:00', PlanStatus.done));
    });

    test('alt nume sau altă doză nu schimbă programul', () async {
      final (repo, med) = await taken(['08:00', '20:00']);
      final saved = await repo.save(med.copyWith(name: 'Madopar HBS', dose: 2), now: on(20, 13));
      expect(saved.createdAt, created);
      expect((await past(repo, on(20, 13))).where((d) => !d.$2), hasLength(3), reason: 'și dimineața de azi');
    });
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
    await loadFonts();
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
