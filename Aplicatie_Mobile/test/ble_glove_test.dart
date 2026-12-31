import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:manusa_app/core/contract.dart';
import 'package:manusa_app/core/glove_source.dart';
import 'package:manusa_app/core/live_packet.dart';
import 'package:manusa_app/data/ble_glove.dart';

import 'helpers.dart';

void main() {
  // Pachetul de probă din contract: indice 2, fără degete calibrate.
  const good = [1, 255, 255, 255, 255, 255, 255, 0, 0x34, 0, 2, 0, 255, 2];

  late FakeBle ble;
  late BleGlove glove;
  late List<LivePacket> packets;

  /// Obiectele se fac în corpul testului: timpul simulat mișcă doar ce s-a creat acolo.
  void bleTest(String name, Future<void> Function(WidgetTester tester) body) => testWidgets(name, (tester) async {
    ble = FakeBle();
    glove = BleGlove(ble, random: Random(1));
    packets = [];
    glove.packets.listen(packets.add);
    await body(tester);
    glove.dispose();
  });

  /// Leagă mănușa și primește primul pachet.
  Future<void> connected(WidgetTester tester) async {
    await glove.connect('G1', name: 'Manusa-A1F3');
    ble.linkUp();
    await tester.pump();
    ble.data(good);
    await tester.pump();
    await tester.pump();
  }

  bleTest('se leagă, primește pachete și arată semnalul', (tester) async {
    await connected(tester);
    expect(glove.deviceName, 'Manusa-A1F3');
    expect(packets.single.tremorIndex, 2);
    expect(glove.link, const GloveLink(GloveConnection.connected, signal: -58));
    ble.data(const [1, 2, 3]); // pachet stricat
    await tester.pump();
    expect(packets, hasLength(1));
    expect(glove.link.connection, GloveConnection.connected);
    await glove.disconnect();
  });

  bleTest('prima asociere: fără pachete, spune ce așteaptă; după acord, merge', (tester) async {
    await glove.connect('G1');
    ble.linkUp();
    await tester.pump(BleGlove.firstPacketWait);
    await tester.pump();
    expect(glove.link, const GloveLink(GloveConnection.connected, issue: GloveIssue.waitingForPairing));
    ble.data(good);
    await tester.pump();
    await tester.pump();
    expect(glove.link.issue, isNull);
    await glove.disconnect();
  });

  bleTest('asocierea refuzată de două ori la rând oprește încercările și explică', (tester) async {
    await glove.connect('G1');
    for (var i = 0; i < 2; i++) {
      ble.linkUp();
      await tester.pump();
      ble.linkDown();
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
    }
    expect(glove.link, const GloveLink(GloveConnection.disconnected, issue: GloveIssue.pairingFailed));
    expect(ble.cacheCleared, 1);
    await tester.pump(const Duration(minutes: 5));
    expect(ble.connects, 2);
  });

  bleTest('mănușa închisă: încercări tot mai rare, apoi un mesaj, nu o rotiță fără sfârșit', (tester) async {
    await glove.connect('G1');
    var waited = Duration.zero;
    final attempts = <int?>[];
    while (glove.link.issue == null && waited < const Duration(minutes: 4)) {
      if (ble.isOpen) {
        attempts.add(glove.link.attempt);
        ble.linkDown();
      }
      await tester.pump(const Duration(milliseconds: 100));
      waited += const Duration(milliseconds: 100);
    }
    expect(glove.link, const GloveLink(GloveConnection.disconnected, issue: GloveIssue.notFound));
    expect(attempts, [1, 2, 3, 4, 5, 6, 7, 8]);
    expect(ble.connects, BleGlove.maxAttempts);
    // Pauzele adunate; pe telefon se mai adaugă cel mult 10 s pentru fiecare încercare.
    expect(waited, lessThan(const Duration(seconds: 70)));
    await tester.pump(const Duration(minutes: 5));
    expect(ble.connects, BleGlove.maxAttempts);

    await glove.retry();
    expect(ble.connects, BleGlove.maxAttempts + 1);
    expect(glove.link.attempt, 1);
    await glove.disconnect();
  });

  bleTest('Bluetooth oprit: spune asta și se leagă singură când e pornit', (tester) async {
    await glove.connect('G1');
    ble.radio.add(BleStatus.poweredOff);
    await tester.pump();
    await tester.pump();
    expect(glove.link, const GloveLink(GloveConnection.disconnected, issue: GloveIssue.bluetoothOff));
    await tester.pump(const Duration(minutes: 1));
    expect(ble.connects, 1);
    ble.radio.add(BleStatus.ready);
    await tester.pump();
    await tester.pump();
    expect(ble.connects, 2);
    expect(glove.link.connection, GloveConnection.connecting);
    await glove.disconnect();
  });

  test('fiecare stare a telefonului are explicația ei', () {
    expect(BleGlove.issueOf(BleStatus.poweredOff), GloveIssue.bluetoothOff);
    expect(BleGlove.issueOf(BleStatus.unauthorized), GloveIssue.noPermission);
    expect(BleGlove.issueOf(BleStatus.locationServicesDisabled), GloveIssue.locationOff);
    expect(BleGlove.issueOf(BleStatus.unsupported), GloveIssue.unsupported);
    expect(BleGlove.issueOf(BleStatus.ready), isNull);
    expect(BleGlove.issueOf(BleStatus.unknown), isNull);
    expect([signalBars(-50), signalBars(-70), signalBars(-90)], [3, 2, 1]);
  });

  bleTest('pachetele s-au oprit fără ca telefonul să observe: legătura se reia', (tester) async {
    await connected(tester);
    await tester.pump(BleGlove.silenceLimit - const Duration(seconds: 1));
    expect(ble.connects, 1);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(glove.link.connection, GloveConnection.connecting);
    await tester.pump(const Duration(seconds: 2));
    expect(ble.connects, 2);
    // Pauza a trecut fără să se numere ca asociere refuzată.
    ble.linkUp();
    await tester.pump();
    ble.data(good);
    await tester.pump();
    await tester.pump();
    expect(glove.link.issue, isNull);
    await glove.disconnect();
  });

  bleTest('comenzile merg una câte una, cu o reîncercare, și spun dacă au ajuns', (tester) async {
    expect(await glove.send(ControlCommand.calibrateOpen), isFalse);
    await connected(tester);
    ble.writeResults.addAll([false, true]);
    final results = <bool>[];
    unawaited(glove.send(ControlCommand.calibrateOpen).then(results.add));
    unawaited(glove.send(ControlCommand.alertThreshold, 300).then(results.add));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(results, [true, true]);
    expect(ble.mostAtOnce, 1);
    expect(ble.writes, [
      [ControlCommand.calibrateOpen.code, 0],
      [ControlCommand.alertThreshold.code, 255],
    ]);

    ble.writeResults.addAll([false, false]);
    unawaited(glove.send(ControlCommand.calibrateFist).then(results.add));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(results.last, isFalse);
    await glove.disconnect();
  });

  bleTest('după deconectarea cerută de om nu se mai leagă singură', (tester) async {
    await connected(tester);
    await glove.disconnect();
    ble.radio.add(BleStatus.ready);
    await tester.pump(const Duration(minutes: 2));
    expect(ble.connects, 1);
    expect(glove.link, const GloveLink(GloveConnection.disconnected));
  });

  bleTest('căutarea arată doar mănușile, după serviciu sau după nume', (tester) async {
    final found = <String>[];
    GloveScanner(ble).scan().listen((g) => found.add(g.name));
    DiscoveredDevice device(String id, String name, {List<Uuid> services = const []}) =>
        DiscoveredDevice(id: id, name: name, serviceData: const {}, manufacturerData: Uint8List(0), rssi: -60, serviceUuids: services);
    ble.scan
      ..add(device('1', 'Căști'))
      ..add(device('2', 'Manusa-A1F3'))
      ..add(device('3', '', services: [Uuid.parse(GloveContract.serviceUuid)]));
    await tester.pump();
    expect(found, ['Manusa-A1F3', '3']);
  });
}
