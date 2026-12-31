import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;

import '../l10n/messages.dart';
import '../auth/supabase_auth.dart';
import '../core/backend.dart';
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

/// Urcă datele pacientului pe server: la deschidere, la revenirea în aplicație,
/// la 5 secunde după o sesiune sau o schimbare de medicamente, și la cerere.
class SyncController extends Notifier<SyncStatus> {
  Timer? _debounce;
  int? _sentThreshold;
  int _generation = 0;
  bool _resyncQueued = false;

  @override
  SyncStatus build() {
    final user = ref.watch(authProvider);
    // O operație începută în alt cont nu actualizează starea contului nou.
    _generation++;
    _sentThreshold = null;
    _resyncQueued = false;
    _debounce?.cancel();
    ref.onDispose(() {
      _generation++;
      _debounce?.cancel();
    });
    if (!Backend.enabled || user == null || !user.isPatient || user.isDemo) return const SyncStatus();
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
    _debounce = Timer(after, syncNow);
  }

  Future<void> syncNow() async {
    final user = ref.read(authProvider);
    if (!state.enabled || user == null) return;
    if (state.running) {
      _resyncQueued = true;
      return;
    }
    final generation = _generation;
    _resyncQueued = false;
    state = state.copyWith(running: true);
    final service = SyncService(ref.read(databaseProvider).raw, SupabaseRemoteStore(Supabase.instance.client), userId: user.id);
    try {
      final threshold = ref.read(settingsProvider).alertThreshold;
      await service.push(threshold: threshold == _sentThreshold ? null : threshold);
      final pending = await service.pending();
      if (generation != _generation || !ref.mounted) return;
      _sentThreshold = threshold;
      state = state.copyWith(running: false, lastSync: DateTime.now(), pending: pending, clearError: true);
      if (_resyncQueued) {
        _resyncQueued = false;
        schedule(const Duration(seconds: 1));
      }
    } catch (e) {
      if (generation != _generation || !ref.mounted) return;
      final pending = await service.pending();
      if (generation != _generation || !ref.mounted) return;
      state = state.copyWith(running: false, pending: pending, error: authMessage(e));
    }
  }
}

final syncProvider = NotifierProvider<SyncController, SyncStatus>(SyncController.new);
