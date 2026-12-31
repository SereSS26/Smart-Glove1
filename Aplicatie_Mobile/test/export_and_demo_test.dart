import 'package:flutter_test/flutter_test.dart';
import 'package:manusa_app/core/contract.dart';
import 'package:manusa_app/core/tests.dart';
import 'package:manusa_app/data/clinic_repository.dart';
import 'package:manusa_app/data/db/app_database.dart';
import 'package:manusa_app/data/db/models.dart';
import 'package:manusa_app/data/demo_seed.dart';
import 'package:manusa_app/services/dose_curve.dart';
import 'package:manusa_app/services/export_service.dart';
import 'package:manusa_app/services/voice/voice_analysis.dart';

import 'helpers.dart';

void main() {
  test('CSV-ul are antet și un rând pe eșantion, cu virgulă zecimală', () {
    final t0 = DateTime(2026, 11, 19, 9);
    final s = SessionRecord(
      id: 1,
      startedAt: t0,
      endedAt: t0.add(const Duration(seconds: 2)),
      activity: HandState.rest,
      note: '',
      avgFrequency: 4.6,
      avgIndex: 50,
      maxIndex: 60,
      alertCount: 0,
      simulated: false,
    );
    final csv = ExportService.buildCsv(s, [
      SampleRecord(at: t0, frequency: 4.6, rms: 12.5, index: 50, state: HandState.rest, fingers: const [1, 2, 3, 4, null]),
      SampleRecord(
        at: t0.add(const Duration(seconds: 1)),
        frequency: 0,
        rms: 3,
        index: 20,
        state: HandState.action,
        fingers: const [5, 6, 7, 8, 9],
      ),
    ]);
    final lines = csv.split('\n');
    expect(lines, hasLength(3));
    expect(lines[0], startsWith('Ora;Secunda;Frecvență, Hz'));
    expect(lines[1], endsWith(';0;4,60;12,50;50;repaus;1;2;nu'));
    expect(lines[2], endsWith(';1;0,00;3,00;20;acțiune;5;6;nu'));
    expect(lines.every((line) => line.split(';').length == 9), isTrue);
  });

  group('istoricul demonstrativ', () {
    final now = DateTime(2026, 11, 19, 22);

    test('are de toate, totul marcat simulat și numai la pacientul demonstrativ', () async {
      final db = await openTestDatabase();
      final added = await fillDemoHistory(db, now: now);
      final sessions = await db.sessions(simulated: true, limit: 1000);
      expect(sessions, hasLength(added));
      expect(sessions.length, greaterThan(200));
      expect(await db.sessions(simulated: false), isEmpty);
      expect(sessions.every((s) => s.avgIndex > 0 && !s.endedAt!.isAfter(now)), isTrue);
      for (final test in [TestKind.rest, TestKind.tappingGlove, TestKind.spiral, TestKind.voice]) {
        expect(await db.resultsOf(test.id, simulated: true), isNotEmpty, reason: test.id);
      }
      final voices = await db.resultsOf(TestKind.voice.id, simulated: true);
      expect(voices.every((r) => VoiceAnalysis.isComparable(r.metrics)), isTrue);
      expect(await db.motorStates(limit: 1000), isNotEmpty);
      expect(await db.safetyEvents(simulated: true), isNotEmpty);
      expect(await db.safetyEvents(simulated: false), isEmpty);
      final owners = await db.raw.query('sessions', distinct: true, columns: ['user_id']);
      expect(owners.single['user_id'], AppDatabase.localPatient);
    });

    test('rezumatul fiecărei sesiuni e cel pe care l-ar calcula aplicația din eșantioane', () async {
      final db = await openTestDatabase();
      await fillDemoHistory(db, days: 5, now: now);
      for (final s in await db.sessions(simulated: true)) {
        final again = await db.finishSession(s.id, at: s.endedAt!);
        expect(
          (again.avgIndex, again.maxIndex, again.alertCount),
          (s.avgIndex, s.maxIndex, s.alertCount),
          reason: '${s.startedAt} ${s.kind}',
        );
      }
    });

    test('la următoarea deschidere se adaugă doar zilele lipsă', () async {
      final db = await openTestDatabase();
      await fillDemoHistory(db, now: now);
      expect(await fillDemoHistory(db, now: now.add(const Duration(hours: 1))), 0);
      final later = now.add(const Duration(days: 3));
      expect(await fillDemoHistory(db, now: later), greaterThan(0));
      final days = {for (final s in await db.sessions(simulated: true, limit: 1000)) s.startedAt.day * 100 + s.startedAt.month};
      expect(days.length, greaterThan(75));
      expect((await db.sessions(simulated: true, limit: 1)).single.startedAt.isAfter(now), isTrue);
    });

    test('un istoric din versiunea trecută primește măsurătorile dintre doze, o singură dată', () async {
      final db = await openTestDatabase();
      await fillDemoHistory(db, now: now);
      final complete = (await db.sessions(simulated: true, limit: 1000)).length;
      await db.raw.delete('sessions', where: 'ended_at - started_at = 120000');
      Future<DoseCurve> curve() async {
        final record = await localRecord(db, from: now.subtract(const Duration(days: 30)), to: now);
        return DoseCurve.of(samples: record.samples, intakes: record.intakes, now: now);
      }

      expect((await curve()).rise, isNull);
      expect(await fillDemoHistory(db, now: now), greaterThan(40));
      expect((await curve()).rise, 4);
      expect(await fillDemoHistory(db, now: now), 0);
      expect((await db.sessions(simulated: true, limit: 1000)).length, closeTo(complete, 6));
    });
  });
}
