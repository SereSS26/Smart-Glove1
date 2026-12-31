import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../l10n/messages.dart';
import '../../app.dart';
import '../../core/adaptive_row.dart';
import '../../core/format.dart';
import '../../core/glove_source.dart';
import '../../core/strings.dart';
import '../../core/tests.dart';
import '../../core/fit_words.dart';
import '../../core/theme.dart';
import '../../core/leave_guard.dart';
import '../../core/widgets.dart';
import '../../data/medications.dart';
import '../../data/motor_state.dart';
import '../../state/motor_state_provider.dart';
import '../../state/providers.dart';
import '../../state/reminder_providers.dart';
import '../../ui/ui.dart';
import '../medications/scan_screen.dart';
import '../tests/test_picker_screen.dart';
import '../tests/test_runner_screen.dart';
import 'add_sheet.dart';
import 'medication_form.dart';
import 'reminder_edit_screen.dart';
import '../../services/feedback.dart';

class _MotorStateQuickCard extends ConsumerWidget {
  const _MotorStateQuickCard();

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
          Row(
            children: [
              Expanded(child: SectionLabel(tr('Cum te simți acum?'))),
              if (todayLatest != null)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                  decoration: ShapeDecoration(color: AppColors.accentSoft, shape: const StadiumBorder()),
                  child: Text(
                    '${todayLatest.kind.shortLabel} · ${Fmt.time(todayLatest.at)}',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.accentDark),
                  ),
                ),
            ],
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
                          color: selected ? opt.$3 : AppColors.surfaceRaised,
                          shape: smooth(
                            18,
                            side: BorderSide(color: selected ? motorStateColor(opt.$1) : AppColors.border, width: selected ? 2 : 1),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            onTap: () => log(opt.$1),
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
                                          fontWeight: FontWeight.w800,
                                          color: selected ? opt.$4 : AppColors.text,
                                        ),
                                      ),
                                    ),
                                    if (opt.$1.tag.isNotEmpty)
                                      Text(
                                        opt.$1.tag,
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w800,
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

class _QuickScanBar extends StatelessWidget {
  const _QuickScanBar({required this.onScanCode, required this.onScanPhoto});

  final VoidCallback onScanCode;
  final VoidCallback onScanPhoto;

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    final textScale = MediaQuery.textScalerOf(context).scale(16) / 16;
    return LayoutBuilder(
      builder: (context, constraints) {
        final sideBySide = constraints.maxWidth >= 320 && textScale <= 1.25;
        final btnStyle = OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12));
        final qrBtn = OutlinedButton.icon(
          onPressed: onScanCode,
          style: btnStyle,
          icon: const Icon(Symbols.qr_code_scanner_rounded, size: 22),
          label: FittedBox(fit: BoxFit.scaleDown, child: Text(tr('Scanează'), maxLines: 1, softWrap: false)),
        );
        final photoBtn = OutlinedButton.icon(
          onPressed: onScanPhoto,
          style: btnStyle,
          icon: const Icon(Symbols.photo_camera_rounded, size: 22),
          label: FittedBox(fit: BoxFit.scaleDown, child: Text(tr('Poză rețetă'), maxLines: 1, softWrap: false)),
        );
        if (sideBySide) {
          return Row(
            children: [
              Expanded(child: qrBtn),
              const SizedBox(width: 10),
              Expanded(child: photoBtn),
            ],
          );
        }
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [qrBtn, const SizedBox(height: 10), photoBtn]);
      },
    );
  }
}

/// Fila Notificări: dozele și testele de azi, medicamentele cu stocul lor și celelalte remindere.
class RemindersScreen extends ConsumerStatefulWidget {
  const RemindersScreen({super.key});

  @override
  ConsumerState<RemindersScreen> createState() => _RemindersScreenState();
}

