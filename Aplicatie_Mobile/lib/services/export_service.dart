import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';

import '../l10n/messages.dart';
import '../core/contract.dart';
import '../core/format.dart';
import '../core/strings.dart';
import '../core/theme.dart';
import '../data/db/models.dart';
import 'ai_progress_report.dart';
import 'share_origin.dart';

/// Raportul PDF și datele CSV ale unei sesiuni, trimise prin meniul de partajare al telefonului.
class ExportService {
  /// Textul CSV: un rând pe secundă. Separator „;” și virgulă zecimală, ca să se deschidă corect în Excel în română.
  static String buildCsv(SessionRecord s, List<SampleRecord> samples) {
    String num(double v) => v.toStringAsFixed(2).replaceAll('.', ',');
    final rows = <String>[
      'timp;secunda;frecventa_hz;rms_dps;indice;activitate;${S.fingerNames.map((n) => 'deget_${n.toLowerCase()}').join(';')}',
      for (final x in samples)
        [
          x.at.toIso8601String(),
          x.at.difference(s.startedAt).inSeconds,
          num(x.frequency),
          num(x.rms),
          x.index,
          x.state.label,
          // Datele mai vechi pot avea cinci sloturi; exportăm numai senzorii montați.
          for (var i = 0; i < GloveContract.fingerCount; i++) i < x.fingers.length ? x.fingers[i]?.toString() ?? '' : '',
        ].join(';'),
    ];
    return rows.join('\n');
  }

  static Future<void> shareCsv(SessionRecord s, List<SampleRecord> samples) async {
    // BOM la început: Excel recunoaște diacriticele.
    final file = await shareFile('sesiune_${Fmt.fileStamp(s.startedAt)}.csv', utf8.encode('\uFEFF${buildCsv(s, samples)}'), 'text/csv');
    await SharePlus.instance.share(
      ShareParams(files: [file], subject: tr('Date sesiune {0}', [Fmt.longDate(s.startedAt)]), sharePositionOrigin: shareOrigin()),
    );
  }

  static Future<void> sharePdf(SessionRecord s, List<SampleRecord> samples, List<EventRecord> events, {AiProgressReport? aiReport}) async {
    final bytes = await buildPdf(s, samples, events, aiReport: aiReport);
    final file = await shareFile('raport_tremor_${Fmt.fileStamp(s.startedAt)}.pdf', bytes, 'application/pdf');
    await SharePlus.instance.share(
      ShareParams(files: [file], subject: tr('Raport tremor {0}', [Fmt.longDate(s.startedAt)]), sharePositionOrigin: shareOrigin()),
    );
  }

