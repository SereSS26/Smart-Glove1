import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:manusa_app/core/contract.dart';
import 'package:manusa_app/core/format.dart';
import 'package:manusa_app/core/live_packet.dart';
import 'package:manusa_app/core/tests.dart';
import 'package:manusa_app/data/db/app_database.dart';
import 'package:manusa_app/data/db/models.dart';
import 'package:manusa_app/data/emergency_contact.dart';
import 'package:manusa_app/data/medications.dart';
import 'package:manusa_app/data/prescription_parser.dart';
import 'package:manusa_app/data/wifi_finder.dart';
import 'package:manusa_app/features/auth/register_screen.dart';
import 'package:manusa_app/features/auth/reset_password_screen.dart';
import 'package:manusa_app/features/calibrate/calibrate_screen.dart';
import 'package:manusa_app/features/live/live_screen.dart';
import 'package:manusa_app/services/history_stats.dart';
import 'package:manusa_app/services/report_service.dart';
import 'package:manusa_app/services/spiral_analysis.dart';
import 'package:manusa_app/state/providers.dart';
import 'package:manusa_app/ui/radar_chart.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  group('SpiralAnalyzer', () {
    const center = Offset(150, 150);
    const maxR = 120.0;

    List<SpiralSample> makeSpiral({double wobbleAmp = 0.0, double wobbleHz = 5.0, int count = 240, int durationMs = 6000}) {
      final b = maxR / SpiralAnalyzer.maxTheta;
      return List.generate(count, (i) {
        final frac = i / (count - 1);
        final theta = frac * SpiralAnalyzer.maxTheta;
        final tSec = frac * (durationMs / 1000.0);
        final r = math.max(0.0, b * theta + wobbleAmp * math.sin(2 * math.pi * wobbleHz * tSec));
        return SpiralSample(
          position: Offset(center.dx + r * math.cos(theta), center.dy + r * math.sin(theta)),
          timeMs: (tSec * 1000).round(),
        );
      });
    }

    test('spirala trasată lin are indice mic și deviație minimă', () {
      final res = SpiralAnalyzer.analyze(makeSpiral(), center: center, maxRadius: maxR);
      expect(res, isNotNull);
      expect(res!.tremorIndex, lessThan(15));
      expect(res.radialErrorPct, lessThan(5));
      expect(res.oscillationPct, lessThan(0.2));
      expect(res.coveragePct, greaterThan(90));
    });

    test('spirala cu tremor de 5 Hz obține indice ridicat și detectează oscilația', () {
      final res = SpiralAnalyzer.analyze(
        makeSpiral(wobbleAmp: 14.0, wobbleHz: 5.0),
        center: center,
        maxRadius: maxR,
      );
      expect(res, isNotNull);
      expect(res!.tremorIndex, greaterThanOrEqualTo(45));
      expect(res.oscillationPct, greaterThan(1.5));
      expect(res.tremorFreqHz, inInclusiveRange(3.5, 6.5));
    });

    test('spirala rămâne precisă pe ecrane ProMotion 120 Hz (re-eșantionare uniformă 40 Hz)', () {
      final res120 = SpiralAnalyzer.analyze(
        makeSpiral(wobbleAmp: 14.0, wobbleHz: 5.0, count: 720, durationMs: 6000),
        center: center,
        maxRadius: maxR,
      );
      expect(res120, isNotNull);
      expect(res120!.tremorIndex, greaterThanOrEqualTo(45));
      expect(res120.oscillationPct, greaterThan(1.5));
      expect(res120.tremorFreqHz, inInclusiveRange(3.5, 6.5));
    });

    test('o atingere prea scurtă nu produce un rezultat fals', () {
      final tiny = [
        const SpiralSample(position: Offset(150, 150), timeMs: 0),
        const SpiralSample(position: Offset(152, 151), timeMs: 50),
      ];
      expect(SpiralAnalyzer.analyze(tiny, center: center, maxRadius: maxR), isNull);
    });
  });

  group('MultimodalProfile & RadarChart', () {
    test('calculează corect scorurile normalizate și progresul față de perioada anterioară', () {
      final profile = MultimodalProfile.patient(
        tremorAvg: 25,
        previousTremorAvg: 40,
        tappingRate: 4.0, // 80/100
        previousTappingRate: 3.5, // 70/100
        spiralIndex: 20, // 80/100
        previousSpiralIndex: 30, // 70/100
        voiceIndex: 15, // 85/100
        previousVoiceIndex: 25, // 75/100
      );
      expect(profile.measuredCount, 4);
      expect(profile.overallScore, 80); // (75 + 80 + 80 + 85) / 4 = 80
      expect(profile.deltaVsPrevious, 11); // (+15 +10 +10 +10) / 4 = +11.25 -> 11
    });

    testWidgets('MultimodalRadarChart se desenează curat fără excepții', (tester) async {
      final profile = MultimodalProfile.patient(
        tremorAvg: 28,
        previousTremorAvg: 36,
        tappingRate: 3.8,
        spiralIndex: 22,
        voiceIndex: 18,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(child: MultimodalRadarChart(profile: profile)),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.textContaining('Scor global:'), findsOneWidget);
    });
  });

  group('Banda de frecvență Parkinson & SOS', () {
    test('tremorBandLabel clasifică corect banda 4–6 Hz', () {
      expect(tremorBandLabel(0), isNull);
      expect(tremorBandLabel(4.8), 'bandă Parkinson');
      expect(tremorBandLabel(8.2), 'tremor rapid');
      expect(tremorBandLabel(2.1), 'oscilație lentă');
    });

    test('LivePacket codifică și decodifică flag-ul de impact brusc (bit 3)', () {
      final p = LivePacket(
        fingers: const [10, 20],
        frequencyHz: 4.8,
        rmsDps: 8.5,
        tremorIndex: 28,
        state: HandState.rest,
        batteryPercent: 84,
        flags: GloveFlags.flexCalibrated | GloveFlags.gyroCalibrated | GloveFlags.impactDetected,
      );
      final decoded = LivePacket.decode(p.encode());
      expect(decoded.impactDetected, isTrue);
      expect(decoded.flexCalibrated, isTrue);
      expect(decoded.gyroCalibrated, isTrue);
    });

    test('EmergencyContactStore salvează, încarcă și șterge contactul per utilizator', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final store = EmergencyContactStore(prefs, userId: 'u-1');
      expect(store.load(), isNull);

      await store.save(const EmergencyContact(name: 'Maria Popescu', phone: '0722 123 456'));
      final loaded = store.load();
      expect(loaded?.name, 'Maria Popescu');
      expect(loaded?.phone, '0722 123 456');

      // Alt utilizator nu vede contactul primului.
      expect(EmergencyContactStore(prefs, userId: 'u-2').load(), isNull);

      await store.save(null);
      expect(store.load(), isNull);
    });
  });

  group('Regresii bug-uri & securitate', () {
    setUpAll(() => sqfliteFfiInit());

    test('PeriodRange.days numără 31 de zile în martie (imun la DST)', () {
      final march = rangeFor(Period.month, 0, DateTime(2026, 3, 15));
      expect(march.days, 31);
      final week = rangeFor(Period.week, 0, DateTime(2026, 3, 29));
      expect(week.days, 7);
    });

    test('adherence nu marchează ratate dozele de dinaintea creării medicamentului', () {
      final createdAt = DateTime(2026, 11, 20, 16, 0);
      final m = Medication(
        id: 1,
        name: 'Madopar',
        dose: 1,
        stock: 30,
        packSize: 30,
        times: const ['08:00', '14:00', '20:00'],
        createdAt: createdAt,
      );
      // La 18:00 în ziua creării, dozele de 08:00 și 14:00 erau înainte de adăugare, iar 20:00 nu a venit încă.
      final res = adherence(
        meds: [m],
        intakes: const [],
        from: DateTime(2026, 11, 20),
        to: DateTime(2026, 11, 21),
        now: DateTime(2026, 11, 20, 18, 0),
      );
      expect(res, isNull);
    });

    test('WifiFinder.parse acceptă doar IP-uri private din rețeaua locală', () {
      expect(WifiFinder.parse('MANUSA Manusa-38E0 192.168.1.37')?.host, '192.168.1.37');
      expect(WifiFinder.parse('MANUSA Manusa-38E0 8.8.8.8'), isNull);
    });

    test('parsePrescription ignoră fracțiile cu numitor 0 (fără Infinity/NaN)', () {
      final items = parsePrescription('Madopar 250 mg 1/0 cp dimineața');
      for (final item in items) {
        expect(item.dose.isFinite, isTrue);
      }
    });

    test('finishSession folosește scorul din test_results pentru teste fără mănușă (Spirală/Voce)', () async {
      final db = await AppDatabase.open(inMemoryDatabasePath, factory: databaseFactoryFfi);
      try {
        final start = DateTime(2026, 12, 12, 10, 0);
        final end = DateTime(2026, 12, 12, 10, 0, 12);
        final id = await db.startSession(at: start, activity: HandState.action, simulated: false, kind: SessionKind.test);
        await db.addTestResult(
          id,
          TestResultRecord(test: TestKind.spiral.id, startedAt: start, endedAt: end, value: 64),
        );
        final session = await db.finishSession(id, at: end);
        expect(session.avgIndex, 64);
        expect(session.maxIndex, 64);
      } finally {
        await db.close();
      }
    });

    test('Fmt.clock formatează corect sesiunile de peste o oră', () {
      expect(Fmt.clock(const Duration(minutes: 4, seconds: 12)), '04:12');
      expect(Fmt.clock(const Duration(hours: 1, minutes: 5, seconds: 12)), '1:05:12');
    });

    test('ReportService.fileName generează nume unice chiar și pentru nume non-latine', () {
      final range = rangeFor(Period.week, 0, DateTime(2026, 12, 12));
      final stats = computeStats(
        period: Period.week,
        range: range,
        samples: const [],
        previous: const [],
        sessions: const [],
        threshold: 60,
        now: DateTime(2026, 12, 12),
      );
      final r1 = PeriodReport(patient: 'أحمد', details: '', stats: stats);
      final r2 = PeriodReport(patient: 'سارة', details: '', stats: stats);
      final f1 = ReportService.fileName(r1, index: 1);
      final f2 = ReportService.fileName(r2, index: 2);
      expect(f1, isNot(equals(f2)));
      expect(f1, contains('pacient_1_'));
      expect(f2, contains('pacient_2_'));
    });

    testWidgets('Ecranele critice (Register, NewPassword, Calibrate, Radar RTL) se desenează fără overflow la 360px / 150%', (tester) async {
      SharedPreferences.setMockInitialValues({'dataSource': 0, 'onboardingDone': true});
      final prefs = await SharedPreferences.getInstance();
      final db = await tester.runAsync(() => AppDatabase.open(inMemoryDatabasePath, factory: databaseFactoryFfi));
      addTearDown(() async {
        await tester.runAsync(() => db!.close());
        tester.view.reset();
        tester.platformDispatcher.clearAllTestValues();
      });

      tester.view.physicalSize = const Size(360 * 2, 740 * 2);
      tester.view.devicePixelRatio = 2.0;
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;

      Widget wrap(Widget child, {TextDirection dir = TextDirection.ltr}) => ProviderScope(
        overrides: [prefsProvider.overrideWithValue(prefs), databaseProvider.overrideWithValue(db!)],
        child: MaterialApp(
          home: Directionality(textDirection: dir, child: child),
        ),
      );

      await tester.pumpWidget(wrap(const RegisterScreen()));
      await tester.pump();
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(wrap(const NewPasswordScreen()));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.text('Înapoi la autentificare'), findsOneWidget);

      await tester.pumpWidget(wrap(const CalibrateScreen()));
      await tester.pump();
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(
        wrap(
          Scaffold(
            body: SingleChildScrollView(
              child: MultimodalRadarChart(
                profile: MultimodalProfile.patient(tremorAvg: 30, tappingRate: 3.5, spiralIndex: 25, voiceIndex: 20),
              ),
            ),
          ),
          dir: TextDirection.rtl,
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  });
}
