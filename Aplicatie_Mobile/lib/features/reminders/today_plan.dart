import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../app.dart';
import '../../core/adaptive_row.dart';
import '../../core/fit_words.dart';
import '../../core/format.dart';
import '../../core/glove_source.dart';
import '../../core/leave_guard.dart';
import '../../core/tap_pause.dart';
import '../../core/tests.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/medications.dart';
import '../../data/motor_state.dart';
import '../../l10n/messages.dart';
import '../../services/feedback.dart';
import '../../state/motor_state_provider.dart';
import '../../state/providers.dart';
import '../../state/reminder_providers.dart';
import '../../ui/ui.dart';
import '../tests/test_picker_screen.dart';
import '../tests/test_runner_screen.dart';

/// Bifează doza; cât e mesajul pe ecran, se poate anula.
Future<void> takeDose(WidgetRef ref, PlanEntry e) async {
  Haptics.medium();
  final m = e.med!;
  final actions = ref.read(remindersActionsProvider);
  await actions.markTaken(m, e.at);
  showMessage(
    tr('Am notat: {0}, {1}.', [latin(m.title), Fmt.time(DateTime.now())]),
    actionLabel: tr('Anulează'),
    onAction: () => actions.undo(m, e.at),
  );
}

/// Ce se numără azi: inelul are câte un arc pentru fiecare, în culoarea stării lui.
List<Color?> planColors(List<PlanEntry> plan) => [
  for (final e in plan)
    if (e.counts)
      switch (e.status) {
        PlanStatus.done => AppColors.ok,
        PlanStatus.skipped => AppColors.mutedDot,
        PlanStatus.due || PlanStatus.snoozed => AppColors.accentIcon,
        PlanStatus.missed => AppColors.bad,
        _ => null,
      },
];

/// Ce urmează azi: „e ora acum: Madopar 250 mg” sau „Urmează la 21:00: Madopar 250 mg”; null = nimic.
String? nextInPlan(List<PlanEntry> plan) {
  String name(PlanEntry e) => e.med == null ? e.reminder!.title : latin(e.med!.title);
  return switch (plan.where((e) => e.counts && !e.finished && e.status != PlanStatus.missed).firstOrNull) {
    null => null,
    final e when e.status == PlanStatus.due => '${tr('e ora acum')}: ${name(e)}',
    final e => tr('Urmează la {0}: {1}', [Fmt.time(e.status == PlanStatus.snoozed ? e.doneAt! : e.at), name(e)]),
  };
}

/// Programul de azi, rând cu rând: dozele se bifează, se amână sau se sar, iar testul pornește de aici.
class TodayPlan extends ConsumerWidget {
  const TodayPlan({super.key, required this.plan});

  final List<PlanEntry> plan;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tr = translationsOf(context);
    final actions = ref.read(remindersActionsProvider);

    Future<void> snooze(PlanEntry e) async {
      final rings = ref.read(notificationsProvider).ready;
      final until = await actions.snooze(e.med!, e.at);
      showMessage(
        rings
            ? tr('Îți amintim din nou peste 10 minute.')
            // În browser nu sună nimic: se spune doar ce s-a notat.
            : tr('Am notat: {0}.', [
                '${latin(e.med!.title)}, ${tr('amânat până la {0}', [Fmt.time(until)])}',
              ]),
      );
    }

    Future<void> skip(PlanEntry e) async {
      await actions.skip(e.med!, e.at);
      showMessage(
        tr('Am notat: {0}.', ['${latin(e.med!.title)}, ${tr('sărit')}']),
        actionLabel: tr('Anulează'),
        onAction: () => actions.undo(e.med!, e.at),
      );
    }

    /// La o doză luată se întreabă, pentru că se schimbă și stocul; una sărită redevine nebifată imediat.
    Future<void> undo(PlanEntry e) async {
      final ok =
          e.status == PlanStatus.skipped ||
          await confirmDialog(
            context,
            title: tr('Anulezi bifa?'),
            body: tr('{0} de la {1} redevine nebifat, iar doza se pune înapoi în stoc.', [e.med!.title, e.time]),
            confirmLabel: tr('Da, anulează'),
            cancelLabel: tr('Nu'),
          );
      if (ok) await actions.undo(e.med!, e.at);
    }

    void startTest() {
      final connected = ref.read(connectionProvider) == GloveConnection.connected && !ref.read(liveProvider).stale;
      Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => connected ? const TestRunnerScreen(tests: TestKind.assessment) : const TestPickerScreen()),
      );
    }

    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: plan.isEmpty
          ? Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Text(tr('Nimic programat azi.'), style: TextStyle(fontSize: 17, color: AppColors.textMuted)),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, e) in plan.indexed) ...[
                  if (i > 0) const Divider(),
                  _PlanRow(
                    entry: e,
                    onTaken: () => takeDose(ref, e),
                    onSnooze: () => snooze(e),
                    onSkip: () => skip(e),
                    onUndo: () => undo(e),
                    onTest: startTest,
                  ),
                ],
              ],
            ),
    );
  }
}

