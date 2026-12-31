import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../app.dart';
import '../../core/fit_words.dart';
import '../../core/format.dart';
import '../../core/leave_guard.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/doctor_question.dart';
import '../../l10n/messages.dart';
import '../../services/period_days.dart';
import '../../services/visit_report.dart';
import '../../services/visit_summary.dart';
import '../../state/visit_providers.dart';
import '../../ui/ui.dart';
import '../history/dose_curve_card.dart';
import '../report_preview_screen.dart';

/// Pagina PDF de consultație, cu întrebările fără răspuns de acum.
Future<void> openVisitReport(BuildContext context, WidgetRef ref) async {
  final questions = [
    for (final q in ref.read(doctorQuestionsProvider))
      if (!q.answered) q.text,
  ];
  try {
    final visit = await ref.read(visitSummaryProvider.future);
    if (!context.mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ReportPreviewScreen(report: VisitReport(visit, questions: questions)),
      ),
    );
  } catch (_) {
    showMessage(tr('Nu am putut face raportul. Încearcă din nou.'));
  }
}

/// „Consultația”: întrebările pentru medic și ce s-a întâmplat de la ultima vizită, strânse pe o pagină.
class ConsultationScreen extends ConsumerWidget {
  const ConsultationScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tr = translationsOf(context);
    final visit = ref.watch(visitSummaryProvider);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: ListView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.fromLTRB(AppSizes.pagePadding, 16, AppSizes.pagePadding, 28),
              children: [
                BackHeader(title: tr('Consultația'), subtitle: tr('ce îi arăți medicului')),
                const SizedBox(height: 12),
                if (visit.value?.record.simulated ?? false) ...[
                  SimulatedBanner(tr('Date simulate · mod demonstrativ')),
                  const SizedBox(height: 12),
                ],
                const _LastVisitRow(),
                const SizedBox(height: 12),
                const _QuestionsCard(),
                const SizedBox(height: 12),
                ...visit.when(
                  skipLoadingOnReload: true,
                  loading: () => const [SkeletonCard(lines: 4), SizedBox(height: 12), SkeletonCard(lines: 5)],
                  error: (_, _) => [
                    ErrorCard(
                      message: tr('Nu am putut strânge datele pentru consultație.'),
                      onRetry: () => ref.invalidate(visitSummaryProvider),
                    ),
                  ],
                  data: (v) => [
                    _ChangesCard(v),
                    const SizedBox(height: 12),
                    _DosesCard(v),
                    const SizedBox(height: 12),
                    DoseCurveCard(curve: v.curve, threshold: v.record.patient.threshold),
                    const SizedBox(height: 12),
                    _EpisodesCard(v),
                    const SizedBox(height: 18),
                    GradientButton(
                      label: tr('Vezi pagina PDF'),
                      icon: Symbols.description_rounded,
                      onPressed: () => openVisitReport(context, ref),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      tr('Pagina strânge date. Nu pune diagnostic și nu recomandă doze.'),
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 15, color: AppColors.textMuted, height: 1.35),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Data ultimei vizite: de la ea încep toate cifrele de pe pagină.
class _LastVisitRow extends ConsumerWidget {
  const _LastVisitRow();

  Future<void> _choose(BuildContext context, WidgetRef ref) async {
    final now = DateTime.now(), today = DateTime(now.year, now.month, now.day);
    final last = ref.read(lastVisitProvider);
    final earliest = DateTime(today.year - 1, today.month, today.day);
    final day = await showDatePicker(
      context: context,
      initialDate: last == null || last.isBefore(earliest) ? today : last,
      firstDate: earliest,
      lastDate: today,
      helpText: tr('Când ai fost ultima dată la medic?'),
      cancelText: tr('Renunță'),
      confirmText: tr('Gata'),
    );
    if (day != null) await ref.read(lastVisitProvider.notifier).set(day);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tr = translationsOf(context);
    final last = ref.watch(lastVisitProvider);
    return SettingsGroup(
      children: [
        NavRow(
          icon: Symbols.event_rounded,
          title: last == null ? tr('Când ai fost ultima dată la medic?') : tr('Ultima vizită: {0}', [Fmt.fullDate(last)]),
          subtitle: last == null
              ? tr('Până alegi data, arătăm ultimele {0} de zile.', [VisitSummary.usualDays])
              : tr('De atunci încep cifrele de mai jos.'),
          onTap: () => _choose(context, ref),
        ),
      ],
    );
  }
}

/// Întrebările pentru medic: se scriu aici sau se dictează asistentului, iar după vizită se bifează.
class _QuestionsCard extends ConsumerWidget {
  const _QuestionsCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tr = translationsOf(context);
    final questions = ref.watch(doctorQuestionsProvider);
    final notifier = ref.read(doctorQuestionsProvider.notifier);
    return AppCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionLabel(tr('Întrebările mele')),
          const SizedBox(height: 4),
          if (questions.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: FitWords.text(
                tr('Notează aici ce vrei să întrebi, ca să nu uiți în cabinet.'),
                style: TextStyle(fontSize: 17, color: AppColors.textMuted, height: 1.35),
              ),
            ),
          for (final q in questions)
            Row(
              children: [
                Expanded(
                  child: MergeSemantics(
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => notifier.save(q.answer(q.answered ? null : DateTime.now())),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Row(
                          children: [
                            Checkbox(value: q.answered, onChanged: (v) => notifier.save(q.answer(v ?? false ? DateTime.now() : null))),
                            Expanded(
                              child: FitWords.text(
                                q.text,
                                style: TextStyle(
                                  fontSize: 18,
                                  height: 1.3,
                                  color: q.answered ? AppColors.textMuted : AppColors.text,
                                  decoration: q.answered ? TextDecoration.lineThrough : null,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: tr('Schimbă sau șterge întrebarea'),
                  constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                  onPressed: () => editQuestion(context, ref, q),
                  icon: Icon(Symbols.edit_rounded, color: AppColors.textMuted),
                ),
              ],
            ),
          if (questions.any((q) => q.answered))
            Text(tr('Cele bifate nu mai apar în PDF.'), style: TextStyle(fontSize: 14, color: AppColors.textMuted)),
          const SizedBox(height: 8),
          OutlineBigButton(
            icon: Symbols.add_rounded,
            title: tr('Adaugă o întrebare'),
            centered: true,
            onPressed: () => editQuestion(context, ref),
          ),
        ],
      ),
    );
  }
}

/// Foaia în care se scrie, se corectează sau se șterge o întrebare.
Future<void> editQuestion(BuildContext context, WidgetRef ref, [DoctorQuestion? question]) =>
    showModalBottomSheet<void>(context: context, isScrollControlled: true, showDragHandle: true, builder: (_) => _QuestionSheet(question));

class _QuestionSheet extends ConsumerStatefulWidget {
  const _QuestionSheet(this.question);
  final DoctorQuestion? question;

  @override
  ConsumerState<_QuestionSheet> createState() => _QuestionSheetState();
}

class _QuestionSheetState extends ConsumerState<_QuestionSheet> {
  late final _text = TextEditingController(text: widget.question?.text);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final text = _text.text.trim();
    if (text.isEmpty) return;
    final notifier = ref.read(doctorQuestionsProvider.notifier);
    final q = widget.question;
    q == null ? await notifier.add(text) : await notifier.save(q.copyWith(text: text));
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _delete() async {
    final ok = await confirmDialog(context, title: tr('Ștergi întrebarea?'), confirmLabel: tr('Șterge'), danger: true);
    if (!ok) return;
    await ref.read(doctorQuestionsProvider.notifier).remove(widget.question!);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.question == null ? tr('O întrebare pentru medic') : tr('Întrebarea ta'),
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _text,
              autofocus: true,
              minLines: 2,
              maxLines: 5,
              maxLength: 300,
              textCapitalization: TextCapitalization.sentences,
              style: const TextStyle(fontSize: 18),
              decoration: InputDecoration(hintText: tr('de exemplu: pot să beau cafea?'), hintMaxLines: 6),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 8),
            GradientButton(label: tr('Salvează'), icon: Symbols.check_rounded, onPressed: _text.text.trim().isEmpty ? null : _save),
            if (widget.question != null) ...[
              const SizedBox(height: 8),
              TextButton.icon(
                style: TextButton.styleFrom(minimumSize: const Size.fromHeight(AppSizes.touchTarget), foregroundColor: AppColors.badFg),
                onPressed: _delete,
                icon: const Icon(Symbols.delete_rounded),
                label: Text(tr('Șterge întrebarea'), style: const TextStyle(fontSize: 17)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Un rând cu punct, pentru listele de pe pagină.
class _Bullet extends StatelessWidget {
  const _Bullet(this.text, {this.icon = Symbols.circle_rounded, this.color});
  final String text;
  final IconData icon;
  final Color? color;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 22, color: color ?? AppColors.accentDark),
        const SizedBox(width: 10),
        Expanded(child: FitWords.text(text, style: const TextStyle(fontSize: 17, height: 1.3))),
      ],
    ),
  );
}

class _ChangesCard extends StatelessWidget {
  const _ChangesCard(this.visit);
  final VisitSummary visit;

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionLabel(tr('Ce s-a schimbat')),
          const SizedBox(height: 2),
          FitWords.text(
            tr('ultimele {0} zile, față de cele {0} dinainte', [visit.days]),
            style: TextStyle(fontSize: 15, color: AppColors.textMuted),
          ),
          if (visit.changes.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: FitWords.text(tr('Nicio măsurătoare în această perioadă.'), style: const TextStyle(fontSize: 17)),
            ),
          for (final c in visit.changes) ...[
            const SizedBox(height: 10),
            MergeSemantics(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  FitWords.text(c.label, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 2),
                  Wrap(
                    spacing: 10,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        Fmt.fixed(c.now, c.decimals),
                        style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800, fontFeatures: tabular),
                      ),
                      Text(
                        c.before == null ? tr('fără comparație') : tr('înainte {0}', [Fmt.fixed(c.before!, c.decimals)]),
                        style: TextStyle(fontSize: 16, color: AppColors.textMuted),
                      ),
                      if (c.percent case final percent?) DeltaBadge(percent: percent, lowerIsBetter: c.lowerIsBetter),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _DosesCard extends StatelessWidget {
  const _DosesCard(this.visit);
  final VisitSummary visit;

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    final percent = visit.adherence;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionLabel(tr('Medicamente')),
          if (visit.record.meds.isEmpty)
            _Bullet(tr('Niciun medicament în listă.'), icon: Symbols.info_rounded, color: AppColors.textMuted)
          else if (percent == null)
            _Bullet(tr('Încă nicio doză trecută în această perioadă.'), icon: Symbols.info_rounded, color: AppColors.textMuted)
          else ...[
            _Bullet(
              tr('Doze luate: {0} % ({1} din {2}).', [percent, visit.doses - visit.missedTotal, visit.doses]),
              icon: Symbols.check_circle_rounded,
              color: AppColors.okFg,
            ),
            for (final m in visit.missed) _Bullet(missedText(m), icon: Symbols.event_busy_rounded, color: AppColors.warningFg),
          ],
          if (visit.added.isNotEmpty)
            _Bullet(tr('Adăugate în listă: {0}.', [visit.added.map((m) => latin(m.title)).join(', ')]), icon: Symbols.add_circle_rounded),
        ],
      ),
    );
  }
}

class _EpisodesCard extends StatelessWidget {
  const _EpisodesCard(this.visit);
  final VisitSummary visit;

  static const _shown = 4;

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    final more = visit.alerts.length - _shown;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionLabel(tr('Episoade și stări')),
          if (visit.motor.total == 0 && visit.alerts.isEmpty && visit.impacts.isEmpty)
            _Bullet(tr('Niciun episod în această perioadă.'), icon: Symbols.info_rounded, color: AppColors.textMuted),
          if (visit.motor.total > 0) _Bullet(motorText(visit), icon: Symbols.mood_rounded),
          for (final e in visit.impacts)
            _Bullet(
              tr('{0}: impact detectat, {1}', [Fmt.dayAndTime(e.at, now: visit.now), e.outcome.label]),
              icon: Symbols.emergency_rounded,
              color: AppColors.badFg,
            ),
          for (final s in visit.alerts.take(_shown))
            _Bullet(
              alertText(s, now: visit.now),
              icon: Symbols.warning_rounded,
              color: AppColors.warningFg,
            ),
          if (more > 0) _Bullet(tr('și încă {0} sesiuni cu alerte', [more]), icon: Symbols.more_horiz_rounded, color: AppColors.textMuted),
        ],
      ),
    );
  }
}
