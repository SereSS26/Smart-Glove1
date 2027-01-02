import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;

import '../l10n/messages.dart';
import '../auth/supabase_auth.dart';
import '../core/backend.dart';
import '../core/contract.dart';
import '../core/format.dart';
import '../data/sync/remote_store.dart';
import '../data/sync/sync_service.dart';
import 'motor_state_provider.dart';
import 'providers.dart';
import 'reminder_providers.dart';

/// Starea sincronizării, pentru rândul din Setări.
class SyncStatus {
  const SyncStatus({this.enabled = false, this.running = false, this.lastSync, this.pending = 0, this.error});

  /// Fals fără server sau pentru medic (medicul doar citește).
  final bool enabled;
  final bool running;
  final DateTime? lastSync;
  final int pending;
  final String? error;

  SyncStatus copyWith({bool? running, DateTime? lastSync, int? pending, String? error, bool clearError = false}) => SyncStatus(
    enabled: enabled,
    running: running ?? this.running,
    lastSync: lastSync ?? this.lastSync,
    pending: pending ?? this.pending,
    error: clearError ? null : (error ?? this.error),
  );

  /// „Sincronizat la 14:05”, „3 elemente așteaptă internet”…
  String get label {
    if (running) return tr('Se sincronizează…');
    final waiting = pending == 0
        ? null
        : (pending == 1 ? tr('un element așteaptă să urce') : tr('{0} elemente așteaptă să urce', [pending]));
    if (error != null) return waiting == null ? tr('Nu s-a putut sincroniza') : tr('Fără internet · {0}', [waiting]);
    if (waiting != null) return waiting;
    return lastSync == null ? tr('Totul e salvat în cont') : tr('Sincronizat la {0}', [Fmt.time(lastSync!)]);
  }
}

/// Serverul contului; null când aplicația n-are server (de exemplu în teste).
final remoteStoreProvider = Provider<RemoteStore?>((_) => Backend.enabled ? SupabaseRemoteStore(Supabase.instance.client) : null);

/// Ține datele pacientului la fel pe telefon și în cont. La deschidere, la revenirea în aplicație și la cerere: urcă ce e
/// nou aici și aduce ce lipsește. La 5 secunde după o sesiune sau o schimbare de medicamente: doar urcă.
class SyncController extends Notifier<SyncStatus> {
  Timer? _debounce;
  int _generation = 0;
  bool _resyncQueued = false;

  /// La următoarea sincronizare se aduc și datele din cont.
  bool _bring = true;

  @override
  SyncStatus build() {
    final user = ref.watch(authProvider);
    // O operație începută în alt cont nu actualizează starea contului nou.
    _generation++;
    _resyncQueued = false;
    _debounce?.cancel();
    ref.onDispose(() {
      _generation++;
      _debounce?.cancel();
    });
    if (ref.watch(remoteStoreProvider) == null || user == null || !user.isPatient || user.isDemo) return const SyncStatus();
    ref.listen(historyProvider, (_, _) => schedule());
    ref.listen(medsVersionProvider, (_, _) => schedule());
    ref.listen(motorStateProvider, (_, _) => schedule());
    ref.listen(settingsProvider.select((s) => s.alertThreshold), (_, _) => schedule());
    Future(syncNow);
    return const SyncStatus(enabled: true);
  }

  void schedule([Duration after = const Duration(seconds: 5)]) {
    if (!state.enabled) return;
    _debounce?.cancel();
    _debounce = Timer(after, _sync);
  }

  Future<void> syncNow() {
    _bring = true;
    return _sync();
  }

  Future<void> _sync() async {
    final user = ref.read(authProvider), remote = ref.read(remoteStoreProvider);
    if (!state.enabled || user == null || remote == null) return;
    if (state.running) {
      _resyncQueued = true;
      return;
    }
    final generation = _generation, bring = _bring;
    bool left() => generation != _generation || !ref.mounted;
    _resyncQueued = _bring = false;
    state = state.copyWith(running: true);
    final service = SyncService(ref.read(databaseProvider).raw, remote, userId: user.id);
    try {
      final sent = await service.push();
      if (left()) return;
      await _syncThreshold(service, left);
      final added = bring ? await service.pull(stop: left) : 0;
      final pending = await service.pending();
      if (left()) return;
      if (sent.medicationsHere + added > 0) _showNew();
      state = state.copyWith(running: false, lastSync: DateTime.now(), pending: pending, clearError: true);
      if (_resyncQueued) {
        _resyncQueued = false;
        schedule(const Duration(seconds: 1));
      }
    } catch (e) {
      if (left()) return;
      final pending = await service.pending();
      if (left()) return;
      if (bring) {
        // O parte a ajuns deja pe telefon; restul vine data viitoare.
        _bring = true;
        _showNew();
      }
      state = state.copyWith(running: false, pending: pending, error: authMessage(e));
    }
  }

  Future<void> _syncThreshold(SyncService service, bool Function() left) async {
    final here = ref.read(settingsProvider).alertThreshold;
    final value = await service.syncThreshold(here);
    // Schimbat de om chiar acum: urcă la sincronizarea următoare.
    if (left() || value == here || ref.read(settingsProvider).alertThreshold != here) return;
    ref.read(settingsProvider.notifier).update((s) => s.copyWith(alertThreshold: value));
    await ref.read(gloveSourceProvider).send(ControlCommand.alertThreshold, value);
  }

  /// Ce a venit din cont apare pe ecrane și sună la orele lui.
  void _showNew() {
    ref.invalidate(historyProvider);
    unawaited(ref.read(motorStateProvider.notifier).reload());
    final reminders = ref.read(remindersActionsProvider)..refresh();
    unawaited(reminders.reschedule());
  }
}

final syncProvider = NotifierProvider<SyncController, SyncStatus>(SyncController.new);