class _PlanRow extends StatelessWidget {
  const _PlanRow({
    required this.entry,
    required this.onTaken,
    required this.onSnooze,
    required this.onSkip,
    required this.onUndo,
    required this.onTest,
  });

  final PlanEntry entry;
  final VoidCallback onTaken;
  final VoidCallback onSnooze;
  final VoidCallback onSkip;
  final VoidCallback onUndo;
  final VoidCallback onTest;

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    final e = entry;
    final m = e.med;
    final (IconData icon, Color color, bool fill) = switch (e.status) {
      PlanStatus.done => (Symbols.check_circle_rounded, AppColors.ok, true),
      PlanStatus.skipped => (Symbols.do_not_disturb_on_rounded, AppColors.textMuted, false),
      PlanStatus.due => (Symbols.radio_button_checked_rounded, AppColors.accent, true),
      PlanStatus.snoozed => (Symbols.snooze_rounded, AppColors.warningFg, false),
      PlanStatus.upcoming => (Symbols.radio_button_unchecked_rounded, AppColors.mutedDot, false),
      PlanStatus.missed => (Symbols.error_rounded, AppColors.bad, true),
      PlanStatus.passed => (Symbols.check_rounded, AppColors.textMuted, false),
    };
    // Pe un rând îngust, „1 cp” trece întreg pe rândul următor, nu doar „cp”.
    final dose = m != null && m.hasDose ? m.doseShort.replaceAll(' ', '\u00A0') : m?.doseShort;
    final title = m != null ? '${latin(m.title)} · $dose' : e.reminder!.title;
    final sub = switch (e.status) {
      PlanStatus.done when m != null => tr('luat la {0}', [Fmt.time(e.doneAt ?? e.at)]),
      PlanStatus.done => tr('făcut azi'),
      PlanStatus.skipped => tr('sărit'),
      PlanStatus.due when m != null => tr('e ora acum'),
      PlanStatus.due => tr('e timpul pentru test'),
      PlanStatus.snoozed => tr('amânat până la {0}', [Fmt.time(e.doneAt!)]),
      PlanStatus.missed when m != null => tr('nebifat'),
      PlanStatus.missed => tr('nefăcut încă'),
      _ => m?.note.isNotEmpty == true ? m!.note : null,
    };
    final muted = e.finished || e.status == PlanStatus.passed;
    // Coloana orei crește cu textul; cu text mare, ora stă deasupra, iar titlul și butoanele au toată lățimea.
    final timeWidth = MediaQuery.textScalerOf(context).scale(62);
    final largeText = timeWidth > 80;
    final buttonsPadding = EdgeInsetsDirectional.only(start: largeText ? 0 : timeWidth, bottom: 12);
    final time = Text(
      e.time,
      style: TextStyle(
        fontSize: 18,
        fontWeight: FontWeight.w600,
        fontFeatures: tabular,
        color: muted ? AppColors.textMuted : AppColors.text,
      ),
    );
    final status = Icon(icon, size: 24, color: color, fill: fill ? 1 : 0);
    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            if (m != null) ...[
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(color: m.swatch, shape: BoxShape.circle),
              ),
              const SizedBox(width: 6),
            ] else
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 6),
                child: Icon(e.isTest ? Symbols.ecg_heart_rounded : Symbols.notifications_rounded, size: 18, color: AppColors.textMuted),
              ),
            Expanded(
              child: FitWords.text(
                title,
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                  color: muted ? AppColors.textMuted : AppColors.text,
                  decoration: e.status == PlanStatus.skipped ? TextDecoration.lineThrough : null,
                ),
              ),
            ),
          ],
        ),
        if (sub != null)
          FitWords.text(
            sub,
            style: TextStyle(
              fontSize: 15,
              color: e.status == PlanStatus.missed
                  ? AppColors.badFg
                  : (e.status == PlanStatus.due ? AppColors.accentDark : AppColors.textMuted),
              fontWeight: e.status == PlanStatus.due ? FontWeight.w600 : FontWeight.w400,
            ),
          ),
      ],
    );
    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: largeText
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(children: [status, const SizedBox(width: 10), time]),
                const SizedBox(height: 4),
                details,
              ],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(width: timeWidth, child: time),
                status,
                const SizedBox(width: 10),
                Expanded(child: details),
              ],
            ),
    );
    final actionable = e.status == PlanStatus.due || e.status == PlanStatus.snoozed || e.status == PlanStatus.missed;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (m != null && e.finished)
          Semantics(
            hint: tr('apasă ca să anulezi bifa'),
            child: Pressable(onTap: onUndo, child: row),
          )
        else
          row,
        if (actionable && m != null)
          Padding(
            padding: buttonsPadding,
            child: e.status == PlanStatus.missed
                ? Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      OutlinedButton(
                        onPressed: steady(context, onTaken),
                        style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
                        child: Text(tr('Am luat totuși')),
                      ),
                      TextButton(
                        onPressed: steady(context, onSkip),
                        style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                        child: Text(tr('Sar peste')),
                      ),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      GradientButton(label: tr('Am luat'), icon: Symbols.check_rounded, height: 56, onPressed: onTaken),
                      if (e.status == PlanStatus.due)
                        TextButton(
                          onPressed: steady(context, onSnooze),
                          style: TextButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                          child: Text(tr('Amână 10 min')),
                        ),
                    ],
                  ),
          ),
        if (actionable && e.isTest)
          Padding(
            padding: buttonsPadding,
            child: GradientButton(label: tr('Fă testul'), icon: Symbols.play_arrow_rounded, height: 56, onPressed: onTest),
          ),
      ],
    );
  }
}

