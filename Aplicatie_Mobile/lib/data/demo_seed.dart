import 'dart:math';

import 'package:sqflite/sqflite.dart';

import '../core/contract.dart';
import '../core/tests.dart';
import '../l10n/messages.dart';
import '../services/alert_monitor.dart';
import '../services/dose_curve.dart';
import '../services/spiral_analysis.dart';
import '../services/voice/voice_analysis.dart';
import '../services/voice/voice_measures.dart';
import 'db/app_database.dart';
import 'db/models.dart';
import 'medication_repository.dart';
import 'medications.dart';
import 'motor_state.dart';
import 'safety_event.dart';

/// Istoricul pacientului demonstrativ, ca graficele și rapoartele să se vadă fără mănușă: [days] zile de
/// înregistrări, teste, doze și stări. Toate sunt marcate simulate și nu ajung niciodată într-un cont adevărat.
///
/// Dacă există deja un istoric, adaugă doar ce lipsește: zilele de până azi și, la unul făcut de o versiune mai veche,
/// măsurătorile dintre doze. Întoarce câte sesiuni a adăugat.
Future<int> fillDemoHistory(AppDatabase db, {int days = 90, int threshold = 60, DateTime? now}) async {
  final until = now ?? DateTime.now();
  final last = (await db.sessions(simulated: true, userId: AppDatabase.localPatient, limit: 1)).firstOrNull?.startedAt;
  final oldest = DateTime(until.year, until.month, until.day - days + 1);
  var day = last == null ? oldest : DateTime(last.year, last.month, last.day + 1);
  if (day.isBefore(oldest)) day = oldest;
  final recent = DateTime(until.year, until.month, until.day - DoseCurve.window + 1);
  final between = last == null || await _hasMeasuresBetweenDoses(db, since: recent);
  if (between && day.isAfter(until)) return 0;

  final history = _DemoHistory(
    db.raw.batch(),
    until: until,
    threshold: threshold,
    lastId: Sqflite.firstIntValue(await db.raw.rawQuery('SELECT MAX(id) FROM sessions')) ?? 0,
  );
  if (!between) {
    for (var d = recent; d.isBefore(day) && !d.isAfter(until); d = DateTime(d.year, d.month, d.day + 1)) {
      history.addAroundDoses(d, 0.82, Random(d.year * 10000 + d.month * 100 + d.day));
    }
  }
  final meds = day.isAfter(until) ? const <Medication>[] : await _demoMedications(db, since: day);
  final total = DateTime(until.year, until.month, until.day).difference(day).inDays + 1;
  for (var i = 0; !day.isAfter(until); i++) {
    // Tremorul scade încet pe toată perioada, ca să se vadă o evoluție.
    history.addDay(day, meds, progress: last == null ? i / total : 1);
    day = DateTime(day.year, day.month, day.day + 1);
  }
  await history.batch.commit(noResult: true);
  return history.sessions;
}

Future<bool> _hasMeasuresBetweenDoses(AppDatabase db, {required DateTime since}) async {
  final found = await db.raw.query(
    'sessions',
    columns: ['id'],
    where: 'user_id = ? AND simulated = 1 AND started_at >= ? AND ended_at - started_at = ?',
    whereArgs: [AppDatabase.localPatient, since.millisecondsSinceEpoch, _DemoHistory.betweenDoses.inMilliseconds],
    limit: 1,
  );
  return found.isNotEmpty;
}

/// Madopar de 3 ori pe zi (cu stocul pe terminate, ca să se vadă avertismentul), Rivotril seara și două
/// remindere. Medicamentele pe care și le-a adăugat omul rămân neatinse.
Future<List<Medication>> _demoMedications(AppDatabase db, {required DateTime since}) async {
  const names = ['Madopar', 'Rivotril'];
  final repo = MedicationRepository(db.raw, userId: AppDatabase.localPatient);
  final existing = await repo.medications(activeOnly: false);
  if (existing.isNotEmpty) {
    return [
      for (final m in existing)
        if (m.active && names.contains(m.name)) m,
    ];
  }
  await repo.saveReminder(ReminderItem(kind: ReminderKind.test, title: tr('Evaluare completă'), time: '10:00'));
  await repo.saveReminder(
    ReminderItem(kind: ReminderKind.other, title: tr('Exerciții pentru mâini'), time: '18:00', days: const [1, 3, 5], enabled: false),
  );
  return repo.saveAll([
    Medication(
      name: names.first,
      strength: '250 mg',
      times: const ['08:00', '14:00', '21:00'],
      stock: 12,
      packSize: 100,
      color: 0,
      createdAt: since,
    ),
    Medication(
      name: names.last,
      strength: '0,5 mg',
      dose: 0.5,
      times: const ['22:00'],
      stock: 28,
      color: 4,
      note: tr('la culcare'),
      createdAt: since,
    ),
  ]);
}

