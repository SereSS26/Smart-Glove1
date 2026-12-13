import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:manusa_app/core/contract.dart';
import 'package:manusa_app/data/db/app_database.dart';
import 'package:manusa_app/data/db/models.dart';
import 'package:manusa_app/data/demo_clinic.dart';
import 'package:manusa_app/data/medications.dart';
import 'package:manusa_app/data/motor_state.dart';
import 'package:manusa_app/ui/ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

SampleRecord _sample(DateTime at, int index) => SampleRecord(
      at: at,
      frequency: 4.8,
      rms: 1.0,
      index: index,
      state: HandState.rest,
      fingers: const [null, null, null, null, null],
    );

void main() {
  sqfliteFfiInit();

  group('DailyCorrelationData & MedicationTimelineCard', () {
    test('detects tremor drop after taken medication dose', () {
      final day = DateTime(2026, 12, 10);
      final samples = [
        _sample(day.add(const Duration(hours: 8)), 58),
        _sample(day.add(const Duration(hours: 9)), 32),
        _sample(day.add(const Duration(hours: 10)), 26),
        _sample(day.add(const Duration(hours: 14)), 52),
        _sample(day.add(const Duration(hours: 15)), 28),
      ];
      final intakes = [
        Intake(
          medId: 1,
          scheduledAt: day.add(const Duration(hours: 8)),
          status: IntakeStatus.taken,
          at: day.add(const Duration(hours: 8, minutes: 5)),
        ),
        Intake(
          medId: 1,
          scheduledAt: day.add(const Duration(hours: 14)),
          status: IntakeStatus.taken,
          at: day.add(const Duration(hours: 14, minutes: 2)),
        ),
      ];
      final states = [
        MotorStateEntry(at: day.add(const Duration(hours: 7, minutes: 45)), kind: MotorStateKind.off),
        MotorStateEntry(at: day.add(const Duration(hours: 9, minutes: 30)), kind: MotorStateKind.on),
      ];

      final data = DailyCorrelationData.fromRecords(
        samples: samples,
        intakes: intakes,
        motorStates: states,
        threshold: 60,
      );

      expect(data.hasData, isTrue);
      expect(data.hourlyTremor[8], closeTo(58, 0.01));
      expect(data.hourlyTremor[10], closeTo(26, 0.01));
      expect(data.doseHours.length, 2);
      expect(data.stateMarkers.length, 2);
      expect(data.insight, isNotNull);
      expect(data.insight, contains('scade'));
    });

    testWidgets('MedicationTimelineCard renders cleanly without overflow', (tester) async {
      final day = DateTime(2026, 12, 10);
      final data = DailyCorrelationData.fromRecords(
        samples: [
          _sample(day.add(const Duration(hours: 8)), 50),
          _sample(day.add(const Duration(hours: 12)), 30),
          _sample(day.add(const Duration(hours: 18)), 44),
        ],
        intakes: [
          Intake(
            medId: 1,
            scheduledAt: day.add(const Duration(hours: 8)),
            status: IntakeStatus.taken,
            at: day.add(const Duration(hours: 8)),
          ),
        ],
        motorStates: [
          MotorStateEntry(at: day.add(const Duration(hours: 10)), kind: MotorStateKind.on),
          MotorStateEntry(at: day.add(const Duration(hours: 17)), kind: MotorStateKind.off),
        ],
        threshold: 60,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: MedicationTimelineCard(data: data),
            ),
          ),
        ),
      );
      expect(find.byType(MedicationTimelineCard), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('Doctor multimodal profile & DemoClinic', () {
    test('MultimodalProfile.clinic uses 4-modality sensor axes when spiral or voice present', () {
      final withSensors = MultimodalProfile.clinic(
        tremorAvg: 34,
        tappingRate: 3.5,
        spiralIndex: 28,
        voiceIndex: 22,
        adherencePercent: 90,
        overThresholdPercent: 12,
      );
      expect(withSensors.axes.length, 4);
      expect(withSensors.axes.map((a) => a.label), containsAll(['Tremor', 'Degete', 'Spirală', 'Voce']));
    });

    test('DemoClinic returns multimodal spirals, voices and ON/OFF motor states', () async {
      final db = await AppDatabase.open(inMemoryDatabasePath, factory: databaseFactoryFfi);
      addTearDown(db.close);
      final clinic = DemoClinic(db);
      final patients = await clinic.patients();
      expect(patients, isNotEmpty);
      final now = DateTime.now();
      final record = await clinic.record(patients.first.id, from: now.subtract(const Duration(days: 30)), to: now);
      expect(record.spirals, isNotEmpty);
      expect(record.voices, isNotEmpty);
      expect(record.motorStates, isNotEmpty);
    });
  });
}
