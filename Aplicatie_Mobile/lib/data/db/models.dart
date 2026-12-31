import 'dart:convert';

import '../../core/contract.dart';
import '../../core/tests.dart';
import '../../l10n/messages.dart';

/// Felul sesiunii: înregistrare liberă, evaluarea completă (4 teste) sau un singur test.
enum SessionKind { free, assessment, test }

/// O sesiune înregistrată.
class SessionRecord {
  const SessionRecord({
    required this.id,
    required this.startedAt,
    required this.endedAt,
    required this.activity,
    required this.note,
    required this.avgFrequency,
    required this.avgIndex,
    required this.maxIndex,
    required this.alertCount,
    required this.simulated,
    this.kind = SessionKind.free,
    this.test,
    this.remoteId,
  });

  final int id;

  /// Id-ul de pe server, la sesiunile citite de medic; null la cele de pe acest telefon.
  final String? remoteId;
  final DateTime startedAt;
  final DateTime? endedAt;

  /// Activitatea aleasă cel mai mult timp în sesiune.
  final HandState activity;
  final String note;

  /// Media frecvenței doar pe secundele cu tremor; null dacă n-a fost tremor.
  final double? avgFrequency;
  final int avgIndex;
  final int maxIndex;
  final int alertCount;
  final bool simulated;
  final SessionKind kind;

  /// Ce test a fost, la [SessionKind.test]; null dacă nu se știe.
  final TestKind? test;

  String get title => switch (kind) {
    SessionKind.assessment => tr('Evaluare completă'),
    SessionKind.test => test?.title ?? tr('Test'),
    SessionKind.free => tr('Înregistrare liberă'),
  };

  /// `false` la testele făcute doar cu telefonul: nu au frecvență, eșantioane și nici o stare a mâinii.
  bool get usesGlove => test?.needsGlove ?? true;

  /// La tapping se numără atingeri, deci nu există un indice de tremor.
  bool get hasIndex => !(test?.isTapping ?? false);

  Duration get duration => (endedAt ?? DateTime.now()).difference(startedAt);

  factory SessionRecord.fromRow(Map<String, Object?> r) => SessionRecord(
    id: r['id']! as int,
    startedAt: DateTime.fromMillisecondsSinceEpoch(r['started_at']! as int),
    endedAt: r['ended_at'] == null ? null : DateTime.fromMillisecondsSinceEpoch(r['ended_at']! as int),
    activity: HandState.fromCode(r['activity']! as int),
    note: r['note']! as String,
    avgFrequency: (r['avg_freq'] as num?)?.toDouble(),
    avgIndex: r['avg_index']! as int,
    maxIndex: r['max_index']! as int,
    alertCount: r['alert_count']! as int,
    simulated: (r['simulated']! as int) == 1,
    kind: SessionKind.values.asNameMap()[r['kind'] as String? ?? 'free'] ?? SessionKind.free,
    test: TestKind.byId(r['test'] as String? ?? ''),
  );
}

/// Un eșantion pe secundă dintr-o sesiune.
class SampleRecord {
  const SampleRecord({
    required this.at,
    required this.frequency,
    required this.rms,
    required this.index,
    required this.state,
    required this.fingers,
  });

  final DateTime at;
  final double frequency;
  final double rms;
  final int index;
  final HandState state;
  final List<int?> fingers;

  Map<String, Object?> toRow(int sessionId) => {
    'session_id': sessionId,
    't': at.millisecondsSinceEpoch,
    'freq': frequency,
    'rms': rms,
    'idx': index,
    'state': state.code,
    for (var i = 0; i < fingers.length; i++) 'f${i + 1}': fingers[i],
  };

  factory SampleRecord.fromRow(Map<String, Object?> r) => SampleRecord(
    at: DateTime.fromMillisecondsSinceEpoch(r['t']! as int),
    frequency: (r['freq']! as num).toDouble(),
    rms: (r['rms']! as num).toDouble(),
    index: r['idx']! as int,
    state: HandState.fromCode(r['state']! as int),
    fingers: [for (var i = 1; i <= GloveContract.fingerCount; i++) r['f$i'] as int?],
  );
}

enum EventKind { alert, mark, note }

/// O alertă, un moment marcat sau o notă din timpul sesiunii.
class EventRecord {
  const EventRecord({required this.at, required this.kind, this.text = ''});

  final DateTime at;
  final EventKind kind;
  final String text;

  factory EventRecord.fromRow(Map<String, Object?> r) => EventRecord(
    at: DateTime.fromMillisecondsSinceEpoch(r['t']! as int),
    kind: EventKind.values.byName(r['kind']! as String),
    text: r['text']! as String,
  );
}

/// Rezultatul unui test: [value] e indicele mediu (teste de tremor) sau atingerile pe secundă (tapping).
class TestResultRecord {
  const TestResultRecord({
    required this.test,
    required this.startedAt,
    required this.endedAt,
    required this.value,
    this.metrics = const {},
    this.trace = const [],
    this.sessionId,
  });

  /// Sesiunea din telefon în care s-a făcut testul; null = încă nesalvat sau citit de pe server.
  final int? sessionId;
  final String test;
  final DateTime startedAt;
  final DateTime endedAt;
  final double value;
  final Map<String, num> metrics;

  /// Semnalul brut al testului (ex. degetul la 10/s pentru tapping), pentru grafic.
  final List<num> trace;

  Map<String, Object?> toRow(int sessionId) => {
    'session_id': sessionId,
    'test': test,
    'started_at': startedAt.millisecondsSinceEpoch,
    'ended_at': endedAt.millisecondsSinceEpoch,
    'value': value,
    'metrics': jsonEncode(metrics),
    'trace': jsonEncode(trace),
  };

  /// Un rând citit de medic de pe server. Pacientul scrie singur `metrics` și `trace`, deci se iau doar numerele.
  factory TestResultRecord.fromServer(Map<String, dynamic> r) => TestResultRecord(
    test: r['test'] as String,
    startedAt: DateTime.parse(r['started_at'] as String).toLocal(),
    endedAt: DateTime.parse(r['ended_at'] as String).toLocal(),
    value: (r['value'] as num).toDouble(),
    metrics: {
      if (r['metrics'] case final Map<dynamic, dynamic> metrics)
        for (final MapEntry(:key, :value) in metrics.entries)
          if (value is num) '$key': value,
    },
    trace: r['trace'] is List ? (r['trace'] as List).whereType<num>().toList() : const [],
  );

  factory TestResultRecord.fromRow(Map<String, Object?> r) => TestResultRecord(
    test: r['test']! as String,
    startedAt: DateTime.fromMillisecondsSinceEpoch(r['started_at']! as int),
    endedAt: DateTime.fromMillisecondsSinceEpoch(r['ended_at']! as int),
    value: (r['value']! as num).toDouble(),
    metrics: (jsonDecode(r['metrics']! as String) as Map<String, dynamic>).map((k, v) => MapEntry(k, v as num)),
    trace: (jsonDecode(r['trace']! as String) as List<dynamic>).cast<num>(),
    sessionId: r['session_id'] as int?,
  );
}
