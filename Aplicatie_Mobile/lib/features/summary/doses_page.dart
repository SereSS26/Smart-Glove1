import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../core/theme.dart';
import '../../data/medications.dart';
import '../../l10n/messages.dart';
import '../../state/reminder_providers.dart';
import '../../ui/ui.dart';
import '../reminders/medication_form.dart';
import '../reminders/reminders_screen.dart';
import '../reminders/today_plan.dart';
import 'summary_data.dart';

/// Dozele de azi: inelul zilei, ce urmează și programul, cu butoanele lui.
class DosesPage extends ConsumerWidget {
  const DosesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tr = translationsOf(context);
    final data = ref.watch(remindersDataProvider).value;
    final plan = ref.watch(todayPlanProvider);
    if (data == null || plan == null) return const Column(children: [SkeletonCard(), SizedBox(height: 12), SkeletonCard(lines: 4)]);
    void open(Widget screen) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));
    if (data.meds.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 12),
          EmptyState(
            icon: Symbols.pill_rounded,
            text: tr('Niciun medicament încă.'),
            actionLabel: tr('Adaugă un medicament'),
            onAction: () => open(const MedicationEditScreen()),
          ),
          const MotorStateCard(),
        ],
      );
    }
    final doses = plan.where((e) => e.isDose).toList();
    final taken = doses.where((e) => e.status == PlanStatus.done).length;
    final next = nextInPlan(plan);
    final finding =
        dosesToDo(plan) ??
        (next == null ? (title: tr('Gata pe azi'), text: tr('Azi nu mai ai nicio doză de luat.')) : (title: tr('Ești la zi'), text: next));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 10),
        if (doses.isNotEmpty) ...[
          Center(
            child: Semantics(
              label: '${tr('Doze luate')}: ${tr('{0} din {1}', [taken, doses.length])}',
              child: DayRing(size: 236, parts: planColors(doses), value: '$taken/${doses.length}', caption: tr('luate azi')),
            ),
          ),
          const SizedBox(height: 24),
        ],
        Headline(finding.title, detail: finding.text),
        const SizedBox(height: 18),
        for (final m in data.lowStock) ...[LowStockBanner(med: m, onBuy: () => showBuySheet(context, ref, m)), const SizedBox(height: 10)],
        TodayPlan(plan: plan),
        const SizedBox(height: 12),
        const MotorStateCard(),
        const SizedBox(height: 12),
        CapsuleRow(
          icon: Symbols.medication_rounded,
          color: AppColors.healthCyan,
          title: tr('Toate medicamentele'),
          detail: '${data.meds.length}',
          onTap: () => open(const RemindersScreen()),
        ),
      ],
    );
  }
}
