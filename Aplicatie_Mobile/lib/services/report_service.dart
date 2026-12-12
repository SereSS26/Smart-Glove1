import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';

import '../l10n/messages.dart';
import '../core/format.dart';
import '../core/strings.dart';
import '../core/theme.dart';
import '../data/db/models.dart';
import '../data/motor_state.dart';
import 'ai_progress_report.dart';
import 'history_stats.dart';
import 'share_origin.dart';

/// Ce intră în raportul unei perioade (pacient sau medic).
class PeriodReport {
  const PeriodReport({
    required this.patient,
    required this.details,
    required this.stats,
    this.sessions = const [],
    this.tappingRate,
    this.adherence,
    this.medications = const [],
    this.motorSummary,
    this.aiReport,
    this.threshold,
    this.includeCharts = true,
    this.includeSessions = true,
  });

  final String patient;
  final String details;
  final PeriodStats stats;
  final List<SessionRecord> sessions;
  final double? tappingRate;
  final int? adherence;

  /// Rânduri de forma „Madopar 250 mg · 08:00, 14:00, 20:00”.
  final List<String> medications;
  final MotorStateSummary? motorSummary;
  final AiProgressReport? aiReport;
  final int? threshold;
  final bool includeCharts;
  final bool includeSessions;
}

/// Raportul PDF al unei perioade: cifrele, graficul cu pragul, sesiunile și medicația.
class ReportService {
  static String fileName(PeriodReport r, {int? index}) {
    final slug = r.patient.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_').replaceAll(RegExp(r'^_+|_+$'), '');
    final base = slug.isEmpty ? 'pacient' : slug;
    final suffix = index == null ? '' : '_$index';
    return 'raport_$base${suffix}_${Fmt.fileStamp(r.stats.range.start)}.pdf';
  }

