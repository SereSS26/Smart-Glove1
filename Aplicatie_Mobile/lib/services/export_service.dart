import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../core/contract.dart';
import '../core/format.dart';
import '../core/strings.dart';
import '../core/theme.dart';
import '../data/db/models.dart';
import '../l10n/messages.dart';
import 'ai_progress_report.dart';
import 'csv.dart';
import 'report_service.dart';
import 'share_origin.dart';

/// Raportul PDF și datele CSV ale unei singure sesiuni.
abstract final class ExportService {
  /// Un rând pe secundă.
  static String buildCsv(SessionRecord s, List<SampleRecord> samples) => Csv.build([
    [
      tr('Ora'),
      tr('Secunda'),
      tr('Frecvență, Hz'),
      tr('Mișcare, °/s'),
      tr('Indice'),
      tr('Activitate'),
      for (final finger in S.fingerNames) tr('{0}, îndoire %', [tr(finger)]),
      tr('Date simulate'),
    ],
    for (final x in samples)
      [
        x.at.toIso8601String(),
        x.at.difference(s.startedAt).inSeconds,
        x.frequency,
        x.rms,
        x.index,
        x.state.label,
        // Datele mai vechi pot avea cinci poziții; se exportă numai senzorii montați.
        for (var i = 0; i < GloveContract.fingerCount; i++) x.fingers.elementAtOrNull(i),
        s.simulated ? tr('da') : tr('nu'),
      ],
  ]);

  static Future<void> shareCsv(SessionRecord s, List<SampleRecord> samples) async {
    // BOM la început: Excel recunoaște diacriticele.
    final file = await shareFile('sesiune_${Fmt.fileStamp(s.startedAt)}.csv', utf8.encode('\uFEFF${buildCsv(s, samples)}'), 'text/csv');
    await shareAndClean([file], subject: tr('Date sesiune {0}', [Fmt.longDate(s.startedAt)]));
  }

  static Future<void> sharePdf(SessionRecord s, List<SampleRecord> samples, List<EventRecord> events, {AiProgressReport? aiReport}) async {
    final bytes = await buildPdf(s, samples, events, aiReport: aiReport);
    final file = await shareFile('raport_sesiune_${Fmt.fileStamp(s.startedAt)}.pdf', bytes, 'application/pdf');
    await shareAndClean([file], subject: tr('Raport tremor {0}', [Fmt.longDate(s.startedAt)]));
  }