class _RemindersScreenState extends ConsumerState<RemindersScreen> with WidgetsBindingObserver {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Stările („e ora acum”, „nebifat”) depind de ceas: redesenăm la fiecare minut.
    _tick = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tick?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // O doză bifată din notificare, cu aplicația în fundal, trebuie să apară și aici.
    if (state == AppLifecycleState.resumed) ref.read(remindersActionsProvider).refresh();
  }

  void _add() => showAddSheet(context);

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    final async = ref.watch(remindersDataProvider);
    final scheduleError = ref.watch(reminderScheduleErrorProvider);
    return AppPage(
      title: tr(S.tabReminders),
      showBack: false,
      trailing: FilledButton.tonalIcon(
        onPressed: _add,
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 48),
          backgroundColor: AppColors.accentSoft,
          foregroundColor: AppColors.accentDark,
        ),
        icon: const Icon(Symbols.add_rounded),
        label: Text(tr('Adaugă'), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
      ),
      children: [
        _QuickScanBar(
          onScanCode: () =>
              Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ScanScreen(target: ScanTarget.package))),
          onScanPhoto: () =>
              Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ScanScreen(target: ScanTarget.prescription))),
        ),
        const SizedBox(height: 12),
        if (kIsWeb) ...[
          AppCard(
            child: Text(
              tr('Versiunea din browser nu trimite notificări. Orele dozelor rămân afișate aici.'),
              style: TextStyle(fontSize: 17, height: 1.4),
            ),
          ),
          const SizedBox(height: 12),
        ],
        if (scheduleError != null) ...[
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(scheduleError, style: const TextStyle(fontSize: 17)),
                const SizedBox(height: 10),
                OutlinedButton(
                  onPressed: () => ref.read(remindersActionsProvider).reschedule(),
                  child: Text(tr('Reîncearcă notificările')),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        ...async.when(
          data: (d) => _content(d),
          loading: () => const [SkeletonCard(), SizedBox(height: 12), SkeletonCard(lines: 4)],
          error: (_, _) => [
            ErrorCard(message: tr('Nu am putut citi reminderele.'), onRetry: () => ref.read(remindersActionsProvider).refresh()),
          ],
        ),
      ],
    );
  }

  List<Widget> _content(RemindersData d) {
    final now = DateTime.now();
    if (dayOf(now) != d.day) {
      // A trecut miezul nopții: citim ziua nouă.
      WidgetsBinding.instance.addPostFrameCallback((_) => ref.read(remindersActionsProvider).refresh());
    }
    if (d.meds.isEmpty && d.reminders.isEmpty) {
      return [
        AppCard(
          child: EmptyState(
            icon: Symbols.medication_rounded,
            text: kIsWeb
                ? tr('Adaugă medicamentele tale ca să vezi orele dozelor și stocul disponibil.')
                : tr('Adaugă medicamentele tale: îți amintim de fiecare doză și îți spunem când se termină cutia.'),
            actionLabel: tr('Adaugă un medicament'),
            onAction: _add,
          ),
        ),
        const SizedBox(height: 12),
        const _MotorStateQuickCard(),
      ];
    }
    final plan = d.plan(now);
    final counted = plan.where((e) => e.counts).toList();
    final done = counted.where((e) => e.finished).length;
    return [
      for (final m in d.lowStock) ...[_LowStockBanner(med: m, onBuy: () => _buy(m)), const SizedBox(height: 10)],
      _Today(plan: plan, done: done, total: counted.length),
      const SizedBox(height: 14),
      AppCard(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        child: plan.isEmpty
            ? Padding(
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: Text(tr('Nimic programat azi.'), style: TextStyle(fontSize: 17, color: AppColors.textMuted)),
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < plan.length; i++) ...[
                    if (i > 0) Divider(height: 1, color: AppColors.divider),
                    _PlanRow(
                      entry: plan[i],
                      onTaken: () => _taken(plan[i]),
                      onSnooze: () => _snooze(plan[i]),
                      onSkip: () => ref.read(remindersActionsProvider).skip(plan[i].med!, plan[i].at),
                      onUndo: () => _confirmUndo(plan[i]),
                      onTest: _startTest,
                    ),
                  ],
                ],
              ),
      ),
      const SizedBox(height: 12),
      const _MotorStateQuickCard(),
      Padding(padding: EdgeInsets.fromLTRB(4, 20, 4, 8), child: SectionLabel(tr('Medicamentele mele'))),
      if (d.meds.isEmpty)
        AppCard(
          child: EmptyState(
            icon: Symbols.medication_rounded,
            text: tr('Niciun medicament încă.'),
            actionLabel: tr('Adaugă un medicament'),
            onAction: _add,
          ),
        ),
      for (final m in d.meds) ...[
        _MedCard(
          med: m,
          onOpen: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => MedicationEditScreen(medication: m))),
          onBuy: () => _buy(m),
        ),
        const SizedBox(height: 10),
      ],
      Padding(padding: EdgeInsets.fromLTRB(4, 10, 4, 8), child: SectionLabel(tr('Alte remindere'))),
      SettingsGroup(
        children: [
          for (final r in d.reminders) _ReminderRow(reminder: r),
          NavRow(
            icon: Symbols.add_alert_rounded,
            title: d.reminders.isEmpty ? tr('Pune un reminder pentru testul zilnic') : tr('Adaugă un reminder'),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => ReminderEditScreen(kind: d.reminders.isEmpty ? ReminderKind.test : ReminderKind.other),
              ),
            ),
          ),
        ],
      ),
    ];
  }

  Future<void> _taken(PlanEntry e) async {
    Haptics.medium();
    final m = e.med!;
    await ref.read(remindersActionsProvider).markTaken(m, e.at);
    showMessage(
      tr('Am notat: {0}, {1}.', [latin(m.title), Fmt.time(DateTime.now())]),
      actionLabel: tr('Anulează'),
      onAction: () => ref.read(remindersActionsProvider).undo(m, e.at),
    );
  }

  Future<void> _snooze(PlanEntry e) async {
    await ref.read(remindersActionsProvider).snooze(e.med!, e.at);
    showMessage(tr('Îți amintim din nou peste 10 minute.'));
  }

  Future<void> _confirmUndo(PlanEntry e) async {
    final ok = await confirmDialog(
      context,
      title: tr('Anulezi bifa?'),
      body: tr('{0} de la {1} redevine nebifat, iar doza se pune înapoi în stoc.', [e.med!.title, e.time]),
      confirmLabel: tr('Da, anulează'),
      cancelLabel: tr('Nu'),
    );
    if (ok) await ref.read(remindersActionsProvider).undo(e.med!, e.at);
  }

  void _startTest() {
    final connected = ref.read(connectionProvider) == GloveConnection.connected && !ref.read(liveProvider).stale;
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => connected ? const TestRunnerScreen(tests: TestKind.assessment) : const TestPickerScreen()),
    );
  }

  Future<void> _buy(Medication m) => showBuySheet(context, ref, m);
}

