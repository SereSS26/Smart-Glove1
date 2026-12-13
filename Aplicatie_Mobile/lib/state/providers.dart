import 'dart:async';

import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;
import 'package:wakelock_plus/wakelock_plus.dart';

import '../auth/auth.dart';
import '../auth/password_recovery.dart';
import '../auth/supabase_auth.dart';
import '../core/backend.dart';
import '../core/contract.dart';
import '../core/glove_source.dart';
import '../core/live_packet.dart';
import '../data/ble_glove.dart';
import '../data/db/app_database.dart';
import '../data/db/models.dart';
import '../data/settings_store.dart';
import '../data/simulated_glove.dart';
import '../data/usb_glove.dart';
import '../services/alert_monitor.dart';
import '../services/biometric_auth.dart';
import '../services/notification_service.dart';
import '../services/share_origin.dart';

// Furnizate din main.dart, după ce sunt deschise.
final prefsProvider = Provider<SharedPreferences>((_) => throw UnimplementedError('Se setează în main.dart'));
final databaseProvider = Provider<AppDatabase>((_) => throw UnimplementedError('Se setează în main.dart'));
final notificationsProvider = Provider<NotificationService>((_) => NotificationService());

final bleProvider = Provider<FlutterReactiveBle>((_) => FlutterReactiveBle());
final scannerProvider = Provider<GloveScanner>((ref) => GloveScanner(ref.watch(bleProvider)));

// ---- Cont ----

final authRepositoryProvider = Provider<AuthRepository>(
  (ref) => Backend.enabled ? SupabaseAuth(Supabase.instance.client, ref.watch(prefsProvider)) : HardcodedAuth(ref.watch(prefsProvider)),
);

/// Contul autentificat; null = ecranul de autentificare.
class AuthNotifier extends Notifier<AppUser?> {
  @override
  AppUser? build() {
    final repo = ref.watch(authRepositoryProvider);
    // O sesiune de recuperare nu este sesiunea veche memorată. Restaurarea
    // ar putea chiar s-o închidă dacă „Ține-mă minte” era oprit data trecută.
    final recovery = ref.watch(passwordRecoveryBootstrapProvider);
    return _attach(recovery?.pending == true ? null : repo.restore());
  }

  AuthRepository get _repo => ref.read(authRepositoryProvider);

  Future<void> signIn(String email, String password, {bool remember = true}) async {
    final user = await _repo.signIn(email, password, remember: remember);
    ref.read(biometricUnlockedProvider.notifier).unlock();
    state = _attach(user);
  }

  Future<void> signUp({required String name, int? age, String diagnosis = '', required String email, required String password}) async {
    final user = await _repo.signUp(name: name, age: age, diagnosis: diagnosis, email: email, password: password);
    ref.read(biometricUnlockedProvider.notifier).unlock();
    state = _attach(user);
  }

  Future<void> sendResetLink(String email) => _repo.sendResetLink(email);

  /// Parola nouă, după linkul din e-mail. Închide ecranul „Parolă nouă” și intră în cont.
  Future<void> setNewPassword(String password) async {
    final user = await _repo.setNewPassword(password);
    ref.read(passwordRecoveryProvider.notifier).done();
    ref.read(biometricUnlockedProvider.notifier).unlock();
    state = _attach(user);
  }

  Future<void> signOut() async {
    if (ref.read(sessionProvider) != null) {
      await ref.read(sessionProvider.notifier).stop();
    }
    final notes = ref.read(notificationsProvider);
    if (notes.ready) {
      await notes.cancelAll();
    }
    await _repo.signOut();
    unawaited(cleanTempExports());
    ref.read(biometricUnlockedProvider.notifier).lock();
    state = _attach(null);
  }