  static Future<Uint8List> buildPdf(
    SessionRecord s,
    List<SampleRecord> samples,
    List<EventRecord> events, {
    AiProgressReport? aiReport,
  }) async {
    final fonts = await PdfFonts.load();
    pw.Widget title(String text) => pw.Padding(
      padding: const pw.EdgeInsets.only(top: 16, bottom: 5),
      child: pw.Text(text, style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold)),
    );
    final doc = pw.Document(title: tr('Raport de tremor'), author: S.appTitle);
    doc.addPage(
      pw.MultiPage(
        pageTheme: pw.PageTheme(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.fromLTRB(36, 34, 36, 30),
          theme: fonts.theme,
          textDirection: PdfFonts.direction,
          buildForeground: s.simulated ? (_) => simulatedWatermark() : null,
        ),
        footer: pdfFooter,
        build: (_) => [
          pw.Text(
            tr('Raport de tremor'),
            style: pw.TextStyle(fontSize: 22, fontWeight: pw.FontWeight.bold, color: PdfInk.deep),
          ),
          pw.SizedBox(height: 3),
          pw.Text(
            [Fmt.longDate(s.startedAt), Fmt.duration(s.duration), s.activity.label, if (s.simulated) tr('date simulate')].join(' · '),
            style: pw.TextStyle(fontSize: 12, color: PdfInk.muted),
          ),
          pw.SizedBox(height: 14),
          pw.TableHelper.fromTextArray(
            border: null,
            headerAlignment: PdfFonts.start,
            cellAlignment: PdfFonts.start,
            headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: PdfInk.muted, fontSize: 11),
            cellStyle: const pw.TextStyle(fontSize: 13),
            tableDirection: PdfFonts.direction,
            headers: PdfFonts.row([tr(S.durationLabel), tr(S.avgFrequency), tr(S.avgIndex), tr(S.maxIndex), tr('Alerte')]),
            data: [
              PdfFonts.row([
                Fmt.duration(s.duration),
                s.avgFrequency == null ? '—' : tr('{0} Hz', [Fmt.hz(s.avgFrequency!)]),
                '${s.avgIndex} (${Severity.fromIndex(s.avgIndex).label})',
                '${s.maxIndex} (${Severity.fromIndex(s.maxIndex).label})',
                '${s.alertCount}',
              ]),
            ],
          ),
          if (aiReport != null) ...[pw.SizedBox(height: 12), aiReportBox(aiReport)],
          if (samples.length >= 2) ...[
            title('${tr(S.indexOverTime)} (0–100)'),
            _chart(samples, s.duration, [(tr('Tremor'), PdfInk.tremor, (x) => x.index.toDouble())]),
          ],
          if (samples.where((x) => x.fingers.any((f) => f != null)).length >= 2) ...[
            title(tr('Îndoirea degetelor, %')),
            _chart(samples, s.duration, [
              (tr('Deget mare'), PdfInk.thumb, (x) => x.fingers.elementAtOrNull(0)?.toDouble()),
              (tr('Arătător'), PdfInk.indexFinger, (x) => x.fingers.elementAtOrNull(1)?.toDouble()),
            ]),
          ],
          if (s.note.isNotEmpty) ...[title(tr(S.note)), pw.Text(s.note, style: const pw.TextStyle(fontSize: 12))],
          if (events.isNotEmpty) ...[
            title(tr('Evenimente')),
            for (final e in events) pw.Text('${Fmt.time(e.at)}  ${_eventLabel(e)}', style: const pw.TextStyle(fontSize: 12)),
          ],
        ],
      ),
    );
    return doc.save();
  }

  static String _eventLabel(EventRecord e) => switch (e.kind) {
    EventKind.alert => tr('Alertă: indice {0}', [RegExp(r'\d+').stringMatch(e.text) ?? '—']),
    EventKind.mark => tr('Moment marcat'),
    EventKind.note => tr('Notă: {0}', [e.text]),
  };

  static pw.Widget _chart(List<SampleRecord> samples, Duration duration, List<(String, PdfColor, double? Function(SampleRecord x))> lines) {
    final start = samples.first.at;
    final total = duration.inSeconds.clamp(1, 1 << 30);
    final times = [
      '0',
      for (final part in [0.5, 1.0]) Fmt.duration(Duration(seconds: (total * part).round())),
    ];
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        // Axa timpului rămâne de la stânga la dreapta în toate limbile.
        pw.Directionality(
          textDirection: pw.TextDirection.ltr,
          child: pw.SizedBox(
            height: 130,
            child: pw.Chart(
              grid: pw.CartesianGrid(
                xAxis: pw.FixedAxis<int>([0, 1, 2], buildLabel: (i) => pw.Text(times[i.toInt()], textDirection: PdfFonts.direction)),
                yAxis: pw.FixedAxis([0, 25, 50, 75, 100], divisions: true),
              ),
              datasets: [
                for (final (_, color, value) in lines)
                  pw.LineDataSet(
                    drawPoints: false,
                    color: color,
                    lineWidth: 1.4,
                    data: [
                      for (final x in samples)
                        if (value(x) case final v?) pw.PointChartValue(2 * x.at.difference(start).inSeconds / total, v),
                    ],
                  ),
              ],
            ),
          ),
        ),
        if (lines.length > 1) ...[
          pw.SizedBox(height: 4),
          pdfLegend([for (final (label, color, _) in lines) (label, color)]),
        ],
      ],
    );
  }
}