/// „Am cumpărat”: câte unități intră în stoc (implicit o cutie).
Future<void> showBuySheet(BuildContext context, WidgetRef ref, Medication m) {
  final pack = m.packSize > 0 ? m.packSize : 30;
  var qty = pack.toDouble();
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(AppSizes.pagePadding, 0, AppSizes.pagePadding, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FitWords.text(tr('Ai cumpărat {0}', [m.title]), style: Theme.of(c).textTheme.titleLarge),
              const SizedBox(height: 4),
              Text(tr('Acum ai {0} {1}.', [Fmt.stock(m.stock), m.form.plural]), style: TextStyle(fontSize: 16, color: AppColors.textMuted)),
              const SizedBox(height: 16),
              Center(
                child: StepperField(
                  value: Fmt.stock(qty),
                  valueWidth: 80,
                  minusLabel: tr('Mai puține'),
                  plusLabel: tr('Mai multe'),
                  onMinus: qty > 1 ? () => set(() => qty -= 1) : null,
                  onPlus: () => set(() => qty += 1),
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final n in [1, 2, 3])
                    ToggleChip(
                      label: n == 1 ? tr('o cutie ({0})', [pack]) : tr('{0} cutii ({1})', [n, pack * n]),
                      selected: qty == pack * n,
                      onTap: () => set(() => qty = (pack * n).toDouble()),
                    ),
                ],
              ),
              const SizedBox(height: 20),
              GradientButton(
                label: tr('Adaugă {0} în stoc', [Fmt.stock(qty)]),
                icon: Symbols.add_shopping_cart_rounded,
                onPressed: () async {
                  Navigator.pop(c);
                  await ref.read(remindersActionsProvider).addStock(m, qty);
                  showMessage(tr('Stocul de {0} a crescut la {1}.', [m.name, Fmt.stock(m.stock + qty)]));
                },
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Ziua dintr-o privire: inelul cu câte un arc pentru fiecare doză, cât s-a făcut și ce urmează.
class _Today extends StatelessWidget {
  const _Today({required this.plan, required this.done, required this.total});

  final List<PlanEntry> plan;
  final int done, total;

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    final next = plan.where((e) => e.counts && !e.finished && e.status != PlanStatus.missed).firstOrNull;
    final text = Semantics(
      header: true,
      child: Headline(
        total == 0 ? tr('Azi') : tr('Azi · {0} din {1} făcute', [done, total]),
        size: 26,
        detail: switch (next) {
          _ when total == 0 => null,
          null => done == total ? tr('Ai terminat pe azi.') : null,
          final e when e.status == PlanStatus.due => '${tr('e ora acum')}: ${_name(e)}',
          final e => tr('Urmează la {0}: {1}', [Fmt.time(e.status == PlanStatus.snoozed ? e.doneAt! : e.at), _name(e)]),
        },
      ),
    );
    if (total == 0) return text;
    final ring = DayRing(
      size: 104,
      parts: [
        for (final e in plan)
          if (e.counts)
            switch (e.status) {
              PlanStatus.done => AppColors.ok,
              PlanStatus.skipped => AppColors.mutedDot,
              PlanStatus.due || PlanStatus.snoozed => AppColors.accent,
              PlanStatus.missed => AppColors.bad,
              _ => null,
            },
      ],
    );
    return MediaQuery.textScalerOf(context).scale(16) > 22
        ? Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 12, children: [ring, text])
        : Row(
            children: [
              ring,
              const SizedBox(width: 18),
              Expanded(child: text),
            ],
          );
  }

  static String _name(PlanEntry e) => e.med == null ? e.reminder!.title : latin(e.med!.title);
}

