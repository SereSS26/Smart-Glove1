import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/clinic_repository.dart';
import '../../services/report_service.dart';
import '../../state/clinic_providers.dart';

/// Ce intră în export.
class ExportOptions {
  const ExportOptions({required this.days, this.pdf = true, this.charts = true, this.sessions = true, this.meds = true});
  final int days;
  final bool pdf;
  final bool charts;
  final bool sessions;
  final bool meds;
}

/// Raportul unui pacient pe ultimele zile. Exportul se notează în jurnalul pe care îl vede și pacientul.
Future<PeriodReport> patientReport(WidgetRef ref, ClinicPatient patient, ExportOptions o) async {
  final clinic = ref.read(clinicProvider);
  final now = DateTime.now();
  final detail = await loadPatientDetail(clinic, patient.id, o.days, now: now);
  await clinic.logExport(patient.id);
  return PeriodReport(
    record: detail.record,
    stats: detail.stats,
    now: now,
    adherence: detail.adherence,
    charts: o.charts,
    sessions: o.sessions,
    medication: o.meds,
  );
}

/// Un fișier pe pacient, trimise împreună prin meniul de partajare.
Future<int> exportPatients(WidgetRef ref, List<ClinicPatient> patients, ExportOptions o) async {
  final reports = [for (final p in patients) await patientReport(ref, p, o)];
  await ReportService.share(reports, pdf: o.pdf);
  return reports.length;
}
