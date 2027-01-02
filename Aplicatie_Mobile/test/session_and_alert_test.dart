import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:manusa_app/auth/auth.dart';
import 'package:manusa_app/core/contract.dart';
import 'package:manusa_app/core/live_packet.dart';
import 'package:manusa_app/data/db/app_database.dart';
import 'package:manusa_app/data/db/models.dart';
import 'package:manusa_app/data/settings_store.dart';
import 'package:manusa_app/state/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'helpers.dart';

void main() {
  late AppDatabase db;
  late ProviderContainer container;

  /// Cu mănușa simulată; fără [user], în exemplul fără cont.
  Future<ProviderContainer> open({AppUser? user}) async {
    SharedPreferences.setMockInitialValues({'dataSource': 0, 'alertThreshold': 60, if (user == null) 'authUserId': DemoSession.patient.id});
    return ProviderContainer(
      overrides: [
        prefsProvider.overrideWithValue(await SharedPreferences.getInstance()),
        databaseProvider.overrideWithValue(db),
        bleProvider.overrideWithValue(FakeBle()),
        if (user != null) authRepositoryProvider.overrideWithValue(FakeAuth(current: user)),
      ],
    );
  }

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    db = await AppDatabase.open(inMemoryDatabasePath, factory: databaseFactoryFfi);
    container = await open();
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  LivePacket packet(int index) => LivePacket(
    fingers: const [10, 20],
    frequencyHz: 4.8,
    rmsDps: index * 0.3,
    tremorIndex: index,
    state: HandState.rest,
    batteryPercent: null,
    flags: 3,
  );

  test('momentul marcat și nota se salvează ca evenimente ale sesiunii', () async {
    final session = container.read(sessionProvider.notifier);
    await session.start();
    await session.mark();
    await session.addNote('am luat medicamentul');
    final record = await session.stop();

    final events = await db.events(record!.id);
    expect(events.map((e) => e.kind), containsAll([EventKind.mark, EventKind.note]));
    expect(record.note, 'am luat medicamentul');
    expect(container.read(sessionProvider), isNull);
  });

  test('pornită de două ori la rând, rămâne o singură înregistrare', () async {
    final session = container.read(sessionProvider.notifier);
    await Future.wait([session.start(), session.start()]);
    await session.start();
    final open = await db.raw.query('sessions');
    expect(open, hasLength(1));
    expect(container.read(sessionProvider)!.id, open.single['id']);
    await session.stop();
  });

  test('alerta după 5 s peste prag: mesaj în aplicație și eveniment în sesiune', () async {
    final alerts = container.read(alertServiceProvider);
    final emitted = <int>[];
    final sub = alerts.alerts.listen(emitted.add);
    final session = container.read(sessionProvider.notifier);
    await session.start();

    final t0 = DateTime(2026, 11, 19, 9);
    LiveState? previous;
    for (var i = 0; i <= 60; i++) {
      // 6 secunde de pachete la 10 Hz, indice 72 (peste pragul 60).
      final next = LiveState(
        packet: packet(72),
        receivedAt: t0.add(Duration(milliseconds: i * 100)),
        stale: false,
      );
      alerts.onLive(previous, next);
      previous = next;
    }
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(emitted, [72]);

    final record = await session.stop();
    expect(record!.alertCount, 1);
    await sub.cancel();
  });

  test('într-un cont adevărat, mănușa simulată nu dă alarma', () async {
    container.dispose();
    container = await open(user: FakeAuth.patient);
    final alerts = container.read(alertServiceProvider);
    final emitted = <int>[];
    final sub = alerts.alerts.listen(emitted.add);
    void tremor() {
      LiveState? previous;
      for (var i = 0; i <= 60; i++) {
        final next = LiveState(
          packet: packet(72),
          receivedAt: DateTime(2026, 11, 19, 9).add(Duration(milliseconds: i * 100)),
          stale: false,
        );
        alerts.onLive(previous, next);
        previous = next;
      }
    }

    tremor();
    await Future<void>.delayed(Duration.zero);
    expect(emitted, isEmpty);

    // Cu mănușa adevărată, același tremor dă alarma.
    container.read(settingsProvider.notifier).update((s) => s.copyWith(source: DataSource.ble));
    alerts.onLive(null, const LiveState());
    tremor();
    await Future<void>.delayed(Duration.zero);
    expect(emitted, [72]);
    await sub.cancel();
  });

  test('o întrerupere a datelor reia intervalul de 5 secunde peste prag', () async {
    final alerts = container.read(alertServiceProvider);
    final emitted = <int>[];
    final sub = alerts.alerts.listen(emitted.add);
    final t0 = DateTime(2026, 11, 19, 9);
    LiveState? previous;
    void sample(int second, {bool stale = false}) {
      final next = LiveState(
        packet: packet(90),
        receivedAt: t0.add(Duration(seconds: second)),
        stale: stale,
      );
      alerts.onLive(previous, next);
      previous = next;
    }

    sample(0);
    sample(1);
    sample(2, stale: true);
    sample(10);
    sample(11);
    sample(12);
    sample(13);
    sample(14);
    await Future<void>.delayed(Duration.zero);
    expect(emitted, isEmpty);
    sample(15);
    await Future<void>.delayed(Duration.zero);
    expect(emitted, [90]);
    await sub.cancel();
  });

  test('datele vechi nu declanșează alerte', () async {
    final alerts = container.read(alertServiceProvider);
    final emitted = <int>[];
    final sub = alerts.alerts.listen(emitted.add);
    final t0 = DateTime(2026, 11, 19, 9);
    for (var i = 0; i <= 60; i++) {
      alerts.onLive(
        null,
        LiveState(
          packet: packet(90),
          receivedAt: t0.add(Duration(milliseconds: i * 100)),
          stale: true,
        ),
      );
    }
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(emitted, isEmpty);
    await sub.cancel();
  });
}
