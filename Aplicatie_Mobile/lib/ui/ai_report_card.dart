import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../core/theme.dart';
import '../core/widgets.dart';
import '../l10n/messages.dart';
import '../services/ai_progress_report.dart';

/// Card modern și accesibil care afișează raportul AI de progres la finalul unei sesiuni sau evaluări.
class AiReportCard extends StatelessWidget {
  const AiReportCard({super.key, required this.report});

  final AiProgressReport report;

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    final (IconData icon, Color bg, Color fg, String tag) = switch (report.trend) {
      ProgressTrend.improved => (Symbols.trending_down_rounded, AppColors.okBg, AppColors.okFg, tr('Progres')),
      ProgressTrend.stable => (Symbols.check_circle_rounded, AppColors.accentSoft, AppColors.accentDark, tr('Stabil')),
      ProgressTrend.elevated => (Symbols.trending_up_rounded, AppColors.warningBg, AppColors.warningFg, tr('De urmărit')),
      ProgressTrend.baseline => (Symbols.auto_awesome_rounded, AppColors.accentSoft, AppColors.accentDark, tr('Reper inițial')),
    };

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12)),
                child: Icon(icon, color: fg, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SectionLabel(tr('Raport AI de progres')),
                    const SizedBox(height: 2),
                    Text(report.headline, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, height: 1.2)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
                child: Text(tag, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: fg)),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(report.summary, style: const TextStyle(fontSize: 16, height: 1.4)),
          if (report.highlights.isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.surfaceRaised,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.divider),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var i = 0; i < report.highlights.length; i++) ...[
                    if (i > 0) const SizedBox(height: 8),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Container(
                            width: 7,
                            height: 7,
                            decoration: BoxDecoration(color: fg, shape: BoxShape.circle),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(report.highlights[i], style: const TextStyle(fontSize: 15, height: 1.35)),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Symbols.lightbulb_rounded, size: 20, color: AppColors.accentDark),
              const SizedBox(width: 8),
              Expanded(
                child: Text(report.guidance, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, height: 1.35, color: AppColors.text)),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Divider(height: 1, color: AppColors.divider),
          const SizedBox(height: 8),
          Text(report.disclaimer, style: TextStyle(fontSize: 13, height: 1.35, color: AppColors.textMuted)),
        ],
      ),
    );
  }
}
