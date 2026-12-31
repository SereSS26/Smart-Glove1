import 'dart:async';

import 'package:flutter/foundation.dart';

import 'contract.dart';
import 'live_packet.dart';

enum GloveConnection { disconnected, connecting, connected }

/// De ce nu se leagă mănușa sau nu vin date de la ea. Ecranele arată pentru fiecare ce e de făcut.
enum GloveIssue {
  bluetoothOff,
  noPermission,

  /// Android 11 sau mai vechi: Bluetooth-ul caută dispozitive doar cu localizarea pornită.
  locationOff,

  /// Legată, dar telefonul așteaptă acordul pentru asociere.
  waitingForPairing,

  /// Asocierea a fost refuzată sau nu mai e valabilă pe una dintre părți.
  pairingFailed,

  /// Încercările automate s-au oprit: mănușa e închisă, departe sau legată de alt telefon.
  notFound,

  /// Telefonul nu are Bluetooth Low Energy (de exemplu, emulatorul).
  unsupported,
}

/// Starea legăturii cu mănușa, așa cum o vede utilizatorul.
@immutable
class GloveLink {
  const GloveLink(this.connection, {this.issue, this.signal, this.attempt});

  final GloveConnection connection;
  final GloveIssue? issue;

  /// Puterea semnalului în dBm, dacă sursa o măsoară.
  final int? signal;

  /// A câta încercare automată e în curs, de la 1.
  final int? attempt;

  @override
  bool operator ==(Object other) =>
      other is GloveLink && other.connection == connection && other.issue == issue && other.signal == signal && other.attempt == attempt;

  @override
  int get hashCode => Object.hash(connection, issue, signal, attempt);

  @override
  String toString() => 'GloveLink(${connection.name}, ${issue?.name}, signal: $signal, attempt: $attempt)';
}

/// Interfața comună pentru mănușa reală și cea simulată.
/// Ecranele lucrează doar cu ea, deci nu știu de unde vin datele.
abstract class GloveSource {
  final _links = StreamController<GloveLink>.broadcast();
  final _packets = StreamController<LivePacket>.broadcast();
  GloveLink _link = const GloveLink(GloveConnection.disconnected);

  GloveLink get link => _link;

  /// Starea legăturii; fluxul începe cu valoarea de acum.
  Stream<GloveLink> get links => Stream.multi((out) {
    out.add(_link);
    final sub = _links.stream.listen(out.add, onDone: out.close);
    out.onCancel = sub.cancel;
  });

  /// Pachetele Live, de 10 ori pe secundă cât timp e conectată.
  Stream<LivePacket> get packets => _packets.stream;

  /// Numele afișat al mănușii (ex. „Manusa-A1F3”); null dacă nu e aleasă niciuna.
  String? get deviceName;

  bool get isSimulated;

  bool get isDisposed => _links.isClosed;

  Future<void> connect(String deviceId, {String? name});

  /// Încearcă din nou imediat, de exemplu după ce încercările automate s-au oprit.
  Future<void> retry();
  Future<void> disconnect();

  /// Trimite o comandă; `true` doar dacă mănușa a primit-o. Nu aruncă erori.
  Future<bool> send(ControlCommand command, [int value = 0]);

  @protected
  void setLink(GloveLink next) {
    if (next == _link || isDisposed) return;
    _link = next;
    _links.add(next);
  }

  @protected
  void addPacket(LivePacket packet) {
    if (!isDisposed) _packets.add(packet);
  }

  @mustCallSuper
  void dispose() {
    _links.close();
    _packets.close();
  }
}