  static Future<Uint8List> build(PeriodReport r, {required int threshold}) async {
    final regular = pw.Font.ttf(await rootBundle.load('assets/fonts/AtkinsonHyperlegibleNext-Regular.ttf'));
    final bold = pw.Font.ttf(await rootBundle.load('assets/fonts/AtkinsonHyperlegibleNext-Bold.ttf'));
    final script = UiMessages.scriptFonts[UiMessages.language];
    final fallback = script == null ? <pw.Font>[] : [pw.Font.ttf(await rootBundle.load('assets/fonts/scripts/$script.ttf'))];
    const paper = AppPalette.light;
    final accent = PdfColor.fromInt(paper.accent.toARGB32());
    final deep = PdfColor.fromInt(paper.accentDark.toARGB32());
    final muted = PdfColor.fromInt(paper.textMuted.toARGB32());
    final bad = PdfColor.fromInt(paper.bad.toARGB32());
    final s = r.stats;

    String pct(double? v) => v == null ? '—' : '${v.round()} %';
    final rows = <List<String>>[
      [tr('Media indicelui'), s.mean == null ? '—' : '${s.mean!.round()} (${Severity.fromIndex(s.mean!.round()).label})'],
      [tr('Față de perioada anterioară'), s.deltaPercent == null ? '—' : '${s.deltaPercent! > 0 ? '+' : ''}${s.deltaPercent} %'],
      [
        tr('Timp peste prag ({0})', [threshold]),
        pct(s.overThreshold),
      ],
      [tr('Vârf'), s.peak?.toString() ?? '—'],
      [tr('Sesiuni · zile cu teste'), '${s.sessions} · ${s.testDays}'],
      if (r.tappingRate != null)
        [
          tr('Tapping cu mănușa'),
          tr('{0} atingeri/s', [Fmt.decimal(r.tappingRate!)]),
        ],
      if (r.adherence != null) [tr('Aderență la medicamente'), '${r.adherence} %'],
      if (r.motorSummary != null && !r.motorSummary!.isEmpty)
        [tr('Stare ON / OFF'), '${r.motorSummary!.onCount} ON · ${r.motorSummary!.offCount} OFF'],
    ];
    final bars = s.bars.where((b) => b.value != null).toList();

    final doc = pw.Document(
      theme: pw.ThemeData.withFont(base: regular, bold: bold, fontFallback: fallback),
    );
    doc.addPage(
      pw.MultiPage(
        textDirection: UiMessages.language == 'ar' ? pw.TextDirection.rtl : pw.TextDirection.ltr,
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(36),
        footer: (c) => pw.Text(tr(S.pdfFooter), style: pw.TextStyle(fontSize: 9, color: muted)),
        build: (c) => [
          pw.Text(
            tr('Raport tremor · {0}', [r.patient]),
            style: pw.TextStyle(fontSize: 22, fontWeight: pw.FontWeight.bold, color: deep),
          ),
          pw.SizedBox(height: 2),
          pw.Text(
            r.details.trim().isEmpty ? s.range.label : '${r.details.trim()} · ${s.range.label}',
            style: pw.TextStyle(fontSize: 12, color: muted),
          ),
          pw.SizedBox(height: 16),
          pw.TableHelper.fromTextArray(
            data: rows,
            cellStyle: const pw.TextStyle(fontSize: 11),
            cellAlignments: {1: pw.Alignment.centerRight},
            headerCount: 0,
            border: pw.TableBorder(horizontalInside: pw.BorderSide(color: PdfColor.fromInt(paper.border.toARGB32()))),
          ),
          if (r.aiReport != null) ...[
            pw.SizedBox(height: 14),
            pw.Container(
              padding: const pw.EdgeInsets.all(10),
              decoration: pw.BoxDecoration(
                color: PdfColor.fromInt(paper.surfaceRaised.toARGB32()),
                borderRadius: pw.BorderRadius.circular(8),
                border: pw.Border.all(color: PdfColor.fromInt(paper.border.toARGB32())),
              ),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(tr('Raport AI de progres'), style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, color: deep)),
                  pw.SizedBox(height: 2),
                  pw.Text(r.aiReport!.headline, style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold)),
                  pw.SizedBox(height: 3),
                  pw.Text(r.aiReport!.summary, style: const pw.TextStyle(fontSize: 10)),
                  for (final h in r.aiReport!.highlights) ...[
                    pw.SizedBox(height: 2),
                    pw.Text('• $h', style: const pw.TextStyle(fontSize: 10)),
                  ],
                ],
              ),
            ),
          ],
          if (r.includeCharts && bars.length >= 2) ...[
            pw.SizedBox(height: 18),
            pw.Text(
              tr('Indicele de tremor (0–100), linia roșie = pragul'),
              style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold),
            ),
            pw.SizedBox(height: 8),
            pw.SizedBox(
              height: 160,
              child: pw.Chart(
                grid: pw.CartesianGrid(
                  xAxis: pw.FixedAxis.fromStrings([for (final b in bars) b.label], marginStart: 12, marginEnd: 12),
                  yAxis: pw.FixedAxis([0, 20, 40, 60, 80, 100], divisions: true),
                ),
                datasets: [
                  pw.BarDataSet(
                    color: accent,
                    width: 10,
                    data: [for (var i = 0; i < bars.length; i++) pw.PointChartValue(i.toDouble(), bars[i].value!)],
                  ),
                  pw.LineDataSet(
                    color: bad,
                    drawPoints: false,
                    lineWidth: 1,
                    data: [
                      pw.PointChartValue(0, threshold.toDouble()),
                      pw.PointChartValue((bars.length - 1).toDouble(), threshold.toDouble()),
                    ],
                  ),
                ],
              ),
            ),
          ],
          if (r.medications.isNotEmpty) ...[
            pw.SizedBox(height: 18),
            pw.Text(tr('Medicație'), style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold)),
            pw.SizedBox(height: 4),
            for (final m in r.medications) pw.Text('• $m', style: const pw.TextStyle(fontSize: 11)),
          ],
          if (r.includeSessions && r.sessions.isNotEmpty) ...[
            pw.SizedBox(height: 18),
            pw.Text(tr('Sesiuni'), style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold)),
            pw.SizedBox(height: 4),
            pw.TableHelper.fromTextArray(
              headers: [tr('Data'), tr('Fel'), tr('Durată'), tr('Indice mediu'), tr('Maxim')],
              data: [
                for (final x in r.sessions.take(60))
                  [
                    Fmt.longDate(x.startedAt),
                    switch (x.kind) {
                      SessionKind.free => tr('liberă'),
                      SessionKind.assessment => tr('evaluare'),
                      SessionKind.test => tr('test'),
                    },
                    Fmt.duration(x.duration),
                    '${x.avgIndex}',
                    '${x.maxIndex}',
                  ],
              ],
              headerStyle: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold),
              cellStyle: const pw.TextStyle(fontSize: 10),
            ),
          ],
        ],
      ),
    );
    return doc.save();
  }

  /// Scrie rapoartele în fișiere și le trimite prin meniul de partajare (câte un fișier pe raport).
  static Future<void> share(
    List<PeriodReport> reports, {
    required int threshold,
    String? csv,
    String? csvName,
    List<(String name, String content)> csvFiles = const [],
  }) async {
    final files = <XFile>[];
    for (var i = 0; i < reports.length; i++) {
      final r = reports[i];
      final name = fileName(r, index: reports.length > 1 ? i + 1 : null);
      files.add(await shareFile(name, await build(r, threshold: r.threshold ?? threshold), 'application/pdf'));
    }
    if (csv != null) {
      files.add(await shareFile(csvName ?? 'date.csv', utf8.encode('\uFEFF$csv'), 'text/csv'));
    }
    for (final (name, content) in csvFiles) {
      files.add(await shareFile(name, utf8.encode('\uFEFF$content'), 'text/csv'));
    }
    if (files.isEmpty) return;
    await SharePlus.instance.share(
      ShareParams(
        files: files,
        subject: reports.length == 1 ? tr('Raport tremor · {0}', [reports.first.patient]) : tr('Rapoarte tremor'),
        sharePositionOrigin: shareOrigin(),
      ),
    );
  }
}

