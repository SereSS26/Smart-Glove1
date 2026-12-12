import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:manusa_app/core/contract.dart';
import 'package:manusa_app/core/live_packet.dart';
import 'package:manusa_app/data/emergency_contact.dart';
import 'package:manusa_app/features/live/live_screen.dart';
import 'package:manusa_app/services/spiral_analysis.dart';
import 'package:manusa_app/ui/radar_chart.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
}
