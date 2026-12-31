import 'dart:math';

import '../core/contract.dart';
import '../services/dose_curve.dart';
import 'clinic_repository.dart';
import 'db/app_database.dart';
import 'db/models.dart';
import 'medications.dart';
import 'motor_state.dart';

/// Profilul unui pacient fictiv: cum arată tremorul și aderența lui.
class _Profile {
  const _Profile(
    this.patient, {
    required this.base,
    required this.evening,
    this.recentRise = 0,
    this.adherence = 0.95,
    this.silentDays = 0,
    this.wearsOff = false,
    required this.meds,
    this.tapping = 3.0,
  });
  final ClinicPatient patient;
  final double base;
  final double evening;

  /// Cât crește tremorul până azi, treptat, în ultima săptămână (0,35 = +35 %).
  final double recentRise;
  final double adherence;

  /// Câte zile la rând n-a mai trimis date (până azi).
  final int silentDays;

  /// Poartă mănușa și între doze: se vede cum tremorul revine înainte de medicamentul următor.
  final bool wearsOff;
  final List<Medication> meds;
  final double tapping;
}

/// Clinica din modul demonstrativ: 4 pacienți fictivi, generați la fel la fiecare pornire, plus Ion Popescu,
/// pacientul demonstrativ de pe acest telefon. Nu sunt date reale și nu pleacă nicăieri.
class DemoClinic extends ClinicRepository {
  DemoClinic(this._db, {DateTime Function()? clock, this.threshold = 60}) : _clock = clock ?? DateTime.now;

  final AppDatabase _db;
  final DateTime Function() _clock;

  /// Pragul lui Ion (din setările telefonului).
  final int threshold;

  static final _created = DateTime(2026, 1, 1);

  static final _profiles = <_Profile>[
    _Profile(
      const ClinicPatient(id: 'p-maria', name: 'Maria Ionescu', age: 72, diagnosis: 'tremor esențial'),
      base: 46,
      evening: 8,
      recentRise: 0.35,
      meds: [
        Medication(
          id: 101,
          userId: 'p-maria',
          name: 'Propranolol',
          strength: '40 mg',
          times: const ['08:00', '20:00'],
          stock: 34,
          packSize: 50,
          createdAt: _created,
        ),
      ],
      tapping: 2.4,
    ),
    _Profile(
      const ClinicPatient(id: 'p-gheorghe', name: 'Gheorghe Dumitru', age: 65, diagnosis: 'boala Parkinson'),
      base: 37,
      evening: 9,
      adherence: 0.76,
      wearsOff: true,
      meds: [
        Medication(
          id: 102,
          userId: 'p-gheorghe',
          name: 'Madopar',
          strength: '250 mg',
          times: const ['08:00', '14:00', '20:00'],
          stock: 9,
          packSize: 100,
          createdAt: _created,
        ),
        Medication(
          id: 103,
          userId: 'p-gheorghe',
          name: 'Azilect',
          strength: '1 mg',
          times: const ['08:00'],
          stock: 20,
          packSize: 30,
          color: 2,
          createdAt: _created,
        ),
      ],
      tapping: 2.8,
    ),
    _Profile(
      const ClinicPatient(id: 'p-vasile', name: 'Vasile Marin', age: 70, diagnosis: 'boala Parkinson'),
      base: 36,
      evening: 9,
      silentDays: 4,
      meds: [
        Medication(
          id: 104,
          userId: 'p-vasile',
          name: 'Sinemet',
          strength: '25/250 mg',
          times: const ['08:00', '14:00', '20:00'],
          stock: 60,
          packSize: 100,
          color: 1,
          createdAt: _created,
        ),
      ],
      tapping: 3.1,
    ),
    _Profile(
      const ClinicPatient(id: 'p-elena', name: 'Elena Stan', age: 59, diagnosis: 'tremor esențial'),
      base: 24,
      evening: 5,
      adherence: 1,
      meds: [
        Medication(
          id: 105,
          userId: 'p-elena',
          name: 'Primidonă',
          strength: '250 mg',
          times: const ['20:00'],
          stock: 40,
          packSize: 50,
          color: 3,
          createdAt: _created,
        ),
      ],
      tapping: 3.6,
    ),
  ];

