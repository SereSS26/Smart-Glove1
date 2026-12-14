import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:manusa_app/data/settings_store.dart';
import 'package:manusa_app/data/wifi_finder.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('răspunsul mănușii la căutare se citește corect', () {
    final g = WifiFinder.parse('MANUSA Manusa-38E0 192.168.1.37');
    expect(g?.name, 'Manusa-38E0');
    expect(g?.host, '192.168.1.37');
    expect(WifiFinder.parse('MANUSA Manusa-38E0', fallbackHost: '10.0.0.5')?.host, '10.0.0.5');
    expect(WifiFinder.parse('altceva 1.2.3.4'), isNull);
    expect(WifiFinder.parse('MANUSA x nu-e-adresa'), isNull);
  });

  test('descoperirea TCP confirmă un pachet Live valid de la mănușă', () async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final clients = <Socket>[];
    server.listen((client) {
      clients.add(client);
      client.write('# ESP32\nP 0102\nP 015040ffffffcc01d2043a00ff03\n');
    });
    final glove = await WifiFinder.probeHost('127.0.0.1', port: server.port);
    expect(glove?.host, '127.0.0.1');
    for (final client in clients) {
      client.destroy();
    }
    await server.close();
  });

  test('descoperirea TCP ignoră un alt serviciu de pe același port', () async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final clients = <Socket>[];
    server.listen((client) {
      clients.add(client);
      client.write('HTTP/1.1 200 OK\n');
    });
    expect(await WifiFinder.probeHost('127.0.0.1', port: server.port, timeout: const Duration(milliseconds: 100)), isNull);
    for (final client in clients) {
      client.destroy();
    }
    await server.close();
  });

  test('adresa scrisă de mână trebuie să fie IPv4, iar adresa AP directă este validă', () {
    expect(WifiFinder.isValidHost(' 192.168.1.37 '), isTrue);
    expect(WifiFinder.isValidHost(WifiFinder.apHost), isTrue);
    expect(WifiFinder.isPrivate(WifiFinder.apHost), isTrue);
    expect(WifiFinder.apPassword.length, greaterThanOrEqualTo(8));
    expect(WifiFinder.isValidHost('192.168.1'), isFalse);
    expect(WifiFinder.isValidHost('manusa.local'), isFalse);
  });

  test('Bluetooth și Wi-Fi sunt ambele disponibile pe Android, iar adresa rămâne ținută minte', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    SharedPreferences.setMockInitialValues({'dataSource': DataSource.ble.index});
    final store = SettingsStore(await SharedPreferences.getInstance());
    final s = store.load();
    expect(s.source, DataSource.ble);
    await store.save(s.copyWith(source: DataSource.wifi, wifiHost: '192.168.1.37', wifiName: 'Manusa-38E0'));
    final again = store.load();
    expect(again.wifiHost, '192.168.1.37');
    expect(again.wifiName, 'Manusa-38E0');
    expect(DataSource.realGlove, DataSource.wifi);
    expect(DataSource.visible, [DataSource.ble, DataSource.wifi, DataSource.demo, DataSource.usb]);
    await store.save(s.copyWith(source: DataSource.usb));
    expect(store.load().source, DataSource.usb);
  });

  test('pe iPhone nu există USB: rămân Bluetooth, Wi-Fi și Demo, iar USB salvat trece pe Wi-Fi', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    expect(DataSource.visible, [DataSource.ble, DataSource.wifi, DataSource.demo]);
    expect(DataSource.realGlove, DataSource.wifi);
    SharedPreferences.setMockInitialValues({'dataSource': DataSource.usb.index});
    expect(SettingsStore(await SharedPreferences.getInstance()).load().source, DataSource.wifi);
  });

  test('căutarea directă încearcă toată rețeaua /24, fără adresa telefonului', () {
    final hosts = WifiFinder.scanHosts('192.168.1.37');
    expect(hosts, hasLength(253));
    expect(hosts.first, '192.168.1.1');
    expect(hosts.last, '192.168.1.254');
    expect(hosts.contains('192.168.1.37'), isFalse);
    expect(WifiFinder.isPrivate('192.168.1.37'), isTrue);
    expect(WifiFinder.isPrivate('172.20.10.2'), isTrue); // hotspotul iPhone-ului
    expect(WifiFinder.isPrivate('8.8.8.8'), isFalse);
  });
}