  /// Baza de pe telefon lucrează cu datele contului curent. Primul pacient care intră cu un cont
  /// de pe server preia datele vechi de pe telefon (cele ale contului demo „p-ion”), o singură dată.
  AppUser? _attach(AppUser? user) {
    final db = ref.read(databaseProvider);
    db.userId = user?.id ?? AppDatabase.localPatient;
    if (user != null && !user.isDoctor && user.id != AppDatabase.localPatient) {
      final prefs = ref.read(prefsProvider);
      if (prefs.getBool(_legacyKey) != true) {
        Future(() async {
          await prefs.setBool(_legacyKey, true);
          await db.claimLegacy(user.id);
        });
      }
    }
    return user;
  }

  static const _legacyKey = 'db.legacyClaimed';
}

final authProvider = NotifierProvider<AuthNotifier, AppUser?>(AuthNotifier.new);

/// Evenimente capturate la inițializare, înainte de construirea primului ecran.
final passwordRecoveryBootstrapProvider = Provider<PasswordRecoveryTracker?>((ref) => null);

/// Adevărat cât timp aplicația a fost deschisă din linkul de resetare și așteaptă parola nouă.
class PasswordRecovery extends Notifier<bool> {
  @override
  bool build() {
    final bootstrap = ref.watch(passwordRecoveryBootstrapProvider);
    if (bootstrap != null) {
      final sub = bootstrap.changes.listen((pending) => state = pending);
      ref.onDispose(sub.cancel);
      return bootstrap.pending;
    }
    final sub = ref.watch(authRepositoryProvider).passwordRecovery.listen((_) => state = true, onError: (Object _, StackTrace _) {});
    ref.onDispose(sub.cancel);
    return false;
  }

  void done() {
    ref.read(passwordRecoveryBootstrapProvider)?.complete();
    state = false;
  }
}

final passwordRecoveryProvider = NotifierProvider<PasswordRecovery, bool>(PasswordRecovery.new);

// ---- Setări ----

class SettingsNotifier extends Notifier<AppSettings> {
  late SettingsStore _store;

  @override
  AppSettings build() {
    _store = SettingsStore(ref.watch(prefsProvider));
    return _store.load();
  }

  void update(AppSettings Function(AppSettings s) change) {
    state = change(state);
    _store.save(state);
  }
}

final settingsProvider = NotifierProvider<SettingsNotifier, AppSettings>(SettingsNotifier.new);

// ---- Mănușa ----

/// Mănușa curentă, după sursa aleasă: simulată, prin USB (puntea de pe calculator) sau prin Bluetooth.
/// Când se schimbă sursa, cea veche se închide și se creează una nouă.
final gloveSourceProvider = Provider<GloveSource>((ref) {
  final kind = ref.watch(settingsProvider.select((s) => s.source));
  // Pe Wi-Fi, alegerea altei mănuși din rețea pornește o legătură nouă.
  ref.watch(settingsProvider.select((s) => s.source == DataSource.wifi ? s.wifiHost : null));
  final settings = ref.read(settingsProvider);
  final GloveSource source = switch (kind) {
    DataSource.demo => SimulatedGlove(),
    DataSource.usb => UsbGlove(),
    DataSource.ble => BleGlove(ref.read(bleProvider)),
    DataSource.wifi => UsbGlove.wifi(settings.wifiHost ?? '', name: settings.wifiName),
  };
  ref.onDispose(source.dispose);
  switch (kind) {
    case DataSource.demo:
    case DataSource.usb:
      source.connect(kind.name);
    case DataSource.wifi:
      // Se leagă singură de mănușa găsită ultima dată în rețea.
      if (settings.wifiHost != null) source.connect(settings.wifiHost!);
    case DataSource.ble:
      // Se reconectează singură la ultima mănușă folosită.
      if (settings.lastDeviceId != null) source.connect(settings.lastDeviceId!, name: settings.lastDeviceName);
  }
  return source;
});

final connectionProvider = StreamProvider<GloveConnection>((ref) => ref.watch(gloveSourceProvider).connection);

/// Ce arată ecranul Live: ultimul pachet, dacă datele sunt vechi și ultimele 30 s de indice.
class LiveState {
  const LiveState({this.packet, this.receivedAt, this.stale = true, this.history = const [], this.fingerHistory = const []});

  final LivePacket? packet;
  final DateTime? receivedAt;

