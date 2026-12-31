import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../core/format.dart';
import '../core/strings.dart';
import '../l10n/messages.dart';
import 'period_days.dart';
import 'report_service.dart';
import 'share_origin.dart';
import 'visit_summary.dart';

typedef _Fit = ({int questions, int missed, int episodes});

/// Pagina de consultație ca PDF: o singură foaie, pe care medicul o citește într-un minut.
class VisitReport implements PrintableReport {
  VisitReport(this.visit, {required this.questions});

  final VisitSummary visit;

  /// Întrebările la care pacientul încă așteaptă un răspuns.
  final List<String> questions;

  /// Câte rânduri primește fiecare listă, ca totul să rămână pe o pagină. Când nu ajunge locul, se
  /// scurtează întâi episoadele și abia la urmă întrebările; ce nu încape se numără, nu dispare.
  static const List<_Fit> _fits = [
    (questions: 8, missed: 5, episodes: 5),
    (questions: 8, missed: 4, episodes: 3),
    (questions: 7, missed: 3, episodes: 2),
    (questions: 5, missed: 3, episodes: 2),
    (questions: 4, missed: 2, episodes: 1),
  ];

  @override
  String get title => tr('Pagina pentru consultație');
  @override
  String get subtitle => '${visit.record.patient.name} · ${Fmt.dayRange(visit.since, visit.now)}';
  @override
  bool get hasCsv => false;

  @override
  Future<void> share({required bool pdf}) async {
    final name = 'consultatie_${reportSlug(visit.record.patient.name)}_${Fmt.fileStamp(visit.now).split('_').first}.pdf';
    await shareAndClean([await shareFile(name, await build(), 'application/pdf')], subject: '$title · ${visit.record.patient.name}');
  }

  @override
  Future<Uint8List> build() async {
    final fonts = await PdfFonts.load();
    late pw.Document doc;
    for (final fit in _fits) {
      doc = _page(fonts, fit);
      if (doc.document.pdfPageList.pages.length == 1) break;
    }
    return doc.save();
  }

