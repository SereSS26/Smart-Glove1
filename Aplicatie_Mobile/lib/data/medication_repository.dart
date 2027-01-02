import 'package:flutter/foundation.dart' show listEquals;
import 'package:sqflite/sqflite.dart';

import '../l10n/messages.dart';
import 'db/app_database.dart';
import 'medications.dart';

/// Medicamentele, dozele, stocul și reminderele unui pacient, în baza locală (v2).
/// Primește baza brută, ca să meargă și din notificări, cu aplicația închisă.
class MedicationRepository {
  MedicationRepository(this._db, {this.userId = AppDatabase.localPatient});

  final Database _db;
  final String userId;

  Future<List<Medication>> medications({bool activeOnly = true}) async {
    final rows = await _db.query(
      'medications',
      where: activeOnly ? 'user_id = ? AND active = 1' : 'user_id = ?',
      whereArgs: [userId],
      orderBy: 'name COLLATE NOCASE',
    );
    return rows.map(Medication.fromRow).toList();
  }

  Future<Medication?> medication(int id) async {
    final rows = await _db.query('medications', where: 'id = ? AND user_id = ?', whereArgs: [id, userId]);
    return rows.isEmpty ? null : Medication.fromRow(rows.first);
  }

  /// Salvează atomic; un import repetat nu dublează același medicament activ.
  Future<Medication> save(Medication m, {DateTime? now}) => _db.transaction((tx) => _save(tx, m, now ?? DateTime.now()));

  Future<Medication> _save(DatabaseExecutor tx, Medication m, DateTime now) async {
    validateMedication(m);
    final others = await tx.query('medications', where: 'user_id = ? AND active = 1', whereArgs: [userId]);
    final key = medicationIdentity(m);
    if (m.active && others.map(Medication.fromRow).any((x) => x.id != m.id && medicationIdentity(x) == key)) {
      throw MedicationSaveException(tr('{0} există deja. Deschide medicamentul din listă pentru a-i modifica programul.', [m.title]));
    }
    final row = _row(m.copyWith(name: m.name.trim(), strength: m.strength.trim(), note: m.note.trim(), times: sortTimes(m.times)));
    final int id;
    if (m.id == null) {
      id = await tx.insert('medications', row);
    } else {
      id = m.id!;
      final before = await tx.query('medications', where: 'id = ? AND user_id = ?', whereArgs: [id, userId]);
      if (before.isEmpty) throw MedicationSaveException(tr('Medicamentul nu mai există în acest cont. Reîncarcă lista.'));
      final old = Medication.fromRow(before.first), times = sortTimes(m.times);
      final sameTimes = listEquals(old.times, times);
      if (!sameTimes) await _closeProgram(tx, old, times, now);
      row['created_at'] = (sameTimes ? old.createdAt : now).millisecondsSinceEpoch;
      await tx.update('medications', row, where: 'id = ?', whereArgs: [id]);
    }
    return Medication.fromRow({...row, 'id': id});
  }