  /// Adevărat dacă n-a venit niciun pachet în ultimele 2 secunde: valorile nu se arată ca live.
  final bool stale;
  final List<double> history;

  /// Ultimele 30 s ale degetelor, câte o listă pe pachet (null = deget necalibrat).
  final List<List<int?>> fingerHistory;

  static const historyLength = 30 * GloveContract.packetsPerSecond;
  static const staleAfter = Duration(seconds: 2);
}

class LiveNotifier extends Notifier<LiveState> {
  @override
  LiveState build() {
    final source = ref.watch(gloveSourceProvider);
    final sub = source.packets.listen(_onPacket);
    final timer = Timer.periodic(const Duration(milliseconds: 500), (_) => _checkStale());
    ref.onDispose(() {
      sub.cancel();
      timer.cancel();
    });
    return const LiveState();
  }

  void _onPacket(LivePacket p) {
    final history = [...state.history, p.tremorIndex.toDouble()];
    if (history.length > LiveState.historyLength) history.removeRange(0, history.length - LiveState.historyLength);
    final fingers = [...state.fingerHistory, p.fingers];
    if (fingers.length > LiveState.historyLength) fingers.removeRange(0, fingers.length - LiveState.historyLength);
    state = LiveState(packet: p, receivedAt: DateTime.now(), stale: false, history: history, fingerHistory: fingers);
  }

  void _checkStale() {
    final at = state.receivedAt;
    if (!state.stale && at != null && DateTime.now().difference(at) > LiveState.staleAfter) {
      state = LiveState(packet: state.packet, receivedAt: at, stale: true, history: state.history, fingerHistory: state.fingerHistory);
    }
  }
}

final liveProvider = NotifierProvider<LiveNotifier, LiveState>(LiveNotifier.new);

// ---- Istoric ----

/// Sesiunile încheiate: în modul demonstrativ doar cele simulate, altfel doar cele reale.
/// Urmărește și contul curent, ca la schimbarea utilizatorului să nu rămână sesiunile vechi în cache.
final historyProvider = FutureProvider<List<SessionRecord>>((ref) {
  ref.watch(authProvider);
  final demo = ref.watch(settingsProvider.select((s) => s.demoMode));
  return ref.watch(databaseProvider).sessions(simulated: demo, limit: 1000);
});

// ---- Sesiunea în curs ----

class ActiveSession {
  const ActiveSession({required this.id, required this.startedAt, required this.activity, required this.notes, required this.marks});

  final int id;
  final DateTime startedAt;
  final HandState activity;
  final List<String> notes;
  final int marks;

  ActiveSession copyWith({HandState? activity, List<String>? notes, int? marks}) => ActiveSession(
    id: id,
    startedAt: startedAt,
    activity: activity ?? this.activity,
    notes: notes ?? this.notes,
    marks: marks ?? this.marks,
  );
}

class SessionNotifier extends Notifier<ActiveSession?> {
  Timer? _timer;
  final _pending = <SampleRecord>[];

  AppDatabase get _db => ref.read(databaseProvider);

  @override
  ActiveSession? build() {
    ref.onDispose(() => _timer?.cancel());
    return null;
  }