class _LowStockBanner extends StatelessWidget {
  const _LowStockBanner({required this.med, required this.onBuy});

  final Medication med;
  final VoidCallback onBuy;

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    final days = med.daysLeft!.floor();
    return Container(
      padding: const EdgeInsetsDirectional.fromSTEB(14, 12, 8, 12),
      decoration: ShapeDecoration(
        color: AppColors.warningBg,
        shape: smooth(20, side: hairline(AppColors.warningBorder)),
      ),
      child: AdaptiveRow(
        minChildWidth: 170,
        spacing: 0,
        side: TextButton(
          onPressed: onBuy,
          child: Text(
            tr('Am cumpărat'),
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.warningFg),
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
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.warningFg),
              ),
            ),
          ],
        ),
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
        fontWeight: FontWeight.w800,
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
                  fontWeight: FontWeight.w800,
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
              fontWeight: e.status == PlanStatus.due ? FontWeight.w700 : FontWeight.w400,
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
        if (m != null && e.status == PlanStatus.done)
          Semantics(
            hint: tr('apasă ca să anulezi bifa'),
            child: InkWell(onTap: onUndo, child: row),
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
                        onPressed: onTaken,
                        style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
                        child: Text(tr('Am luat totuși')),
                      ),
                      TextButton(
                        onPressed: onSkip,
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
                          onPressed: onSnooze,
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

class _MedCard extends StatelessWidget {
  const _MedCard({required this.med, required this.onOpen, required this.onBuy});

  final Medication med;
  final VoidCallback onOpen;
  final VoidCallback onBuy;

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    final m = med;
    final days = m.daysLeft;
    final left = days == null
        ? ''
        : tr(' · ajunge {0}', [
            days.floor() == 1 ? tr('o zi') : tr('{0} zile', [days.floor()]),
          ]);
    return AppCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: onOpen,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(AppSizes.radius)),
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(14, 14, 8, 8),
              child: Row(
                children: [
                  PillAvatar(color: m.swatch),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        FitWords.text(m.title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                        Text(
                          tr('{0} · {1} {2}/zi · {3}', [
                            m.doseShort,
                            m.times.length,
                            m.times.length == 1 ? tr('administrare') : tr('administrări'),
                            m.times.join(', '),
                          ]),
                          style: TextStyle(fontSize: 15, color: AppColors.textMuted),
                        ),
                      ],
                    ),
                  ),
                  Icon(Symbols.chevron_right_rounded, color: AppColors.textMuted),
                ],
              ),
            ),
          ),
          if (m.note.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
              child: Text(m.note, style: const TextStyle(fontSize: 17)),
            ),
          if (m.hasStock && m.packSize > 0)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 4, 14, 0),
              child: StockBar(fraction: m.stockFraction, low: m.lowStock),
            ),
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(14, 4, 6, 6),
            child: AdaptiveRow(
              minChildWidth: 140,
              spacing: 0,
              side: TextButton.icon(
                onPressed: m.hasStock ? onBuy : onOpen,
                style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                icon: const Icon(Symbols.add_shopping_cart_rounded, size: 20),
                label: Text(m.hasStock ? tr('Am cumpărat') : tr('Adaugă stoc')),
              ),
              child: FitWords.text(
                m.hasStock ? tr('{0} buc.{1}', [Fmt.stock(m.stock), left]) : tr('Stoc necompletat'),
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: m.lowStock ? AppColors.badFg : AppColors.textMuted),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ReminderRow extends ConsumerWidget {
  const _ReminderRow({required this.reminder});

  final ReminderItem reminder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = reminder;
    return Row(
      children: [
        Expanded(
          child: NavRow(
            icon: r.kind == ReminderKind.test ? Symbols.ecg_heart_rounded : Symbols.notifications_rounded,
            iconColor: r.kind == ReminderKind.test ? AppColors.healthRed : AppColors.mod,
            title: r.title,
            subtitle: '${r.time} · ${r.daysLabel}',
            arrow: false,
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ReminderEditScreen(reminder: r))),
          ),
        ),
        AppSwitch(
          value: r.enabled,
          label: r.title,
          onChanged: (v) => ref.read(remindersActionsProvider).saveReminder(r.copyWith(enabled: v)),
        ),
        const SizedBox(width: 6),
      ],
    );
  }
}
