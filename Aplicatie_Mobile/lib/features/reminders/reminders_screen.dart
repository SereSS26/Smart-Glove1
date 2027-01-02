import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../l10n/messages.dart';
import '../../app.dart' show showMessage;
import '../../core/adaptive_row.dart';
import '../../core/format.dart';
import '../../core/strings.dart';
import '../../core/fit_words.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/medications.dart';
import '../../state/reminder_providers.dart';
import '../../ui/ui.dart';
import '../medications/scan_screen.dart';
import 'add_sheet.dart';
import 'medication_form.dart';
import 'reminder_edit_screen.dart';
import 'today_plan.dart';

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

/// Medicamentele: programul de azi, fiecare medicament cu stocul lui și celelalte remindere.
class RemindersScreen extends ConsumerWidget {
  const RemindersScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tr = translationsOf(context);
    final actions = ref.read(remindersActionsProvider);
    final scheduleError = ref.watch(reminderScheduleErrorProvider);
    void add() => showAddSheet(context);
    return Scaffold(
      body: AppPage(
        title: tr(S.medications),
        trailing: RoundIconButton(icon: Symbols.add_rounded, label: tr('Adaugă'), onPressed: add),
        children: [
          if (kIsWeb) ...[
            AppCard(
              child: Text(
                tr('Versiunea din browser nu trimite notificări. Orele dozelor rămân afișate aici.'),
                style: const TextStyle(fontSize: 16, height: 1.4),
              ),
            ),
            const SizedBox(height: 14),
          ],
          if (scheduleError != null) ...[
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(scheduleError, style: const TextStyle(fontSize: 17)),
                  const SizedBox(height: 12),
                  OutlinedButton(onPressed: actions.reschedule, child: Text(tr('Reîncearcă notificările'))),
                ],
              ),
            ),
            const SizedBox(height: 14),
          ],
          ...ref
              .watch(remindersDataProvider)
              .when(
                skipLoadingOnReload: true,
                data: (d) => _content(context, ref, d, add),
                loading: () => const [SkeletonCard(), SizedBox(height: 12), SkeletonCard(lines: 4)],
                error: (_, _) => [ErrorCard(message: tr('Nu am putut citi reminderele.'), onRetry: actions.refresh)],
              ),
        ],
      ),
    );
  }

  List<Widget> _content(BuildContext context, WidgetRef ref, RemindersData d, VoidCallback add) {
    void open(Widget screen) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));
    Widget label(String text) => Padding(padding: const EdgeInsets.fromLTRB(4, 26, 4, 10), child: SectionLabel(text));
    final scan = _QuickScanBar(
      onScanCode: () => open(const ScanScreen(target: ScanTarget.package)),
      onScanPhoto: () => open(const ScanScreen(target: ScanTarget.prescription)),
    );
    if (d.meds.isEmpty && d.reminders.isEmpty) {
      return [
        EmptyState(
          icon: Symbols.pill_rounded,
          text: kIsWeb
              ? tr('Adaugă medicamentele tale ca să vezi orele dozelor și stocul disponibil.')
              : tr('Adaugă medicamentele tale: îți amintim de fiecare doză și îți spunem când se termină cutia.'),
          actionLabel: tr('Adaugă un medicament'),
          onAction: add,
        ),
        scan,
        const SizedBox(height: 14),
        const MotorStateCard(),
      ];
    }
    final plan = ref.watch(todayPlanProvider) ?? const <PlanEntry>[];
    void buy(Medication m) => showBuySheet(context, ref, m);
    return [
      for (final m in d.lowStock) ...[LowStockBanner(med: m, onBuy: () => buy(m)), const SizedBox(height: 10)],
      _Today(plan: plan),
      const SizedBox(height: 16),
      TodayPlan(plan: plan),
      const SizedBox(height: 12),
      const MotorStateCard(),
      label(tr('Medicamentele mele')),
      if (d.meds.isEmpty)
        AppCard(
          child: EmptyState(
            icon: Symbols.pill_rounded,
            text: tr('Niciun medicament încă.'),
            actionLabel: tr('Adaugă un medicament'),
            onAction: add,
          ),
        ),
      for (final m in d.meds) ...[
        _MedCard(
          med: m,
          onOpen: () => open(MedicationEditScreen(medication: m)),
          onBuy: () => buy(m),
        ),
        const SizedBox(height: 10),
      ],
      const SizedBox(height: 4),
      scan,
      label(tr('Alte remindere')),
      SettingsGroup(
        icons: true,
        children: [
          for (final r in d.reminders) _ReminderRow(reminder: r),
          NavRow(
            icon: Symbols.add_alert_rounded,
            title: d.reminders.isEmpty ? tr('Pune un reminder pentru testul zilnic') : tr('Adaugă un reminder'),
            onTap: () => open(ReminderEditScreen(kind: d.reminders.isEmpty ? ReminderKind.test : ReminderKind.other)),
          ),
        ],
      ),
    ];
  }
}

/// „Am cumpărat”: câte unități intră în stoc (implicit o cutie).
Future<void> showBuySheet(BuildContext context, WidgetRef ref, Medication m) {
  final pack = m.packSize > 0 ? m.packSize : 30;
  var qty = pack.toDouble();
  return showAppSheet<void>(
    context,
    (_) => StatefulBuilder(
      builder: (c, set) => AppSheet(
        title: tr('Ai cumpărat {0}', [m.title]),
        subtitle: tr('Acum ai {0} {1}.', [Fmt.stock(m.stock), m.stock == 1 ? m.form.label : m.form.plural]),
        children: [
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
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
                const SizedBox(height: 14),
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
              ],
            ),
          ),
          const SizedBox(height: 16),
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
  );
}

/// Ziua dintr-o privire: inelul cu câte un arc pentru fiecare doză, cât s-a făcut și ce urmează.
class _Today extends StatelessWidget {
  const _Today({required this.plan});

  final List<PlanEntry> plan;

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    final counted = plan.where((e) => e.counts).toList();
    final done = counted.where((e) => e.finished).length;
    final text = Semantics(
      header: true,
      child: Headline(
        counted.isEmpty ? tr('Azi') : tr('Azi · {0} din {1} făcute', [done, counted.length]),
        detail: nextInPlan(plan) ?? (counted.isNotEmpty && done == counted.length ? tr('Ai terminat pe azi.') : null),
      ),
    );
    if (counted.isEmpty) return text;
    final ring = DayRing(size: 104, parts: planColors(plan));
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
          Pressable(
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
                        FitWords.text(m.title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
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
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: m.lowStock ? AppColors.badFg : AppColors.textMuted),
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