  /// Cei 4 pacienți fictivi (fără Ion Popescu); folosiți și de scriptul care pune conturile demo pe server.
  static List<ClinicPatient> get demoPatients => [for (final p in _profiles) p.patient];

  @override
  Future<List<ClinicPatient>> patients() async => [...demoPatients, localPatient];

  @override
  Future<PatientRecord> record(String patientId, {required DateTime from, required DateTime to}) async {
    if (patientId == localPatient.id) return localRecord(_db, from: from, to: to, threshold: threshold);
    final p = _profiles.firstWhere((x) => x.patient.id == patientId);
    return _generate(p, from: from, to: to, now: _clock());
  }

  /// Cu cât diferă tremorul față de dimineață: scade după doză și revine după vreo patru ore.
  static double _afterDose(DateTime at, List<Intake> intakes) {
    final last = intakes.map((i) => i.at!).where((t) => !t.isAfter(at)).fold<DateTime?>(null, (a, b) => a == null || b.isAfter(a) ? b : a);
    return switch (last == null ? null : at.difference(last).inHours) {
      0 => 0,
      1 => -7,
      2 || 3 => -10,
      _ => 8,
    };
  }

  /// Datele zilnice ale pacientului: două sesiuni (dimineața, seara) și teste multimodale.
  PatientRecord _generate(_Profile p, {required DateTime from, required DateTime to, required DateTime now}) {
    final todayNumber = DateTime.utc(now.year, now.month, now.day).millisecondsSinceEpoch ~/ Duration.millisecondsPerDay;
    final samples = <SampleRecord>[];
    final sessions = <SessionRecord>[];
    final taps = <TestPoint>[];
    final spirals = <TestPoint>[];
    final voices = <TestPoint>[];
    final motorStates = <MotorStateEntry>[];
    final intakes = <Intake>[];
    var sessionId = 1;
    for (var day = DateTime(from.year, from.month, from.day); day.isBefore(to); day = DateTime(day.year, day.month, day.day + 1)) {
      final dayNumber = DateTime.utc(day.year, day.month, day.day).millisecondsSinceEpoch ~/ Duration.millisecondsPerDay;
      final daysAgo = todayNumber - dayNumber;
      // Același șir de numere pentru aceeași zi, același pacient și același fel de date: ce s-a arătat dimineața
      // rămâne la fel și seara.
      Random random(int kind) => Random((dayNumber * 31 + p.patient.id.hashCode) * 8 + kind);
      final rise = daysAgo < 7 ? 1 + p.recentRise * (7 - daysAgo) / 7 : 1.0;
      final silent = daysAgo < p.silentDays;
      for (final m in p.meds) {
        for (final (i, t) in m.times.indexed) {
          final at = atTime(day, t);
          if (at.isAfter(now) || at.isBefore(from)) continue;
          // Dozele sărite sunt împrăștiate egal, ca aderența să fie aceeași în orice săptămână.
          final dose = dayNumber * m.times.length + i, missed = 1 - p.adherence;
          if (((dose + 1) * missed).floor() > (dose * missed).floor()) continue;
          intakes.add(
            Intake(
              medId: m.id!,
              scheduledAt: at,
              status: IntakeStatus.taken,
              at: at.add(Duration(minutes: dose * 7 % 30)),
            ),
          );
        }
      }
      // Mai lipsește câte o zi, dar nu în ultimele două săptămâni: acolo fiecare pacient are povestea lui.
      if (silent || (daysAgo > 14 && random(0).nextDouble() < 0.06)) continue;
      final hours = [
        (9, 1),
        // Pe rând, ca în câteva zile să fie acoperite toate orele dintre doze.
        if (p.wearsOff && daysAgo < DoseCurve.window)
          for (var i = 0; i < 3; i++) (10 + (dayNumber * 4 + i * 3) % 9, 5 + i),
        (19, 2),
      ]..sort((a, b) => a.$1.compareTo(b.$1));
      for (final (hour, kind) in hours) {
        final r = random(kind);
        final start = day.add(Duration(hours: hour, minutes: r.nextInt(50)));
        if (start.isAfter(now) || start.isBefore(from)) continue;
        final extra = switch (kind) {
          1 => 0.0,
          2 => p.evening,
          _ => _afterDose(start, intakes),
        };
        final level = (p.base + extra) * rise + (r.nextDouble() - 0.5) * p.base / 6;
        var alerts = 0;
        var maxI = 0;
        var sum = 0;
        for (var i = 0; i < 24; i++) {
          final idx = (level + (r.nextDouble() - 0.5) * 22 + (daysAgo == 0 && p.recentRise > 0 && i > 14 ? 24 : 0)).round().clamp(0, 100);
          if (idx > p.patient.threshold && (i == 0 || samples.last.index <= p.patient.threshold)) alerts++;
          maxI = max(maxI, idx);
          sum += idx;
          samples.add(
            SampleRecord(
              at: start.add(Duration(seconds: i * 12)),
              frequency: 4.4 + r.nextDouble(),
              rms: idx * 0.3,
              index: idx,
              state: HandState.rest,
              fingers: [(34 + 9 * sin(daysAgo / 6) + r.nextInt(14)).round(), (41 + 8 * cos(daysAgo / 7) + r.nextInt(14)).round()],
            ),
          );
        }
        sessions.add(
          SessionRecord(
            id: sessionId++,
            startedAt: start,
            endedAt: start.add(Duration(minutes: 5 + r.nextInt(6))),
            activity: HandState.rest,
            note: '',
            avgFrequency: 4.8,
            avgIndex: (sum / 24).round(),
            maxIndex: maxI,
            alertCount: alerts,
            simulated: true,
            kind: hour == 9 && r.nextDouble() < 0.7 ? SessionKind.assessment : SessionKind.free,
          ),
        );
      }
      final r = random(3);
      final testAt = day.add(const Duration(hours: 9, minutes: 10));
      if (!testAt.isAfter(now)) {
        if (r.nextDouble() < 0.7) {
          taps.add((at: testAt, value: double.parse((p.tapping / rise + (r.nextDouble() - 0.5) * 0.4).toStringAsFixed(2))));
        }
        if (r.nextDouble() < 0.45) {
          spirals.add((at: testAt, value: ((p.base * 0.85 * rise) + (r.nextDouble() - 0.5) * 10).clamp(5, 95).roundToDouble()));
        }
        if (r.nextDouble() < 0.4) {
          // Indicele vocal are scara lui: 10 e o voce sănătoasă obișnuită, peste 30 e crescut.
          voices.add((at: testAt, value: ((p.base * 0.55 * rise) + (r.nextDouble() - 0.5) * 8).clamp(4, 80).roundToDouble()));
        }
      }
      final morning = day.add(const Duration(hours: 9, minutes: 30));
      final states = random(4);
      if (!morning.isAfter(now) && !morning.isBefore(from)) {
        motorStates.add(MotorStateEntry(at: morning, kind: states.nextDouble() < 0.8 ? MotorStateKind.on : MotorStateKind.off));
      }
      final evening = day.add(const Duration(hours: 18, minutes: 45));
      if (!evening.isAfter(now) && !evening.isBefore(from) && states.nextDouble() < 0.65) {
        motorStates.add(MotorStateEntry(at: evening, kind: p.evening >= 9 ? MotorStateKind.off : MotorStateKind.on));
      }
    }
    sessions.sort((a, b) => b.startedAt.compareTo(a.startedAt));
    motorStates.sort((a, b) => b.at.compareTo(a.at));
    return PatientRecord(
      patient: p.patient,
      simulated: true,
      samples: samples,
      sessions: sessions,
      tapping: taps,
      spirals: spirals,
      voices: voices,
      motorStates: motorStates,
      meds: p.meds,
      intakes: intakes,
    );
  }
}
