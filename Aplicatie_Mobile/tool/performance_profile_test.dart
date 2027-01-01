// ignore_for_file: avoid_print

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:manusa_app/auth/auth.dart';
import 'package:manusa_app/core/contract.dart';
import 'package:manusa_app/core/glove_source.dart';
import 'package:manusa_app/core/live_packet.dart';
import 'package:manusa_app/core/theme.dart';
import 'package:manusa_app/data/db/models.dart';
import 'package:manusa_app/data/settings_store.dart';
import 'package:manusa_app/features/summary/summary_data.dart';
import 'package:manusa_app/features/summary/summary_screen.dart';
import 'package:manusa_app/services/history_stats.dart';
import 'package:manusa_app/state/providers.dart';

class _Live extends LiveNotifier {
  @override
  LiveState build() => const LiveState();
  void emit(int index) {
    final packet = LivePacket(
      fingers: [index, 100 - index],
      frequencyHz: 5,
      rmsDps: 4,
      tremorIndex: index,
      state: HandState.rest,
      batteryPercent: 80,
      flags: GloveFlags.flexCalibrated,
    );
    state = LiveState(packet: packet, stale: false, history: [10, 20, index.toDouble()], fingerHistory: [packet.fingers]);
  }
}

class _Settings extends SettingsNotifier {
  @override
  AppSettings build() => const AppSettings(source: DataSource.demo, alertThreshold: 60, onboardingDone: true);
}

class _Auth extends AuthNotifier {
  @override
  AppUser? build() => DemoSession.patient;
}

void main() {
  test('profil CPU statistici 90 zile, 129600 eșantioane', () {
    final now = DateTime(2026, 12, 5, 12);
    final start = DateTime(now.year, now.month, now.day - 89);
    final samples = [
      for (var i = 0; i < 90 * 24 * 60; i++)
        SampleRecord(
          at: start.add(Duration(minutes: i)),
          frequency: 5,
          rms: 4,
          index: 20 + i % 60,
          state: HandState.rest,
          fingers: const [20, 50],
        ),
    ];
    final timings = <int>[];
    for (var round = 0; round < 8; round++) {
      final clock = Stopwatch()..start();
      final result = rollingStats(days: 90, samples: samples, previous: const [], sessions: const [], threshold: 60, now: now);
      clock.stop();
      expect(result.mean, 49.5);
      if (round > 1) timings.add(clock.elapsedMicroseconds);
    }
    timings.sort();
    // CPU de test, fără costuri de rețea/rasterizare; comparația se face pe aceeași mașină.
    print('PROFILE stats_129600_samples median_us=${timings[timings.length ~/ 2]} min_us=${timings.reduce(math.min)}');
  });

  testWidgets('ce se redesenează în pagina Tremor la 30 de pachete noi', (tester) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(
      overrides: [
        liveProvider.overrideWith(_Live.new),
        settingsProvider.overrideWith(_Settings.new),
        authProvider.overrideWith(_Auth.new),
        gloveLinkProvider.overrideWithValue(const AsyncData(GloveLink(GloveConnection.connected))),
      ],
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: buildTheme(Brightness.light),
          home: const Scaffold(body: SummaryScreen()),
        ),
      ),
    );
    container.read(summaryTopicProvider.notifier).open(SummaryTopic.tremor);
    final live = container.read(liveProvider.notifier) as _Live;
    live.emit(20);
    await tester.pump();
    final builds = <String, int>{};
    debugOnRebuildDirtyWidget = (element, builtOnce) {
      final type = element.widget.runtimeType.toString();
      builds.update(type, (value) => value + 1, ifAbsent: () => 1);
    };
    addTearDown(() => debugOnRebuildDirtyWidget = null);
    for (var i = 0; i < 30; i++) {
      live.emit(30 + i);
      await tester.pump(const Duration(milliseconds: 100));
    }
    print(
      'PROFILE live_30_packets TremorPage=${builds['TremorPage'] ?? 0} GradientButton=${builds['GradientButton'] ?? 0} GloveChip=${builds['_GloveChip'] ?? 0} total_builds=${builds.values.fold<int>(0, (a, b) => a + b)}',
    );
    expect(builds['TremorPage'] ?? 0, 0, reason: 'Pagina nu depinde de valorile fiecărui pachet.');
    expect(builds['TopicBar'] ?? 0, 0, reason: 'Rândul de sus nu se reconstruiește la 10 Hz.');
    expect(builds['GradientButton'] ?? 0, 0, reason: 'Butonul stabil nu se reconstruiește la 10 Hz.');
    expect(builds['_GloveChip'] ?? 0, 0, reason: 'Conexiunea și bateria neschimbate nu provoacă rebuilduri.');
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: buildTheme(Brightness.light),
          home: const Scaffold(body: TickerMode(enabled: false, child: SummaryScreen(active: false))),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
    builds.clear();
    for (var i = 0; i < 30; i++) {
      live.emit(65 + i % 20);
      await tester.pump(const Duration(milliseconds: 100));
    }
    // Riverpod pompează cele două scope-uri interne pentru a livra actualizarea;
    // niciun widget al interfeței ascunse nu trebuie reconstruit.
    final hiddenBuilds = builds.entries
        .where((entry) => !entry.key.endsWith('UncontrolledProviderScope'))
        .fold<int>(0, (sum, entry) => sum + entry.value);
    print('PROFILE live_hidden_30_packets total_builds=$hiddenBuilds widgets=$builds');
    expect(hiddenBuilds, 0, reason: 'Graficele din fila ascunsă nu consumă cadre.');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    container.dispose();
  });
}