/// Mai sunt doze doar pentru câteva zile.
class LowStockBanner extends StatelessWidget {
  const LowStockBanner({super.key, required this.med, required this.onBuy});

  final Medication med;
  final VoidCallback onBuy;

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    final days = med.daysLeft!.floor();
    return Container(
      padding: const EdgeInsetsDirectional.fromSTEB(14, 12, 8, 12),
      decoration: ShapeDecoration(color: AppColors.warningBg, shape: smooth(20)),
      child: AdaptiveRow(
        minChildWidth: 170,
        spacing: 0,
        side: TextButton(
          onPressed: onBuy,
          child: Text(
            tr('Am cumpărat'),
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: AppColors.warningFg),
          ),
        ),
        child: Row(
          children: [
            Icon(Symbols.inventory_2_rounded, color: AppColors.warningFg, fill: 1),
            const SizedBox(width: 10),
            Expanded(
              child: FitWords.text(
                days <= 0
                    ? tr('S-a terminat {0}.', [med.title])
                    : tr('Mai ai {0} pentru {1}.', [
                        med.title,
                        days == 1 ? tr('o zi') : tr('{0} zile', [days]),
                      ]),
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: AppColors.warningFg),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// „Cum te simți acum?”: starea (ON, OFF, mișcări involuntare) se notează dintr-o atingere.
class MotorStateCard extends ConsumerWidget {
  const MotorStateCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tr = translationsOf(context);
    final entries = ref.watch(motorStateProvider);
    final latest = entries.isEmpty ? null : entries.first;
    final today = dayOf(DateTime.now());
    final todayLatest = latest != null && dayOf(latest.at) == today ? latest : null;

    Future<void> log(MotorStateKind kind) async {
      Haptics.selection();
      await ref.read(motorStateProvider.notifier).log(kind);
      showMessage(tr('Stare notată: {0}', [kind.label]));
    }

    return AppCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AdaptiveRow(
            minChildWidth: 140,
            side: todayLatest == null
                ? const SizedBox.shrink()
                : Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                    decoration: ShapeDecoration(color: AppColors.accentSoft, shape: const StadiumBorder()),
                    child: Text(
                      '${todayLatest.kind.shortLabel} · ${Fmt.time(todayLatest.at)}',
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.accentDark),
                    ),
                  ),
            child: SectionLabel(tr('Cum te simți acum?')),
          ),
          const SizedBox(height: 10),
          // Plăcile au aceeași înălțime, și cea fără ON / OFF.
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, opt) in [
                  (MotorStateKind.on, Symbols.check_circle_rounded, AppColors.okBg, AppColors.okFg),
                  (MotorStateKind.off, Symbols.pause_circle_rounded, AppColors.warningBg, AppColors.warningFg),
                  (MotorStateKind.dyskinesia, Symbols.waves_rounded, AppColors.healthPurpleSoft, AppColors.healthPurpleFg),
                ].indexed) ...[
                  if (i > 0) const SizedBox(width: 8),
                  Expanded(
                    child: Builder(
                      builder: (_) {
                        final selected = todayLatest?.kind == opt.$1;
                        return Material(
                          color: selected ? opt.$3 : AppColors.fill,
                          shape: smooth(18, side: selected ? BorderSide(color: motorStateColor(opt.$1), width: 2) : BorderSide.none),
                          clipBehavior: Clip.antiAlias,
                          child: Pressable(
                            onTap: steady(context, () => log(opt.$1)),
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(minHeight: 74),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(opt.$2, size: 26, fill: 1, color: selected ? opt.$4 : motorStateColor(opt.$1)),
                                    const SizedBox(height: 5),
                                    FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Text(
                                        opt.$1.shortLabel,
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w600,
                                          color: selected ? opt.$4 : AppColors.text,
                                        ),
                                      ),
                                    ),
                                    if (opt.$1.tag.isNotEmpty)
                                      Text(
                                        opt.$1.tag,
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                          color: selected ? opt.$4 : AppColors.textMuted,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
