import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as sb;

import '../core/backend.dart';
import '../l10n/messages.dart';
import '../state/providers.dart';

/// Starea motorie raportată rapid de pacient (corelată cu efectul medicației în Parkinson).
enum MotorStateKind {
  on('on', 'Bine (ON)', 'Bine', 'ON'),
  off('off', 'Rigid / Tremor (OFF)', 'Rigid', 'OFF'),
  dyskinesia('dyskinesia', 'Mișcări involuntare', 'Mișcări', '');

  const MotorStateKind(this.id, this._label, this._shortLabel, this.tag);
  final String id;
  final String _label;
  final String _shortLabel;
  final String tag;

  String get label => tr(_label);
  String get shortLabel => tr(_shortLabel);

  static MotorStateKind? byId(String id) {
    for (final k in values) {
      if (k.id == id) return k;
    }
    return null;
  }
}

class MotorStateEntry {
  const MotorStateEntry({required this.at, required this.kind});

  final DateTime at;
  final MotorStateKind kind;

  Map<String, Object> toJson() => {'at': at.millisecondsSinceEpoch, 'kind': kind.id};

  static MotorStateEntry? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final ms = raw['at'];
    final id = raw['kind'];
    if (ms is! int || id is! String) return null;
    final kind = MotorStateKind.byId(id);
    if (kind == null) return null;
    return MotorStateEntry(at: DateTime.fromMillisecondsSinceEpoch(ms), kind: kind);
  }
}

class MotorStateSummary {
  const MotorStateSummary({required this.onCount, required this.offCount, required this.dyskinesiaCount, this.latest});

  final int onCount;
  final int offCount;
  final int dyskinesiaCount;
  final MotorStateEntry? latest;

  int get total => onCount + offCount + dyskinesiaCount;
  bool get isEmpty => total == 0;
}

class MotorStateStore {
  MotorStateStore(this._prefs, {required this.userId});

  final SharedPreferences _prefs;
  final String userId;

  String get _key => 'motorStates.$userId';

  List<MotorStateEntry> load() {
    final raw = _prefs.getString(_key);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list.map(MotorStateEntry.fromJson).whereType<MotorStateEntry>().toList()..sort((a, b) => b.at.compareTo(a.at));
    } catch (_) {
      return const [];
    }
  }

  Future<List<MotorStateEntry>> add(MotorStateKind kind, {DateTime? at}) async {
    final entry = MotorStateEntry(at: at ?? DateTime.now(), kind: kind);
    final updated = [entry, ...load()].take(200).toList();
    await _prefs.setString(_key, jsonEncode([for (final e in updated) e.toJson()]));
    return updated;
  }

  static MotorStateSummary summarize(List<MotorStateEntry> entries, {DateTime? from, DateTime? to}) {
    var on = 0, off = 0, dysk = 0;
    MotorStateEntry? latest;
    for (final e in entries) {
      if (from != null && e.at.isBefore(from)) continue;
      if (to != null && !e.at.isBefore(to)) continue;
      latest ??= e;
      switch (e.kind) {
        case MotorStateKind.on:
          on++;
        case MotorStateKind.off:
          off++;
        case MotorStateKind.dyskinesia:
          dysk++;
      }
    }
    return MotorStateSummary(onCount: on, offCount: off, dyskinesiaCount: dysk, latest: latest);
  }
}

class MotorStateNotifier extends Notifier<List<MotorStateEntry>> {
  MotorStateStore get _store => MotorStateStore(ref.read(prefsProvider), userId: ref.read(authProvider)?.id ?? 'local');

  @override
  List<MotorStateEntry> build() {
    ref.watch(authProvider);
    return _store.load();
  }

  Future<void> log(MotorStateKind kind) async {
    final now = DateTime.now();
    state = await _store.add(kind, at: now);
    final user = ref.read(authProvider);
    if (Backend.enabled && user != null && !user.isDoctor) {
      unawaited(_pushToCloud(user.id, kind, now));
    }
  }

  Future<void> _pushToCloud(String userId, MotorStateKind kind, DateTime at) async {
    try {
      final client = sb.Supabase.instance.client;
      if (client.auth.currentUser == null) return;
      await client.from('motor_states').insert({
        'user_id': userId,
        'recorded_at': at.toUtc().toIso8601String(),
        'kind': kind.id,
      });
    } catch (_) {
      // Sincronizare best-effort: starea rămâne salvată local chiar fără internet.
    }
  }
}

final motorStateProvider = NotifierProvider<MotorStateNotifier, List<MotorStateEntry>>(MotorStateNotifier.new);