class _DemoHistory {
  _DemoHistory(this.batch, {required this.until, required this.threshold, required this.lastId});

  /// Cât ține o măsurătoare scurtă, dintre doze.
  static const betweenDoses = Duration(minutes: 2);

  final Batch batch;
  final DateTime until;
  final int threshold;
  int lastId;
  int sessions = 0;

  /// O zi: dozele, stările notate, câte o înregistrare dimineața și seara, evaluarea și, duminica, vocea și spirala.
  /// Aceeași zi iese la fel de fiecare dată.
  void addDay(DateTime day, List<Medication> meds, {required double progress}) {
    final random = Random(day.year * 10000 + day.month * 100 + day.day);
    final missed = _addDoses(day, meds, random);
    // În zilele cu o doză uitată, tremorul e ceva mai mare.
    final level = (1 - 0.18 * progress) * (missed ? 1.12 : 1);
    _addMotorStates(day, random, missed: missed);
    if (day.day == 12) {
      _insertAt(DateTime(day.year, day.month, day.day, 16, 20), 'safety_events', {'outcome': SafetyOutcome.ok.id, 'simulated': 1});
    }
    if (random.nextDouble() < 0.08) return; // Zi fără înregistrări.

    _addRecording(DateTime(day.year, day.month, day.day, 9, random.nextInt(40)), (36 + random.nextInt(10)) * level, random);
    if (random.nextDouble() > 0.12) _addAssessment(DateTime(day.year, day.month, day.day, 10, random.nextInt(30)), level, progress, random);
    if (day.weekday == DateTime.sunday) {
      _addVoice(DateTime(day.year, day.month, day.day, 11, random.nextInt(20)), progress, random);
      _addSpiral(DateTime(day.year, day.month, day.day, 11, 30 + random.nextInt(20)), level, random);
    }
    _addRecording(DateTime(day.year, day.month, day.day, 20, random.nextInt(40)), (50 + random.nextInt(12)) * level, random);
    addAroundDoses(day, level, random);
  }

  /// Înainte de consultație, Ion a purtat mănușa și la ore diferite după dozele de la 8 și de la 14: medicamentul
  /// își face efectul cam trei ore, apoi tremorul revine.
  void addAroundDoses(DateTime day, double level, Random random) {
    if (until.difference(day).inDays >= DoseCurve.window) return;
    const around = [(11, 20, 41), (12, 20, 53), (13, 25, 57), (14, 35, 52), (15, 40, 37), (16, 45, 39), (17, 35, 47), (18, 40, 55)];
    for (var i = 0; i < 4; i++) {
      // Pe rând, ca în câteva zile să fie acoperite toate orele.
      final (hour, minute, index) = around[(day.day * 4 + i * 3) % around.length];
      _addRecording(
        DateTime(day.year, day.month, day.day, hour, minute + random.nextInt(12)),
        (index + random.nextInt(7) - 3) * level,
        random,
        length: betweenDoses.inSeconds,
      );
    }
  }

  /// Cam 9 doze din 10 sunt luate. Întoarce dacă s-a uitat vreuna.
  bool _addDoses(DateTime day, List<Medication> meds, Random random) {
    var missed = false;
    for (final m in meds) {
      for (final time in m.times) {
        final at = atTime(day, time);
        final forgotten = random.nextDouble() < 0.09;
        final delay = Duration(minutes: random.nextInt(25));
        if (at.isAfter(until.subtract(const Duration(minutes: 30)))) continue;
        if (forgotten) {
          missed = true;
          continue;
        }
        batch.insert('intakes', {
          'med_id': m.id,
          'scheduled_at': at.millisecondsSinceEpoch,
          'status': IntakeStatus.taken.name,
          'taken_at': at.add(delay).millisecondsSinceEpoch,
        }, conflictAlgorithm: ConflictAlgorithm.ignore);
      }
    }
    return missed;
  }

