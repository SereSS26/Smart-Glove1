import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/db/app_database.dart';
import '../data/motor_state.dart';
import 'providers.dart';

/// Stările ON / OFF notate de pacient, cele mai noi primele. Urcă în cont prin sincronizare.
class MotorStateNotifier extends Notifier<List<MotorStateEntry>> {
  @override
  List<MotorStateEntry> build() {
    final userId = ref.watch(authProvider.select((user) => user?.id));
    if (userId != null) unawaited(_load(userId));
    return const [];
  }

  Future<void> _load(String userId) async {
    final db = ref.read(databaseProvider);
    await _importOld(db, userId);
    final entries = await db.motorStates(userId: userId);
    if (ref.mounted && ref.read(authProvider)?.id == userId) state = entries;
  }

  /// Până la versiunea 0.4 lista stătea în preferințe, necriptată și fără reîncercarea trimiterii.
  Future<void> _importOld(AppDatabase db, String userId) async {
    final prefs = ref.read(prefsProvider);
    final key = 'motorStates.$userId';
    final raw = prefs.getString(key);
    if (raw == null) return;
    try {
      for (final entry in (jsonDecode(raw) as List).map(MotorStateEntry.fromJson).nonNulls) {
        await db.addMotorState(entry, userId: userId, uploaded: true);
      }
    } on FormatException {
      // Listă veche stricată: nu mai e nimic de preluat.
    }
    await prefs.remove(key);
  }

  /// După ce au venit stări din cont, notate pe alt telefon.
  Future<void> reload() async {
    final userId = ref.read(authProvider)?.id;
    if (userId != null) await _load(userId);
  }

  Future<void> log(MotorStateKind kind) async {
    final entry = MotorStateEntry(at: DateTime.now(), kind: kind);
    await ref.read(databaseProvider).addMotorState(entry);
    state = [entry, ...state];
  }
}

final motorStateProvider = NotifierProvider<MotorStateNotifier, List<MotorStateEntry>>(MotorStateNotifier.new);