  static Future<Uint8List> buildPdf(SessionRecord s, List<SampleRecord> samples, List<EventRecord> events, {AiProgressReport? aiReport}) async {
    // Fontul aplicației, ca diacriticele să apară corect în PDF.
    final regular = pw.Font.ttf(await rootBundle.load('assets/fonts/AtkinsonHyperlegibleNext-Regular.ttf'));
    final bold = pw.Font.ttf(await rootBundle.load('assets/fonts/AtkinsonHyperlegibleNext-Bold.ttf'));
    // Raportul e tipărit pe hârtie albă: folosește mereu paleta deschisă, oricare ar fi tema aplicației.
    final script = UiMessages.scriptFonts[UiMessages.language];
    final fallback = script == null ? <pw.Font>[] : [pw.Font.ttf(await rootBundle.load('assets/fonts/scripts/$script.ttf'))];
    const paper = AppPalette.light;
    final accent = PdfColor.fromInt(paper.accent.toARGB32());
    final muted = PdfColor.fromInt(paper.textMuted.toARGB32());
    final alertColor = PdfColor.fromInt(paper.recording.toARGB32());

    final doc = pw.Document(title: tr('Raport tremor'), author: S.appTitle);
    doc.addPage(
      pw.MultiPage(
        textDirection: UiMessages.language == 'ar' ? pw.TextDirection.rtl : pw.TextDirection.ltr,
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(40),
        theme: pw.ThemeData.withFont(base: regular, bold: bold, fontFallback: fallback),
        footer: (c) => pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text(tr(S.pdfFooter), style: pw.TextStyle(fontSize: 9, color: muted)),
            pw.Text('${c.pageNumber}/${c.pagesCount}', style: pw.TextStyle(fontSize: 9, color: muted)),
          ],
        ),
        build: (c) => [
          pw.Text(tr('Raport de tremor'), style: pw.TextStyle(fontSize: 24, fontWeight: pw.FontWeight.bold)),
          pw.SizedBox(height: 4),
          pw.Text(
            '${Fmt.longDate(s.startedAt)} · ${Fmt.duration(s.duration)} · ${s.activity.label}${s.simulated ? tr(' · DATE SIMULATE') : ''}',
            style: pw.TextStyle(fontSize: 12, color: muted),
          ),
          pw.SizedBox(height: 18),
          pw.TableHelper.fromTextArray(
            border: null,
            cellAlignment: pw.Alignment.centerLeft,
            headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: muted, fontSize: 11),
            cellStyle: const pw.TextStyle(fontSize: 13),
            headers: [tr(S.durationLabel), tr(S.avgFrequency), tr(S.avgIndex), tr(S.maxIndex), tr('Alerte')],
            data: [
              [
                Fmt.duration(s.duration),
                s.avgFrequency == null ? '—' : tr('{0} Hz', [Fmt.hz(s.avgFrequency!)]),
                '${s.avgIndex} (${Severity.fromIndex(s.avgIndex).label})',
                '${s.maxIndex} (${Severity.fromIndex(s.maxIndex).label})',
                '${s.alertCount}',
              ],
            ],
          ),
          pw.SizedBox(height: 18),
          if (aiReport != null) ...[
            pw.Container(
              padding: const pw.EdgeInsets.all(12),
              decoration: pw.BoxDecoration(
                color: PdfColor.fromInt(paper.surfaceRaised.toARGB32()),
                borderRadius: pw.BorderRadius.circular(8),
                border: pw.Border.all(color: PdfColor.fromInt(paper.border.toARGB32())),
              ),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(tr('Raport AI de progres'), style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, color: accent)),
                  pw.SizedBox(height: 2),
                  pw.Text(aiReport.headline, style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold)),
                  pw.SizedBox(height: 4),
                  pw.Text(aiReport.summary, style: const pw.TextStyle(fontSize: 11)),
                  for (final h in aiReport.highlights) ...[
                    pw.SizedBox(height: 2),
                    pw.Text('• $h', style: const pw.TextStyle(fontSize: 10)),
                  ],
                  pw.SizedBox(height: 4),
                  pw.Text(aiReport.guidance, style: pw.TextStyle(fontSize: 10, color: muted)),
                ],
              ),
            ),
            pw.SizedBox(height: 16),
          ],
          if (samples.length >= 2) ...[
            pw.Text('${tr(S.indexOverTime)} (0–100)', style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold)),
            pw.SizedBox(height: 8),
            _chart(samples, s, accent, alertColor, muted),
            pw.SizedBox(height: 18),
          ],
          if (s.note.isNotEmpty) ...[
            pw.Text(tr(S.note), style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold)),
            pw.SizedBox(height: 4),
            pw.Text(s.note, style: const pw.TextStyle(fontSize: 12)),
            pw.SizedBox(height: 18),
          ],
          if (events.isNotEmpty) ...[
            pw.Text(tr('Evenimente'), style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold)),
            pw.SizedBox(height: 4),
            for (final e in events) pw.Text('${Fmt.time(e.at)}  ${_eventLabel(e)}', style: const pw.TextStyle(fontSize: 12)),
          ],
        ],
      ),
    );
    return doc.save();
  }

  static String _eventLabel(EventRecord e) => switch (e.kind) {
    EventKind.alert => tr('Alertă: {0}', [e.text]),
    EventKind.mark => tr('Moment marcat'),
    EventKind.note => tr('Notă: {0}', [e.text]),
  };

  static pw.Widget _chart(List<SampleRecord> samples, SessionRecord s, PdfColor line, PdfColor alert, PdfColor muted) {
    if (samples.length < 2) return pw.Text(tr('Prea puține date pentru grafic.'), style: pw.TextStyle(color: muted));
    final total = samples.last.at.difference(samples.first.at).inSeconds.clamp(1, 1 << 30).toDouble();
    return pw.SizedBox(
      height: 150,
      child: pw.Chart(
        grid: pw.CartesianGrid(
          xAxis: pw.FixedAxis.fromStrings(
            ['0', Fmt.duration(Duration(seconds: (total / 2).round())), Fmt.duration(Duration(seconds: total.round()))],
            marginStart: 0,
            marginEnd: 0,
          ),
          yAxis: pw.FixedAxis([0, 20, 40, 60, 80, 100], divisions: true),
        ),
        datasets: [
          pw.LineDataSet(
            drawPoints: false,
            isCurved: false,
            color: line,
            lineWidth: 1.5,
            data: [
              for (final x in samples) pw.PointChartValue(2 * x.at.difference(samples.first.at).inSeconds / total, x.index.toDouble()),
            ],
          ),
        ],
      ),
    );
  }
}