  /// Medicamentul primește alte ore de acum înainte. Zilele trecute rămân cum au fost: dozele nebifate se notează la orele
  /// lor de atunci. Azi, fiecare oră veche are perechea ei, ora nouă cea mai apropiată: o doză luată deja trece la ea, ca
  /// omul să n-o ia încă o dată, iar una neluată se ia la ora nouă.
  Future<void> _closeProgram(DatabaseExecutor tx, Medication old, List<String> times, DateTime now) async {
    final today = dayOf(now);
    final noted = {
      for (final r in await tx.query('intakes', where: 'med_id = ?', whereArgs: [old.id]))
        if (Intake.fromRow(r) case final i when i.at != null && i.status != IntakeStatus.snoozed) i.scheduledAt: i,
    };
    final batch = tx.batch();
    void put(DateTime at, [Intake? answer]) => batch.insert('intakes', {
      'med_id': old.id,
      'scheduled_at': at.millisecondsSinceEpoch,
      'status': (answer?.status ?? IntakeStatus.skipped).name,
      'taken_at': answer?.at?.millisecondsSinceEpoch,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    void remove(DateTime at) =>
        batch.delete('intakes', where: 'med_id = ? AND scheduled_at = ?', whereArgs: [old.id, at.millisecondsSinceEpoch]);

    for (var day = dayOf(old.createdAt); day.isBefore(today); day = DateTime(day.year, day.month, day.day + 1)) {
      for (final at in old.times.map((t) => atTime(day, t))) {
        if (!at.isBefore(old.createdAt) && !noted.containsKey(at)) put(at);
      }
    }
    bool over(DateTime at) => at.add(missedAfter).isBefore(now);
    final free = {
      for (final t in times)
        if (!old.times.contains(t)) atTime(today, t),
    };
    for (final t in old.times) {
      final at = atTime(today, t), answer = noted[at];
      final kept = times.contains(t);
      final pair = times.map((t) => atTime(today, t)).reduce((a, b) => b.difference(at).abs() < a.difference(at).abs() ? b : a);
      // O doză luată la prânz nu ține loc de cea de seară.
      final near = answer == null || pair.difference(at).abs() <= const Duration(hours: 3);
      final moves = !kept && near && !over(pair) && free.remove(pair);
      if (answer != null) {
        if (!moves) continue;
        remove(at);
        put(pair, answer);
        batch.update(
          'stock_events',
          {'reason': 'taken:${pair.millisecondsSinceEpoch}'},
          where: 'med_id = ? AND reason = ?',
          whereArgs: [old.id, 'taken:${at.millisecondsSinceEpoch}'],
        );
      } else if (!kept && (moves || !over(at))) {
        remove(at); // O amânare de la ora veche.
      } else if (over(at) && !at.isBefore(old.createdAt)) {
        put(at);
      }
    }
    await batch.commit(noResult: true);
  }

  /// Toate rândurile se confirmă împreună; la orice eroare tranzacția revine integral.
  Future<List<Medication>> saveAll(List<Medication> meds) => _db.transaction((tx) async {
    final out = <Medication>[];
    for (final m in meds) {
      out.add(await _save(tx, m, DateTime.now()));
    }
    return out;
  });

  Map<String, Object?> _row(Medication m) => {...m.toRow(), 'user_id': userId};

  Future<void> delete(int id) async {
    await _db.delete('medications', where: 'id = ? AND user_id = ?', whereArgs: [id, userId]);
  }

  Future<List<Intake>> intakesBetween(DateTime from, DateTime to) async {
    final rows = await _db.rawQuery(
      'SELECT i.* FROM intakes i JOIN medications m ON m.id = i.med_id '
      'WHERE m.user_id = ? AND i.scheduled_at >= ? AND i.scheduled_at < ?',
      [userId, from.millisecondsSinceEpoch, to.millisecondsSinceEpoch],
    );
    return rows.map(Intake.fromRow).toList();
  }

  /// Bifează doza ca luată și o scade din stoc. De două ori la rând nu scade de două ori.
  Future<bool> markTaken(int medId, DateTime scheduledAt, {DateTime? at}) => _db.transaction((tx) async {
    final key = [medId, scheduledAt.millisecondsSinceEpoch];
    final existing = await tx.query('intakes', where: 'med_id = ? AND scheduled_at = ?', whereArgs: key);
    if (existing.isNotEmpty && existing.first['status'] == IntakeStatus.taken.name) return false;
    final med = await tx.query('medications', columns: ['dose', 'stock'], where: 'id = ? AND user_id = ?', whereArgs: [medId, userId]);
    if (med.isEmpty) return false;
    final dose = (med.first['dose'] as num).toDouble();
    final now = at ?? DateTime.now();
    await tx.insert('intakes', {
      'med_id': medId,
      'scheduled_at': scheduledAt.millisecondsSinceEpoch,
      'status': IntakeStatus.taken.name,
      'taken_at': now.millisecondsSinceEpoch,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    if (dose > 0 && (med.first['stock'] as num) >= 0) {
      final deducted = dose.clamp(0, (med.first['stock'] as num).toDouble());
      await tx.rawUpdate('UPDATE medications SET stock = stock - ? WHERE id = ?', [deducted, medId]);
      await tx.insert('stock_events', {
        'med_id': medId,
        't': now.millisecondsSinceEpoch,
        'delta': -deducted,
        'reason': 'taken:${scheduledAt.millisecondsSinceEpoch}',
      });
    }
    return true;
  });

  /// Anulează bifa (și pune doza înapoi în stoc dacă fusese luată).
  Future<void> undo(int medId, DateTime scheduledAt) => _db.transaction((tx) async {
    if ((await tx.query('medications', columns: ['id'], where: 'id = ? AND user_id = ?', whereArgs: [medId, userId])).isEmpty) return;
    final key = [medId, scheduledAt.millisecondsSinceEpoch];
    final existing = await tx.query('intakes', where: 'med_id = ? AND scheduled_at = ?', whereArgs: key);
    if (existing.isEmpty) return;
    await tx.delete('intakes', where: 'med_id = ? AND scheduled_at = ?', whereArgs: key);
    if (existing.first['status'] == IntakeStatus.taken.name) {
      var events = await tx.query(
        'stock_events',
        where: 'med_id = ? AND t = ? AND reason = ?',
        whereArgs: [medId, existing.first['taken_at'], 'taken:${scheduledAt.millisecondsSinceEpoch}'],
        orderBy: 'rowid DESC',
        limit: 1,
      );
      if (events.isEmpty) {
        events = await tx.query(
          'stock_events',
          where: 'med_id = ? AND t = ? AND reason = ?',
          whereArgs: [medId, existing.first['taken_at'], 'taken'],
          orderBy: 'rowid DESC',
          limit: 1,
        );
      }
      final restore = events.isEmpty ? 0.0 : -(events.first['delta'] as num).toDouble();
      if (restore > 0) {
        await tx.rawUpdate('UPDATE medications SET stock = stock + ? WHERE id = ? AND stock >= 0', [restore, medId]);
        await tx.insert('stock_events', {'med_id': medId, 't': DateTime.now().millisecondsSinceEpoch, 'delta': restore, 'reason': 'undo'});
      }
    }
  });

  Future<void> snooze(int medId, DateTime scheduledAt, DateTime until) => _recordUntaken(medId, scheduledAt, IntakeStatus.snoozed, until);
  Future<void> skip(int medId, DateTime scheduledAt) => _recordUntaken(medId, scheduledAt, IntakeStatus.skipped, DateTime.now());

  Future<void> _recordUntaken(int medId, DateTime scheduledAt, IntakeStatus status, DateTime at) => _db.transaction((tx) async {
    final own = await tx.query('medications', columns: ['id'], where: 'id = ? AND user_id = ?', whereArgs: [medId, userId]);
    if (own.isEmpty) return;
    final key = [medId, scheduledAt.millisecondsSinceEpoch];
    final old = await tx.query('intakes', where: 'med_id = ? AND scheduled_at = ?', whereArgs: key);
    if (old.isNotEmpty && old.first['status'] == IntakeStatus.taken.name) return;
    await tx.insert('intakes', {
      'med_id': medId,
      'scheduled_at': scheduledAt.millisecondsSinceEpoch,
      'status': status.name,
      'taken_at': at.millisecondsSinceEpoch,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  });

  /// „Am cumpărat”: adaugă [qty] unități în stoc.
  Future<void> addStock(int medId, double qty) => _db.transaction((tx) async {
    if (!qty.isFinite || qty <= 0) return;
    final changed = await tx.rawUpdate('UPDATE medications SET stock = MAX(stock, 0) + ? WHERE id = ? AND user_id = ?', [
      qty,
      medId,
      userId,
    ]);
    if (changed == 0) return;
    await tx.insert('stock_events', {'med_id': medId, 't': DateTime.now().millisecondsSinceEpoch, 'delta': qty, 'reason': 'bought'});
  });

  Future<List<ReminderItem>> reminders() async {
    final rows = await _db.query('reminders', where: 'user_id = ?', whereArgs: [userId], orderBy: 'time');
    return rows.map(ReminderItem.fromRow).toList();
  }

  Future<ReminderItem> saveReminder(ReminderItem r) async {
    if (r.id == null) {
      final row = {...r.toRow(), 'user_id': userId};
      final id = await _db.insert('reminders', row);
      return ReminderItem.fromRow({...row, 'id': id});
    }
    await _db.update('reminders', {...r.toRow(), 'user_id': userId}, where: 'id = ? AND user_id = ?', whereArgs: [r.id, userId]);
    return r;
  }

  Future<void> deleteReminder(int id) => _db.delete('reminders', where: 'id = ? AND user_id = ?', whereArgs: [id, userId]);
}

class MedicationSaveException implements Exception {
  const MedicationSaveException(this.message);
  final String message;
  @override
  String toString() => message;
}

String medicationIdentity(Medication m) =>
    [m.name, m.strength, m.form.name].map((s) => s.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ')).join('|');

void validateMedication(Medication m) {
  if (m.name.trim().isEmpty) throw MedicationSaveException(tr('Scrie denumirea medicamentului.'));
  if (!m.dose.isFinite || m.dose < 0 || !m.stock.isFinite || (m.stock < 0 && m.stock != -1)) {
    throw MedicationSaveException(tr('Verifică doza și stocul.'));
  }
  if (m.times.isEmpty || m.times.length > 8) throw MedicationSaveException(tr('Alege între 1 și 8 ore pe zi.'));
  if (m.times.any((t) => !RegExp(r'^(?:[01]\d|2[0-3]):[0-5]\d$').hasMatch(t)) || sortTimes(m.times).length != m.times.length) {
    throw MedicationSaveException(tr('Alege ore valide și diferite pentru fiecare doză.'));
  }
}
