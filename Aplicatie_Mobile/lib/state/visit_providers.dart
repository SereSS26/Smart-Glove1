import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/clinic_repository.dart';
import '../data/doctor_question.dart';
import '../data/medications.dart';
import '../l10n/messages.dart';
import '../services/visit_summary.dart';
import 'motor_state_provider.dart';
import 'providers.dart';
import 'reminder_providers.dart';

/// Ziua ultimei vizite la medic, ținută minte pentru contul curent; null = nu a spus-o nimeni.
class LastVisit extends Notifier<DateTime?> {
  late String _key;

  @override
  DateTime? build() {
    _key = 'visit.last.${ref.watch(authProvider.select((user) => user?.id))}';
    return DateTime.tryParse(ref.watch(prefsProvider).getString(_key) ?? '');
  }

  Future<void> set(DateTime day) async {
    state = dayOf(day);
    await ref.read(prefsProvider).setString(_key, state!.toIso8601String());
  }
}

final lastVisitProvider = NotifierProvider<LastVisit, DateTime?>(LastVisit.new);

/// Ce s-a întâmplat de la ultima vizită; fără o dată, din ultimele 30 de zile.
final visitSummaryProvider = FutureProvider.autoDispose<VisitSummary>((ref) async {
  ref
    ..watch(historyProvider)
    ..watch(medsVersionProvider)
    ..watch(motorStateProvider);
  final user = ref.watch(authProvider);
  final (:demoMode, :alertThreshold) = ref.watch(settingsProvider.select((s) => (demoMode: s.demoMode, alertThreshold: s.alertThreshold)));
  final now = DateTime.now();
  final since = ref.watch(lastVisitProvider) ?? DateTime(now.year, now.month, now.day - VisitSummary.usualDays + 1);
  final record = await localRecord(
    ref.watch(databaseProvider),
    patient: ClinicPatient(id: user?.id ?? '', name: user?.name ?? tr('Pacient'), age: 0, diagnosis: user?.details ?? ''),
    from: VisitSummary.loadFrom(since, now),
    to: now,
    threshold: alertThreshold,
    simulated: demoMode,
  );
  return VisitSummary.of(record, since: since, now: now);
});

/// Întrebările pentru medic ale contului curent, în ordinea în care au fost notate.
class DoctorQuestions extends Notifier<List<DoctorQuestion>> {
  @override
  List<DoctorQuestion> build() {
    final userId = ref.watch(authProvider.select((user) => user?.id));
    if (userId != null) unawaited(_load(userId));
    return const [];
  }

  Future<void> _load(String userId) async {
    final all = await ref.read(databaseProvider).doctorQuestions(userId: userId);
    if (ref.mounted && ref.read(authProvider)?.id == userId) state = all;
  }

  Future<DoctorQuestion> add(String text) => save(DoctorQuestion(text: text.trim(), createdAt: DateTime.now()));

  Future<DoctorQuestion> save(DoctorQuestion question) async {
    final saved = await ref.read(databaseProvider).saveDoctorQuestion(question);
    state = [
      for (final q in state)
        if (q.id == saved.id) saved else q,
      if (state.every((q) => q.id != saved.id)) saved,
    ];
    return saved;
  }

  Future<void> remove(DoctorQuestion question) async {
    await ref.read(databaseProvider).deleteDoctorQuestion(question.id!);
    state = [
      for (final q in state)
        if (q.id != question.id) q,
    ];
  }
}

final doctorQuestionsProvider = NotifierProvider<DoctorQuestions, List<DoctorQuestion>>(DoctorQuestions.new);