  Future<void> start() async {
    if (state != null) return;
    final now = DateTime.now();
    final simulated = ref.read(settingsProvider).demoMode;
    final id = await _db.startSession(at: now, activity: HandState.rest, simulated: simulated);
    state = ActiveSession(id: id, startedAt: now, activity: HandState.rest, notes: const [], marks: 0);
    await ref.read(gloveSourceProvider).send(ControlCommand.startSession);
    await _wakelock(true);
    // Un eșantion pe secundă; se scriu în bază câte 10 deodată.
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _sample());
  }

  void _sample() {
    final s = state;
    final live = ref.read(liveProvider);
    final p = live.packet;
    if (s == null || p == null || live.stale) return;
    _pending.add(
      SampleRecord(
        at: DateTime.now(),
        frequency: p.frequencyHz,
        rms: p.rmsDps,
        index: p.tremorIndex,
        state: s.activity,
        fingers: p.fingers,
      ),
    );
    if (_pending.length >= 10) _flush();
  }

  Future<void> _flush() async {
    final s = state;
    if (s == null || _pending.isEmpty) return;
    final batch = [..._pending];
    _pending.clear();
    await _db.addSamples(s.id, batch);
  }

  void setActivity(HandState activity) => state = state?.copyWith(activity: activity);

  Future<void> addNote(String text) async {
    final s = state;
    final note = text.trim();
    if (s == null || note.isEmpty) return;
    final notes = [...s.notes, note];
    state = s.copyWith(notes: notes);
    await _db.setNote(s.id, notes.join('; '));
    await _db.addEvent(s.id, EventRecord(at: DateTime.now(), kind: EventKind.note, text: note));
  }

  Future<void> mark() async {
    final s = state;
    if (s == null) return;
    state = s.copyWith(marks: s.marks + 1);
    await _db.addEvent(s.id, EventRecord(at: DateTime.now(), kind: EventKind.mark));
  }

  /// Folosit de alerte: se salvează doar dacă există o sesiune în curs.
  Future<void> logAlert(int index) async {
    final s = state;
    if (s == null) return;
    await _db.addEvent(s.id, EventRecord(at: DateTime.now(), kind: EventKind.alert, text: 'indice $index'));
  }

  Future<SessionRecord?> stop() async {
    final s = state;
    if (s == null) return null;
    _timer?.cancel();
    await _flush();
    final record = await _db.finishSession(s.id, at: DateTime.now());
    try {
      await ref.read(gloveSourceProvider).send(ControlCommand.stopSession);
    } catch (_) {}
    await _wakelock(false);
    state = null;
    ref.invalidate(historyProvider);
    return record;
  }

  Future<void> _wakelock(bool on) async {
    try {
      on ? await WakelockPlus.enable() : await WakelockPlus.disable();
    } catch (_) {
      // Fără ecran ținut aprins (ex. în teste); sesiunea merge oricum.
    }
  }
}

final sessionProvider = NotifierProvider<SessionNotifier, ActiveSession?>(SessionNotifier.new);

// ---- Alerte ----

/// Urmărește indicele și dă alerta pe telefon: notificare și eveniment în sesiune.
class AlertService {
  AlertService(this._ref);

  final Ref _ref;
  final _monitor = AlertMonitor();
  final _events = StreamController<int>.broadcast();

  /// Indicele la care s-a dat alerta; ecranul principal arată un mesaj.
  Stream<int> get alerts => _events.stream;

  void onLive(LiveState? previous, LiveState next) {
    final p = next.packet;
    if (p == null || next.stale) {
      _monitor.reset();
      return;
    }
    if (identical(p, previous?.packet)) return;
    // O pauză fără pachete nu dovedește că tremorul a rămas continuu peste prag.
    if (previous?.receivedAt != null && next.receivedAt!.difference(previous!.receivedAt!) > LiveState.staleAfter) {
      _monitor.reset();
    }
    final settings = _ref.read(settingsProvider);
    if (!_monitor.onSample(next.receivedAt!, p.tremorIndex, settings.alertThreshold)) return;
    _events.add(p.tremorIndex);
    _ref.read(notificationsProvider).showAlert(index: p.tremorIndex, threshold: settings.alertThreshold);
    _ref.read(sessionProvider.notifier).logAlert(p.tremorIndex);
  }

  void dispose() => _events.close();
}

final alertServiceProvider = Provider<AlertService>((ref) {
  final service = AlertService(ref);
  ref.listen<LiveState>(liveProvider, service.onLive);
  // La fiecare conectare, mănușa primește pragul curent (comanda 6).
  ref.listen<AsyncValue<GloveConnection>>(connectionProvider, (prev, next) {
    if (next.value == GloveConnection.connected && prev?.value != GloveConnection.connected) {
      ref.read(gloveSourceProvider).send(ControlCommand.alertThreshold, ref.read(settingsProvider).alertThreshold);
    }
  });
  ref.onDispose(service.dispose);
  return service;
});
