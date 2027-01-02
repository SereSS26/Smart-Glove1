import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../l10n/messages.dart';
import '../../app.dart';
import '../../core/fit_words.dart';
import '../../core/strings.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/clinic_repository.dart';
import '../../services/feedback.dart';
import '../../state/clinic_providers.dart';
import '../../ui/ui.dart';
import '../settings/account_widgets.dart';
import '../report_preview_screen.dart';
import 'doctor_export.dart';
import 'doctor_prefs.dart';

/// Rapoarte: alegi pacienții, perioada, formatul și ce conține, apoi le trimiți (un fișier pe pacient).
class ReportsScreen extends ConsumerStatefulWidget {
  const ReportsScreen({super.key});

  @override
  ConsumerState<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends ConsumerState<ReportsScreen> {
  final _chosen = <String>{};
  late int _days = ref.read(doctorPrefsProvider).days;
  late bool _pdf = ref.read(doctorPrefsProvider).pdf;
  bool _charts = true;
  bool _sessions = true;
  bool _meds = true;
  bool _busy = false;

  Future<void> _go(List<ClinicPatient> all) async {
    final picked = all.where((p) => _chosen.contains(p.id)).toList();
    if (picked.isEmpty) return;
    setState(() => _busy = true);
    final options = ExportOptions(days: _days, pdf: _pdf, charts: _charts, sessions: _sessions, meds: _meds);
    try {
      // Un singur PDF se vede întâi pe ecran; mai multe fișiere pleacă direct în meniul de partajare.
      if (_pdf && picked.length == 1) {
        final report = await patientReport(ref, picked.single, options);
        if (mounted) await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ReportPreviewScreen(report: report)));
      } else {
        await exportPatients(ref, picked, options);
      }
    } catch (_) {
      showMessage(tr('Nu am putut face rapoartele. Verifică internetul și încearcă din nou.'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    ref.listen(doctorPrefsProvider, (prev, next) {
      if (prev != null && (prev.days != next.days || prev.pdf != next.pdf)) {
        setState(() {
          _days = next.days;
          _pdf = next.pdf;
        });
      }
    });
    final asyncPatients = ref.watch(clinicPatientsProvider);
    final patients = asyncPatients.value ?? const <ClinicPatient>[];
    final validIds = patients.map((p) => p.id).toSet();
    final validCount = _chosen.intersection(validIds).length;
    final allChosen = patients.isNotEmpty && validCount == patients.length;
    Widget label(String t) => Padding(padding: const EdgeInsets.fromLTRB(4, 20, 4, 8), child: SectionLabel(t));
    return AppPage(
      title: tr(S.tabReports),
      subtitle: tr('Un fișier pentru fiecare pacient, trimis din telefon (e-mail, WhatsApp, Drive).'),
      showBack: false,
      children: [
        label(tr('Pacienții')),
        if (asyncPatients.isLoading && patients.isEmpty)
          const SkeletonCard(lines: 4)
        else if (asyncPatients.hasError && patients.isEmpty)
          AppCard(
            child: EmptyState(
              icon: Symbols.cloud_off_rounded,
              text: tr('Lista pacienților nu s-a putut încărca. Verifică internetul și încearcă din nou.'),
              actionLabel: tr('Încearcă din nou'),
              onAction: () => ref.invalidate(clinicPatientsProvider),
            ),
          )
        else
          SettingsGroup(
            children: [
              _CheckRow(
                title: tr('Toți pacienții'),
                value: allChosen,
                onChanged: (v) => setState(() => v ? _chosen.addAll(patients.map((p) => p.id)) : _chosen.clear()),
              ),
              for (final p in patients)
                _CheckRow(
                  title: p.name,
                  subtitle: p.local ? tr('{0} · de pe acest telefon', [p.details]) : p.details,
                  leading: Avatar(initials: p.initials, size: 36),
                  value: _chosen.contains(p.id),
                  onChanged: (v) => setState(() => v ? _chosen.add(p.id) : _chosen.remove(p.id)),
                ),
            ],
          ),
        label(tr('Perioada')),
        AppSegmented<int>(
          options: [Choice(7, tr('7 zile')), Choice(30, tr('30 de zile')), Choice(90, tr('90 de zile'))],
          selected: _days,
          onChanged: (d) => setState(() => _days = d),
        ),
        label(tr('Formatul')),
        ChoiceTiles<bool>(
          options: const [
            Choice(true, 'PDF', icon: Symbols.picture_as_pdf_rounded),
            Choice(false, 'CSV', icon: Symbols.table_rows_rounded),
          ],
          selected: _pdf,
          onChanged: (v) => setState(() => _pdf = v),
        ),
        if (_pdf) ...[
          label(tr('Ce conține')),
          SettingsGroup(
            children: [
              SwitchRow(
                title: tr('Grafice'),
                subtitle: tr('tremor, degete, teste, medicamente'),
                value: _charts,
                onChanged: (v) => setState(() => _charts = v),
              ),
              SwitchRow(title: tr('Sesiuni și teste'), value: _sessions, onChanged: (v) => setState(() => _sessions = v)),
              SwitchRow(title: tr('Medicație'), value: _meds, onChanged: (v) => setState(() => _meds = v)),
            ],
          ),
        ],
        const SizedBox(height: 22),
        GradientButton(
          label: validCount == 0
              ? tr('Alege cel puțin un pacient')
              : (_pdf && validCount == 1 ? tr('Vezi raportul') : tr('Generează și trimite ({0})', [validCount])),
          icon: _pdf && validCount == 1 ? Symbols.preview_rounded : Symbols.send_rounded,
          onPressed: validCount == 0 || _busy ? null : () => _go(patients),
        ),
        if (_busy)
          const Padding(
            padding: EdgeInsets.only(top: 12),
            child: Center(child: CircularProgressIndicator()),
          ),
      ],
    );
  }
}

class _CheckRow extends StatelessWidget {
  const _CheckRow({required this.title, this.subtitle, this.leading, required this.value, required this.onChanged});

  final String title;
  final String? subtitle;
  final Widget? leading;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    void toggle() {
      Haptics.selection();
      onChanged(!value);
    }

    return Semantics(
      container: true,
      checked: value,
      child: InkWell(
        onTap: toggle,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 60),
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 6, 14, 6),
            child: Row(
              children: [
                if (leading != null) ...[leading!, const SizedBox(width: 12)],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      FitWords.text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
                      if (subtitle != null) FitWords.text(subtitle!, style: TextStyle(fontSize: 15, color: AppColors.textMuted)),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  value ? Symbols.check_circle_rounded : Symbols.radio_button_unchecked_rounded,
                  size: 28,
                  fill: 1,
                  color: value ? AppColors.accent : AppColors.mutedDot,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
