import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../core/fit_words.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import '../l10n/messages.dart';
import '../services/ai_progress_report.dart';

/// Raportul automat de progres de la finalul unei sesiuni sau evaluări.
class AiReportCard extends StatefulWidget {
  const AiReportCard({super.key, required this.report});

  final AiProgressReport report;

  @override
  State<AiReportCard> createState() => _AiReportCardState();
}

class _AiReportCardState extends State<AiReportCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    final report = widget.report;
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
                    Wrap(
                      spacing: 10,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        SectionLabel(tr('Raport automat')),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
                          child: FitWords.text(
                            tag,
                            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: fg),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    FitWords.text(report.headline, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, height: 1.2)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(_together(report.summary), style: const TextStyle(fontSize: 16, height: 1.4)),
          if (_expanded) ...[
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
                          Expanded(child: Text(_together(report.highlights[i]), style: const TextStyle(fontSize: 15, height: 1.35))),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
            const SizedBox(height: 10),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Symbols.lightbulb_rounded, size: 20, color: AppColors.accentDark),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    report.guidance,
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, height: 1.35, color: AppColors.text),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(report.disclaimer, style: TextStyle(fontSize: 14, height: 1.35, color: AppColors.textMuted)),
          ],
          const SizedBox(height: 6),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 6)),
              onPressed: () => setState(() => _expanded = !_expanded),
              icon: Icon(_expanded ? Symbols.expand_less_rounded : Symbols.expand_more_rounded, size: 20),
              label: Text(_expanded ? tr('Ascunde detaliile') : tr('Vezi detalii'), style: const TextStyle(fontSize: 16)),
            ),
          ),
        ],
      ),
    );
  }
}

/// Numărul și semnul „%” rămân pe același rând.
String _together(String text) => text.replaceAll(' %', '\u00A0%');
