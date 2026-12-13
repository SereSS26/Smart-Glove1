import 'dart:convert';
import 'dart:io';

import '../core/contract.dart';
import '../core/live_packet.dart';

/// O mănușă găsită în rețea: numele (ex. Manusa-38E0) și adresa ei.
class WifiGlove {
  const WifiGlove(this.name, this.host);
  final String name;
  final String host;
}

/// Caută mănușile din rețeaua locală: trimite „MANUSA?” către toată rețeaua (UDP 8766),
/// iar fiecare mănușă răspunde `MANUSA nume adresă`. Dacă nu răspunde nimeni, încearcă direct
/// portul mănușii (TCP 8765) la fiecare adresă din rețea.
/// În emulator căutarea nu primește răspuns (rețeaua emulatorului e izolată): acolo adresa se scrie de mână.
class WifiFinder {
  static const port = 8766;

  /// Portul serverului TCP al mănușii (același protocol ca puntea USB).
  static const tcpPort = 8765;

  /// Adresa fixă a mănușii când pornește propria rețea Wi-Fi (Access Point, fără router).
  static const apHost = '192.168.4.1';

  /// Formatul parolei unice a rețelei proprii a mănușii (Access Point, derivată din codul „Manusa-XXXX”).
  static const apPassword = r'manusa-xxxx';

  /// Caută întâi prin mesajul trimis la toată rețeaua; dacă nu răspunde nimeni, verifică
  /// adresa directă AP (`192.168.4.1`) și apoi încearcă portul mănușii la fiecare adresă din
  /// rețeaua telefonului. A doua cale merge și pe iPhone, unde broadcast-ul UDP poate fi blocat.
  static Future<List<WifiGlove>> find({Duration timeout = const Duration(seconds: 2)}) async {
    final byBroadcast = await _findByBroadcast(timeout);
    if (byBroadcast.isNotEmpty) return byBroadcast;
    final directAp = await probeHost(apHost, timeout: const Duration(milliseconds: 500));
    if (directAp != null) return [directAp];
    return _findByScan();
  }

  static Future<List<WifiGlove>> _findByBroadcast(Duration timeout) async {
    final found = <String, WifiGlove>{};
    RawDatagramSocket? socket;
    try {
      socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      socket.broadcastEnabled = true;
      socket.listen((event) {
        if (event != RawSocketEvent.read) return;
        final d = socket!.receive();
        if (d == null) return;
        final sender = d.address.address;
        if (!isPrivate(sender)) return;
        final parsed = parse(utf8.decode(d.data, allowMalformed: true), fallbackHost: sender);
        if (parsed != null) found[sender] = WifiGlove(parsed.name, sender);
      });
      final query = utf8.encode('MANUSA?');
      for (var i = 0; i < 3; i++) {
        socket.send(query, InternetAddress('255.255.255.255'), port);
        await Future<void>.delayed(timeout ~/ 3);
      }
    } on SocketException {
      // Fără rețea sau fără voie să trimită către toată rețeaua (iPhone): lista rămâne goală.
    } on OSError {
      // La fel, pe unele telefoane eroarea vine ca OSError.
    } finally {
      socket?.close();
    }
    return found.values.toList();
  }

  /// Încearcă portul [tcpPort] la toate adresele din rețeaua /24 a telefonului, câte 64 deodată.
  static Future<List<WifiGlove>> _findByScan({Duration perHost = const Duration(milliseconds: 400)}) async {
    final own = await localIPv4();
    if (own.isEmpty) return const [];
    final found = <String, WifiGlove>{};
    for (final ip in own) {
      final hosts = scanHosts(ip);
      for (var i = 0; i < hosts.length; i += 64) {
        await Future.wait([
          for (final h in hosts.skip(i).take(64))
            probeHost(h, timeout: perHost).then((glove) {
              if (glove != null) found[h] = glove;
            }),
        ]);
      }
    }
    return found.values.toList();
  }

  /// Un port deschis nu dovedește că dispozitivul este o mănușă.
  /// Acceptă adresa numai după un pachet Live v1 valid, fără a trimite comenzi.
  static Future<WifiGlove?> probeHost(String host, {int port = tcpPort, Duration timeout = const Duration(milliseconds: 400)}) async {
    Socket? socket;
    try {
      socket = await Socket.connect(host, port, timeout: timeout);
      await utf8.decoder.bind(socket).transform(const LineSplitter()).firstWhere(_isLiveLine).timeout(timeout);
      return WifiGlove('Mănușa ($host)', host);
    } catch (_) {
      return null;
    } finally {
      socket?.destroy();
    }
  }

  static bool _isLiveLine(String line) {
    if (!line.startsWith('P ')) return false;
    final hex = line.substring(2).trim();
    if (hex.length != GloveContract.livePacketLength * 2) return false;
    try {
      LivePacket.decode([for (var i = 0; i < hex.length; i += 2) int.parse(hex.substring(i, i + 2), radix: 16)]);
      return true;
    } on FormatException {
      return false;
    }
  }

  /// Adresele IPv4 private ale telefonului (Wi-Fi sau hotspot), fără cele de buclă locală.
  static Future<List<String>> localIPv4() async {
    try {
      final list = await NetworkInterface.list(type: InternetAddressType.IPv4);
      return [
        for (final i in list)
          for (final a in i.addresses)
            if (!a.isLoopback && isPrivate(a.address)) a.address,
      ];
    } catch (_) {
      return const [];
    }
  }

  /// 192.168.x.x, 10.x.x.x, 172.16–31.x.x.
  static bool isPrivate(String ip) {
    final p = ip.split('.').map(int.tryParse).toList();
    if (p.length != 4 || p.any((x) => x == null)) return false;
    return p[0] == 10 || (p[0] == 192 && p[1] == 168) || (p[0] == 172 && p[1]! >= 16 && p[1]! <= 31);
  }

  /// Celelalte 253 de adrese din rețeaua /24 a lui [own] (fără ea, fără .0 și .255).
  static List<String> scanHosts(String own) {
    final p = own.split('.');
    final prefix = '${p[0]}.${p[1]}.${p[2]}';
    return [
      for (var i = 1; i < 255; i++)
        if ('$prefix.$i' != own) '$prefix.$i',
    ];
  }

  /// „MANUSA Manusa-38E0 192.168.1.37” → mănușa; orice altceva → null.
  static WifiGlove? parse(String reply, {String? fallbackHost}) {
    final parts = reply.trim().split(RegExp(r'\s+'));
    if (parts.length < 2 || parts.first != 'MANUSA') return null;
    final host = parts.length >= 3 ? parts[2] : fallbackHost;
    if (host == null || InternetAddress.tryParse(host) == null || !isPrivate(host)) return null;
    return WifiGlove(parts[1], host);
  }

  /// O adresă scrisă de mână e bună dacă e un IPv4 (ex. 192.168.1.37).
  static bool isValidHost(String host) {
    final a = InternetAddress.tryParse(host.trim());
    return a != null && a.type == InternetAddressType.IPv4;
  }
}