  void _addMotorStates(DateTime day, Random random, {required bool missed}) {
    void add(int hour, int minute, MotorStateKind kind) =>
        _insertAt(DateTime(day.year, day.month, day.day, hour, minute), 'motor_states', {'kind': kind.id});
    if (random.nextDouble() < 0.55) add(7, 30 + random.nextInt(25), MotorStateKind.off);
    add(9, 5 + random.nextInt(50), MotorStateKind.on);
    if (random.nextDouble() < 0.12) add(11, 10 + random.nextInt(40), MotorStateKind.dyskinesia);
    if (missed || random.nextDouble() < 0.2) add(18, random.nextInt(50), MotorStateKind.off);
  }

  void _insertAt(DateTime at, String table, Map<String, Object?> row) {
    if (at.isAfter(until)) return;
    batch.insert(table, {'user_id': AppDatabase.localPatient, 'at': at.millisecondsSinceEpoch, ...row});
  }

  /// Câteva minute de purtat mănușa; la cele lungi, cu un episod mai puternic la mijloc.
  void _addRecording(DateTime start, double base, Random random, {int length = 300}) {
    const step = 5;
    final monitor = AlertMonitor();
    final samples = <SampleRecord>[];
    final alerts = <DateTime>[];
    var index = base;
    for (var s = 0; s < length; s += step) {
      final at = start.add(Duration(seconds: s));
      final episode = s > 120 && s < 170 ? 18 : 0;
      index = (index + (base + episode - index) * 0.3 + (random.nextDouble() - 0.5) * 8).clamp(0, 100);
      samples.add(_sample(at, index, HandState.rest, random, bend: s / 20));
      if (monitor.onSample(at, index.round(), threshold)) alerts.add(at);
    }
    _addSession(
      start,
      Duration(seconds: length),
      samples: samples,
      alerts: alerts,
    );
  }

  void _addAssessment(DateTime start, double level, double progress, Random random) {
    final samples = <SampleRecord>[];
    final results = <TestResultRecord>[];
    var at = start;
    for (final test in TestKind.assessment) {
      final Map<String, num> metrics;
      final double value;
      List<num> trace = const [];
      if (test.isTremor) {
        final base = switch (test) {
          TestKind.rest => 40.0,
          TestKind.postural => 52.0,
          _ => 46.0,
        };
        final target = base * level + random.nextInt(8) - 4;
        final own = [
          for (var s = 0; s < test.seconds; s += 2)
            _sample(at.add(Duration(seconds: s)), target + (random.nextDouble() - 0.5) * 8, test.state, random),
        ];
        samples.addAll(own);
        trace = [for (final x in own) x.index];
        value = (own.map((x) => x.index).reduce((a, b) => a + b) / own.length).roundToDouble();
        metrics = {'avg': value.round(), 'max': own.map((x) => x.index).reduce(max), 'freq': 4.8};
      } else {
        value = _round(2.6 + 0.6 * progress + (random.nextDouble() - 0.5) * 0.3, 2);
        metrics = {
          'taps': (value * test.seconds).round(),
          'rate': value,
          'amplitude': 70 + random.nextInt(15),
          'regularity': 0.08 + random.nextDouble() * 0.1,
          'fatigue': 0.05 + random.nextDouble() * 0.15,
        };
      }
      results.add(_result(test, at, value, metrics, trace));
      at = at.add(Duration(seconds: test.seconds + 20));
    }
    _addSession(start, at.difference(start), kind: SessionKind.assessment, samples: samples, results: results);
  }

