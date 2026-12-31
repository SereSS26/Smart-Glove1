import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/messages.dart';
import '../../data/clinic_repository.dart';
import '../../data/medications.dart';
import '../../state/clinic_providers.dart';
import '../../state/providers.dart';
import 'doctor_prefs.dart';

const weeklySummaryId = 50000;

/// Textul rezumatului. Fără nume: notificarea se vede și cu telefonul blocat.
String weeklySummaryText(List<PatientSummary> all) {
  final watch = all.where((s) => s.needsAttention).length;
  final patients = '${all.length} ${all.length == 1 ? tr('pacient') : tr('pacienți')}';
  return '$patients · ${watch == 0 ? tr('niciunul de urmărit') : tr('{0} de urmărit', [watch])}.';
}

/// Programează (sau oprește) rezumatul de luni, 09:00, din datele de acum. Se reface la fiecare deschidere.
Future<void> syncWeeklySummary(WidgetRef ref) async {
  try {
    final notes = ref.read(notificationsProvider);
    if (!notes.ready) return;
    if (!ref.read(doctorPrefsProvider).weeklySummary) {
      await notes.cancelId(weeklySummaryId);
      return;
    }
    final all = await ref.read(patientSummariesProvider.future);
    await notes.scheduleOne(
      PlannedNote(
        id: weeklySummaryId,
        channel: NoteChannel.other,
        title: tr('Rezumatul săptămânii'),
        body: weeklySummaryText(all),
        payload: jsonEncode({'t': 'weekly'}),
        time: '09:00',
        weekday: DateTime.monday,
      ),
    );
  } catch (_) {
    // Offline sau eroare temporară de rețea: rezumatul se actualizează la următoarea deschidere.
  }
}