/// CSV pe zile pentru medic: media, maximul, timpul peste prag, sesiunile și dozele luate.
/// Separator „;” și virgulă zecimală, ca să se deschidă corect în Excel în română.
String dailyCsv({
  required List<SampleRecord> samples,
  required List<SessionRecord> sessions,
  required Map<DateTime, int> dosesByDay,
  required DateTime from,
  required DateTime to,
  required int threshold,
}) {
  final b = StringBuffer('Data;Media indicelui;Maxim;Peste prag ($threshold) %;Sesiuni;Doze luate\n');
  final byDay = <DateTime, List<int>>{};
  for (final s in samples) {
    byDay.putIfAbsent(DateTime(s.at.year, s.at.month, s.at.day), () => []).add(s.index);
  }
  for (var d = DateTime(from.year, from.month, from.day); d.isBefore(to); d = DateTime(d.year, d.month, d.day + 1)) {
    final v = byDay[d] ?? const <int>[];
    final n = sessions.where((s) => s.startedAt.year == d.year && s.startedAt.month == d.month && s.startedAt.day == d.day).length;
    final mean = v.isEmpty ? '' : (v.reduce((a, b) => a + b) / v.length).toStringAsFixed(1).replaceAll('.', ',');
    final mx = v.isEmpty ? '' : '${v.reduce((a, b) => a > b ? a : b)}';
    final over = v.isEmpty ? '' : (100 * v.where((x) => x > threshold).length / v.length).toStringAsFixed(1).replaceAll('.', ',');
    b.writeln(
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')};$mean;$mx;$over;$n;${dosesByDay[d] ?? 0}',
    );
  }
  return b.toString();
}