  void _addVoice(DateTime start, double progress, Random random) {
    final pitch = 30 - 9 * progress + random.nextInt(9) - 4;
    final loudness = pitch * 0.7;
    const steadiness = 18.0;
    final voice = VoiceAnalysis(
      index: VoiceScale.index(pitch: pitch, loudness: loudness, steadiness: steadiness),
      pitch: pitch.round(),
      loudness: loudness.round(),
      steadiness: steadiness.round(),
      onPhone: true,
      measures: {'core_seconds': 5, 'f0_hz': 118.0 + random.nextInt(8), 'hnr_db': 19.0 + random.nextInt(4)},
    );
    _addSession(
      start,
      Duration(seconds: TestKind.voice.seconds),
      kind: SessionKind.test,
      results: [_result(TestKind.voice, start, voice.index.toDouble(), voice.toMetrics())],
    );
  }

  void _addSpiral(DateTime start, double level, Random random) {
    final index = (44 * level + random.nextInt(9) - 4).round();
    final spiral = SpiralAnalysisResult(
      tremorIndex: index,
      radialErrorPct: 4 + index / 8,
      oscillationPct: 0.6 + index / 40,
      tremorFreqHz: 4.6 + random.nextDouble() * 0.6,
      speedCv: 0.3 + random.nextDouble() * 0.15,
      coveragePct: 96 + random.nextDouble() * 4,
      durationSec: 9 + random.nextDouble() * 4,
      traceErrors: [for (var i = 0; i < 40; i++) _round(sin(i * 0.9) * index / 12 + (random.nextDouble() - 0.5) * 2, 2)],
    );
    _addSession(
      start,
      Duration(seconds: spiral.durationSec.round()),
      kind: SessionKind.test,
      activity: HandState.action,
      results: [_result(TestKind.spiral, start, index.toDouble(), spiral.toMetrics(), spiral.traceErrors)],
    );
  }

  SampleRecord _sample(DateTime at, double index, HandState state, Random random, {double? bend}) {
    final i = index.round().clamp(0, 100);
    return SampleRecord(
      at: at,
      // Sub 25 mănușa nu mai distinge un ritm.
      frequency: i < 25 ? 0 : _round(4.4 + random.nextDouble() * 0.9, 2),
      rms: _round(i * 0.3, 1),
      index: i,
      state: state,
      fingers: [for (var f = 0; f < GloveContract.fingerCount; f++) bend == null ? null : (40 + 30 * sin(bend + f)).round()],
    );
  }

  TestResultRecord _result(TestKind test, DateTime start, double value, Map<String, num> metrics, [List<num> trace = const []]) =>
      TestResultRecord(
        test: test.id,
        startedAt: start,
        endedAt: start.add(Duration(seconds: test.seconds)),
        value: value,
        metrics: metrics,
        trace: trace,
      );

  void _addSession(
    DateTime start,
    Duration length, {
    SessionKind kind = SessionKind.free,
    HandState activity = HandState.rest,
    List<SampleRecord> samples = const [],
    List<TestResultRecord> results = const [],
    List<DateTime> alerts = const [],
  }) {
    if (start.add(length).isAfter(until)) return;
    sessions++;
    final id = ++lastId;
    final scores = samples.isNotEmpty ? [for (final s in samples) s.index] : [for (final r in results) r.value.round()];
    final frequencies = [
      for (final s in samples)
        if (s.frequency > 0) s.frequency,
    ];
    batch.insert('sessions', {
      'id': id,
      'user_id': AppDatabase.localPatient,
      'kind': kind.name,
      'activity': activity.code,
      'simulated': 1,
      'started_at': start.millisecondsSinceEpoch,
      'ended_at': start.add(length).millisecondsSinceEpoch,
      'avg_freq': frequencies.isEmpty ? null : _round(frequencies.reduce((a, b) => a + b) / frequencies.length, 2),
      'avg_index': (scores.reduce((a, b) => a + b) / scores.length).round(),
      'max_index': scores.reduce(max),
      'alert_count': alerts.length,
    });
    for (final s in samples) {
      batch.insert('samples', s.toRow(id));
    }
    for (final r in results) {
      batch.insert('test_results', r.toRow(id));
    }
    for (final at in alerts) {
      final index = samples.firstWhere((s) => s.at == at).index;
      batch.insert('events', {'session_id': id, 't': at.millisecondsSinceEpoch, 'kind': EventKind.alert.name, 'text': 'indice $index'});
    }
  }

  static double _round(double value, int digits) => double.parse(value.toStringAsFixed(digits));
}