  pw.Document _page(PdfFonts fonts, _Fit fit) {
    final patient = visit.record.patient;
    final doc = pw.Document(title: '$title · ${patient.name}', author: S.appTitle);
    doc.addPage(
      pw.MultiPage(
        maxPages: 4,
        pageTheme: pw.PageTheme(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.fromLTRB(36, 30, 36, 26),
          theme: fonts.theme,
          textDirection: PdfFonts.direction,
          buildForeground: visit.record.simulated ? (_) => simulatedWatermark() : null,
        ),
        footer: pdfFooter,
        build: (_) => [
          pw.Text(
            patient.name,
            style: pw.TextStyle(fontSize: 21, fontWeight: pw.FontWeight.bold, color: PdfInk.deep),
          ),
          pw.Text(
            [
              if (patient.details.isNotEmpty) patient.details,
              tr('de la {0} până la {1}', [Fmt.fullDate(visit.since), Fmt.fullDate(visit.now)]),
            ].join(' · '),
            style: pw.TextStyle(fontSize: 11, color: PdfInk.muted),
          ),
          if (visit.record.simulated)
            pw.Text(
              tr('Date simulate, din modul demonstrativ. Nu aparțin unui pacient real.'),
              style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, color: PdfInk.warning),
            ),
          ..._section(tr('Întrebările pacientului'), _questions(fit.questions)),
          ..._section(tr('Ce s-a schimbat'), [_changes()]),
          ..._section(tr('Medicamente'), _medicines(fit.missed)),
          pw.SizedBox(height: 10),
          PdfDoseCurve(visit.curve),
          ..._section(tr('Episoade și stări'), _episodes(fit.episodes)),
        ],
      ),
    );
    return doc;
  }

  List<pw.Widget> _section(String title, List<pw.Widget> content) => [
    pw.Padding(
      padding: const pw.EdgeInsets.only(top: 10, bottom: 3),
      child: pw.Text(title, style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold)),
    ),
    ...content,
  ];

  pw.Widget _line(String text) => pw.Padding(
    padding: const pw.EdgeInsets.only(bottom: 1.5),
    child: pw.Text(PdfFonts.line('• $text'), style: const pw.TextStyle(fontSize: 10.5)),
  );

  List<pw.Widget> _questions(int max) => questions.isEmpty
      ? [pw.Text(tr('Nicio întrebare notată.'), style: pw.TextStyle(fontSize: 10.5, color: PdfInk.muted))]
      : [
          for (final (i, q) in questions.take(max).indexed)
            pw.Padding(
              padding: const pw.EdgeInsets.only(bottom: 2),
              child: pw.Text(
                PdfFonts.line('${i + 1}. ${q.length > 160 ? '${q.substring(0, 157)}…' : q}'),
                style: const pw.TextStyle(fontSize: 11),
              ),
            ),
          if (questions.length > max) _line(tr('și încă {0} în aplicație', [questions.length - max])),
        ];

  pw.Widget _changes() {
    if (visit.changes.isEmpty) {
      return pw.Text(tr('Nicio măsurătoare în această perioadă.'), style: pw.TextStyle(fontSize: 10.5, color: PdfInk.muted));
    }
    String value(double? v, int decimals) => v == null ? '—' : Fmt.fixed(v, decimals);
    return pw.TableHelper.fromTextArray(
      headers: PdfFonts.row(['', tr('Acum'), tr('Înainte'), tr('Diferență')]),
      data: [
        for (final c in visit.changes)
          PdfFonts.row([
            c.label,
            value(c.now, c.decimals),
            value(c.before, c.decimals),
            switch (c.percent) {
              null => '—',
              final p => '${p > 0 ? '+' : ''}$p %',
            },
          ]),
      ],
      headerStyle: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, color: PdfInk.muted),
      cellStyle: const pw.TextStyle(fontSize: 10.5),
      cellPadding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      border: pw.TableBorder(horizontalInside: pw.BorderSide(color: PdfInk.border, width: 0.6)),
      headerAlignment: PdfFonts.start,
      cellAlignment: PdfFonts.start,
      tableDirection: PdfFonts.direction,
      headerCellDecoration: pw.BoxDecoration(
        border: pw.Border(bottom: pw.BorderSide(color: PdfInk.border)),
      ),
    );
  }

  List<pw.Widget> _medicines(int max) {
    if (visit.record.meds.isEmpty) {
      return [pw.Text(tr('Niciun medicament în listă.'), style: pw.TextStyle(fontSize: 10.5, color: PdfInk.muted))];
    }
    return [
      if (visit.adherence case final percent?)
        _line(tr('Doze luate: {0} % ({1} din {2}).', [percent, visit.doses - visit.missedTotal, visit.doses])),
      for (final m in visit.missed.take(max)) _line(missedText(m)),
      if (visit.missed.length > max) _line(tr('și încă {0} în aplicație', [visit.missed.length - max])),
      if (visit.added.isNotEmpty) _line(tr('Adăugate în listă: {0}.', [visit.added.map((m) => latin(m.title)).join(', ')])),
    ];
  }

  List<pw.Widget> _episodes(int max) {
    final motor = visit.motor;
    final lines = [
      if (motor.total > 0) motorText(visit),
      for (final e in visit.impacts.take(max)) tr('{0}: impact detectat, {1}', [Fmt.dayAndTime(e.at, now: visit.now), e.outcome.label]),
      for (final s in visit.alerts.take(max - visit.impacts.length.clamp(0, max))) alertText(s, now: visit.now),
      if (visit.alerts.length + visit.impacts.length > max)
        tr('și încă {0} în aplicație', [visit.alerts.length + visit.impacts.length - max]),
    ];
    return lines.isEmpty
        ? [pw.Text(tr('Niciun episod în această perioadă.'), style: pw.TextStyle(fontSize: 10.5, color: PdfInk.muted))]
        : [for (final l in lines) _line(l)];
  }
}

/// „Madopar 250 mg: 7 din 90 sărite, mai ales la 14:00.” La fel pe ecran și pe hârtie.
String missedText(MissedDoses m) => m.often == null
    ? tr('{0}: {1} din {2} doze sărite.', [latin(m.med.title), m.missed, m.scheduled])
    : tr('{0}: {1} din {2} doze sărite, mai ales la {3}.', [latin(m.med.title), m.missed, m.scheduled, m.often]);

/// Stările notate de pacient, într-un rând.
String motorText(VisitSummary v) => tr('Stări notate: bine (ON) de {0} ori, rigid (OFF) de {1} ori, mișcări involuntare de {2} ori.', [
  v.motor.onCount,
  v.motor.offCount,
  v.motor.dyskinesiaCount,
]);
