import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';

import '../core/format.dart';
import '../core/strings.dart';
import '../core/theme.dart';
import '../data/clinic_repository.dart';
import '../data/motor_state.dart';
import '../data/safety_event.dart';
import '../l10n/messages.dart';
import 'ai_progress_report.dart';
import 'csv.dart';
import 'dose_curve.dart';
import 'history_stats.dart';
import 'period_days.dart';
import 'share_origin.dart';

/// Un document care se vede pe ecran înainte să plece: raportul unei perioade sau pagina de consultație.
abstract interface class PrintableReport {
  String get title;
  String get subtitle;

  /// Se poate trimite și ca tabel.
  bool get hasCsv;

  Future<Uint8List> build();
  Future<void> share({required bool pdf});
}

/// Numele pacientului, bun de pus în numele unui fișier.
String reportSlug(String name) {
  final slug = name
      .toLowerCase()
      .replaceAll(RegExp('[ăâ]'), 'a')
      .replaceAll('î', 'i')
      .replaceAll(RegExp('[șş]'), 's')
      .replaceAll(RegExp('[țţ]'), 't')
      .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
      .replaceAll(RegExp(r'^_+|_+$'), '');
  return slug.isEmpty ? 'pacient' : slug;
}

/// Ce intră în raportul unei perioade, la fel pentru pacient și pentru medic.
class PeriodReport implements PrintableReport {
  PeriodReport({
    required this.record,
    required this.stats,
    required this.now,
    this.adherence,
    this.aiReport,
    this.charts = true,
    this.sessions = true,
    this.medication = true,
  });

  final PatientRecord record;
  final PeriodStats stats;
  final DateTime now;
  final int? adherence;
  final AiProgressReport? aiReport;
  final bool charts, sessions, medication;

  late final days = summarizeDays(record, from: stats.range.start, to: stats.range.end, now: now);
  late final periodSessions = record.sessions.where((s) => stats.range.contains(s.startedAt)).toList();
  late final motor = MotorStateSummary.of(record.motorStates, from: stats.range.start, to: stats.range.end);
  late final List<SafetyEvent> impacts = record.safetyEvents.where((e) => stats.range.contains(e.at)).toList();
  late final curve = DoseCurve.of(
    samples: record.samples,
    intakes: record.intakes,
    now: stats.range.end.isBefore(now) ? stats.range.end : now,
  );

  @override
  String get title => tr('Raport');
  @override
  String get subtitle => '${record.patient.name} · ${stats.range.label}';
  @override
  bool get hasCsv => true;
  @override
  Future<Uint8List> build() => ReportService.build(this);
  @override
  Future<void> share({required bool pdf}) => ReportService.share([this], pdf: pdf);

  /// Doi pacienți cu același nume primesc fișiere diferite prin [index].
  String fileName(String extension, {int? index}) =>
      'raport_${reportSlug(record.patient.name)}${index == null ? '' : '_$index'}_${Fmt.fileStamp(stats.range.start).split('_').first}.$extension';

  /// Un rând pe zi, pentru Excel.
  String toCsv() => Csv.build([
    [
      tr('Data'),
      tr('Media indicelui'),
      tr('Maxim'),
      tr('Peste prag ({0}) %', [record.patient.threshold]),
      tr('Deget mare, îndoire %'),
      tr('Arătător, îndoire %'),
      tr('Tapping, atingeri/s'),
      tr('Spirală, indice'),
      tr('Voce, indice'),
      tr('Sesiuni'),
      tr('Alerte'),
      tr('Impacturi'),
      tr('Doze programate'),
      tr('Doze luate'),
      'ON',
      'OFF',
      tr('Mișcări involuntare'),
      tr('Date simulate'),
    ],
    for (final d in days)
      [
        d.day.toIso8601String().split('T').first,
        d.tremor,
        d.peak,
        d.overThreshold,
        d.thumb,
        d.indexFinger,
        d.tapping,
        d.spiral,
        d.voice,
        d.sessions,
        d.alerts,
        d.impacts,
        d.dosesDue,
        d.dosesTaken,
        d.on,
        d.off,
        d.dyskinesia,
        record.simulated ? tr('da') : tr('nu'),
      ],
  ]);
}

/// Rapoartele PDF și CSV ale unei perioade.
abstract final class ReportService {
  static Future<Uint8List> build(PeriodReport r) async => _PdfReport(r, await PdfFonts.load()).build();

  /// Trimite rapoartele prin meniul telefonului, câte un fișier pe pacient, apoi șterge copiile temporare.
  static Future<void> share(List<PeriodReport> reports, {required bool pdf}) async {
    final files = <XFile>[
      for (final (i, r) in reports.indexed)
        pdf
            ? await shareFile(r.fileName('pdf', index: reports.length > 1 ? i + 1 : null), await build(r), 'application/pdf')
            // BOM la început: Excel recunoaște diacriticele.
            : await shareFile(r.fileName('csv', index: reports.length > 1 ? i + 1 : null), utf8.encode('\uFEFF${r.toCsv()}'), 'text/csv'),
    ];
    if (files.isEmpty) return;
    await shareAndClean(
      files,
      subject: reports.length == 1 ? tr('Raport tremor · {0}', [reports.first.record.patient.name]) : tr('Rapoarte tremor'),
    );
  }
}

/// Fonturile aplicației pentru PDF: diacritice, chineză, japoneză și arabă.
/// Fontul arab are și literele latine: cu un font de rezervă, PDF-ul ar desena fiecare literă arabă separat, nelegată.
class PdfFonts {
  PdfFonts._(this.theme);

  final pw.ThemeData theme;

  static Future<PdfFonts> load() async {
    Future<pw.Font> font(String path) async => pw.Font.ttf(await rootBundle.load('assets/fonts/$path.ttf'));
    final script = UiMessages.scriptFonts[UiMessages.language];
    if (UiMessages.language == 'ar') {
      return PdfFonts._(pw.ThemeData.withFont(base: await font('scripts/$script'), bold: await font('scripts/$script-Bold')));
    }
    return PdfFonts._(
      pw.ThemeData.withFont(
        base: await font('AtkinsonHyperlegibleNext-Regular'),
        bold: await font('AtkinsonHyperlegibleNext-Bold'),
        fontFallback: [if (script != null) await font('scripts/$script')],
      ),
    );
  }

  static pw.TextDirection get direction => UiMessages.language == 'ar' ? pw.TextDirection.rtl : pw.TextDirection.ltr;

  /// Celulele unui rând de tabel, în ordinea de citire: în arabă, prima e în dreapta.
  static List<T> row<T>(List<T> cells) => direction == pw.TextDirection.rtl ? cells.reversed.toList() : cells;

  /// În arabă, un rând care începe cu un nume latin (un medicament) tot de la dreapta la stânga se citește.
  static String line(String text) => direction == pw.TextDirection.rtl ? '\u200F$text' : text;

  /// Marginea de unde începe textul: dreapta în arabă.
  static pw.Alignment get start => direction == pw.TextDirection.rtl ? pw.Alignment.centerRight : pw.Alignment.centerLeft;
}

/// Culorile de pe hârtie: mereu paleta deschisă, oricare ar fi tema aplicației.
abstract final class PdfInk {
  static const _paper = AppPalette.light;
  static PdfColor _of(Color c) => PdfColor.fromInt(c.toARGB32());

  static final accent = _of(_paper.accent);
  static final deep = _of(_paper.accentDark);
  static final muted = _of(_paper.textMuted);
  static final border = _of(_paper.border);
  static final raised = _of(_paper.surfaceRaised);
  static final alert = _of(_paper.recording);
  static final alertText = _of(_paper.recordingText);
  static final warning = _of(_paper.warningFg);
  static final warningBg = _of(_paper.warningBg);
  static final ok = _of(_paper.ok);
  static final okBg = _of(_paper.okBg);
  static final modBg = _of(_paper.modBg);
  static final badBg = _of(_paper.badBg);
  static final mod = _of(_paper.mod);

  // Aceleași culori ca pe ecran: tremorul roșu, degetele turcoaz și albastru, vocea indigo, spirala violet.
  static final tremor = _of(_paper.healthRed);
  static final thumb = _of(_paper.healthTeal);
  static final indexFinger = accent;
  static final voice = _of(_paper.healthIndigo);
  static final spiral = _of(_paper.healthPurple);

  /// Barele de sub linia tremorului: palide, ca linia să se vadă.
  static const adherence = PdfColor.fromInt(0xFFBFD9F5);
}

class _PdfReport {
  _PdfReport(this.r, this.fonts);

  final PeriodReport r;
  final PdfFonts fonts;

  static const _maxSessions = 80;

  Future<Uint8List> build() {
    final patient = r.record.patient;
    final doc = pw.Document(title: tr('Raport tremor · {0}', [patient.name]), author: S.appTitle);
    doc.addPage(
      pw.MultiPage(
        maxPages: 60,
        pageTheme: pw.PageTheme(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.fromLTRB(36, 34, 36, 30),
          theme: fonts.theme,
          textDirection: PdfFonts.direction,
          buildForeground: r.record.simulated ? (_) => simulatedWatermark() : null,
        ),
        footer: pdfFooter,
        build: (_) => [
          pw.Text(
            tr('Raport tremor · {0}', [patient.name]),
            style: pw.TextStyle(fontSize: 21, fontWeight: pw.FontWeight.bold, color: PdfInk.deep),
          ),
          pw.SizedBox(height: 2),
          pw.Text(
            [if (patient.details.isNotEmpty) patient.details, r.stats.range.label].join(' · '),
            style: pw.TextStyle(fontSize: 12, color: PdfInk.muted),
          ),
          pw.Text(
            tr('Perioada: {0} – {1}. Generat la {2}, {3}.', [
              Fmt.fullDate(r.stats.range.start),
              Fmt.fullDate(r.days.last.day),
              Fmt.fullDate(r.now),
              Fmt.time(r.now),
            ]),
            style: pw.TextStyle(fontSize: 10, color: PdfInk.muted),
          ),
          pw.SizedBox(height: 10),
          if (r.record.simulated) ...[_simulatedNote(), pw.SizedBox(height: 10)],
          _figures(),
          if (r.aiReport case final report?) ...[pw.SizedBox(height: 12), aiReportBox(report)],
          if (r.charts) ..._charts(),
          ..._episodes(),
          if (r.motor.total > 0) ..._section(tr('Stări ON / OFF notate de pacient'), [_motorBar()]),
          if (r.medication && r.record.meds.isNotEmpty)
            ..._section(tr('Medicație'), [
              for (final m in r.record.meds) _line('${latin(m.title)} · ${m.doseShort} · ${m.times.join(', ')}'),
            ]),
          if (r.sessions && r.periodSessions.isNotEmpty)
            ..._section(tr('Sesiuni'), [
              _sessions(),
              if (r.periodSessions.length > _maxSessions) _line(tr('și încă {0} sesiuni', [r.periodSessions.length - _maxSessions])),
            ]),
        ],
      ),
    );
    return doc.save();
  }

  /// O secțiune cu titlu. Dacă nu mai e loc și pentru primele rânduri, începe pe pagina următoare.
  List<pw.Widget> _section(String title, List<pw.Widget> content) => [
    pw.NewPage(freeSpace: 80),
    pw.Padding(
      padding: const pw.EdgeInsets.only(top: 14, bottom: 5),
      child: pw.Text(title, style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold)),
    ),
    ...content,
  ];

  pw.Widget _line(String text) => pw.Padding(
    padding: const pw.EdgeInsets.only(bottom: 2),
    child: pw.Text(PdfFonts.line('• $text'), style: const pw.TextStyle(fontSize: 10.5)),
  );

  pw.Widget _simulatedNote() => pw.Container(
    width: double.infinity,
    padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    decoration: pw.BoxDecoration(color: PdfInk.warningBg, borderRadius: pw.BorderRadius.circular(6)),
    child: pw.Text(
      tr('Date simulate, din modul demonstrativ. Nu aparțin unui pacient real.'),
      style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold, color: PdfInk.warning),
    ),
  );

  pw.Widget _figures() {
    final s = r.stats;
    final threshold = r.record.patient.threshold;
    double? mean(Iterable<double?> values) {
      final known = values.nonNulls.toList();
      return known.isEmpty ? null : known.reduce((a, b) => a + b) / known.length;
    }

    String percent(num? v) => v == null ? '—' : '${v.round()} %';
    String score(double? v) => v == null ? '—' : '${v.round()}';
    final rows = [
      (tr('Media indicelui de tremor'), s.mean == null ? '—' : '${s.mean!.round()} (${Severity.fromIndex(s.mean!.round()).label})'),
      (tr('Față de perioada anterioară'), s.deltaPercent == null ? '—' : '${s.deltaPercent! > 0 ? '+' : ''}${s.deltaPercent} %'),
      (tr('Timp peste prag ({0})', [threshold]), percent(s.overThreshold)),
      (tr('Vârf'), '${s.peak ?? '—'}'),
      (tr('Doze luate la timp'), percent(r.adherence)),
      (tr('Sesiuni · zile cu teste'), '${s.sessions} · ${s.testDays}'),
      (
        tr('Tapping, media'),
        switch (mean(r.days.map((d) => d.tapping))) {
          null => '—',
          final v => tr('{0} atingeri/s', [Fmt.decimal(v)]),
        },
      ),
      (tr('Spirală, media (0–100)'), score(mean(r.days.map((d) => d.spiral)))),
      (tr('Tremor vocal, media (0–100)'), score(mean(r.days.map((d) => d.voice)))),
      (tr('Alerte · impacturi'), '${r.periodSessions.fold(0, (sum, s) => sum + s.alertCount)} · ${r.impacts.length}'),
    ];
    pw.Widget cell((String, String) row) => pw.Container(
      padding: const pw.EdgeInsets.symmetric(vertical: 4),
      decoration: pw.BoxDecoration(
        border: pw.Border(bottom: pw.BorderSide(color: PdfInk.border, width: 0.6)),
      ),
      child: pw.Row(
        children: [
          pw.Expanded(
            child: pw.Text(row.$1, style: pw.TextStyle(fontSize: 10.5, color: PdfInk.muted)),
          ),
          pw.SizedBox(width: 6),
          pw.Text(row.$2, style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold)),
        ],
      ),
    );
    final half = (rows.length + 1) ~/ 2;
    return pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Expanded(child: pw.Column(children: [for (final row in rows.take(half)) cell(row)])),
        pw.SizedBox(width: 22),
        pw.Expanded(child: pw.Column(children: [for (final row in rows.skip(half)) cell(row)])),
      ],
    );
  }

  List<pw.Widget> _charts() {
    final days = r.days;
    bool has(double? Function(DaySummary d) value) => days.where((d) => value(d) != null).length >= 2;
    final charts = [
      if (has((d) => d.tremor))
        PdfSeriesChart(
          title: tr('Indicele de tremor pe zile (linia întreruptă = pragul)'),
          days: days,
          bands: true,
          threshold: r.record.patient.threshold,
          lines: [(tr('Tremor'), PdfInk.tremor, (d) => d.tremor)],
        ),
      if (has((d) => d.adherence) && has((d) => d.tremor))
        PdfSeriesChart(
          title: tr('Medicamente și tremor'),
          days: days,
          bars: (tr('Doze luate, %'), PdfInk.adherence, (d) => d.adherence),
          lines: [(tr('Tremor'), PdfInk.tremor, (d) => d.tremor)],
        ),
      if (r.curve.hasChart) PdfDoseCurve(r.curve),
      if (has((d) => d.thumb) || has((d) => d.indexFinger))
        PdfSeriesChart(
          title: tr('Cât au stat îndoite degetele, în medie, %'),
          days: days,
          lines: [(tr('Deget mare'), PdfInk.thumb, (d) => d.thumb), (tr('Arătător'), PdfInk.indexFinger, (d) => d.indexFinger)],
        ),
      if (has((d) => d.spiral) || has((d) => d.voice))
        PdfSeriesChart(
          title: tr('Spirala și vocea (0–100, mai puțin e mai bine)'),
          days: days,
          lines: [(tr('Spirală'), PdfInk.spiral, (d) => d.spiral), (tr('Voce'), PdfInk.voice, (d) => d.voice)],
        ),
      if (has((d) => d.tapping))
        PdfSeriesChart(
          title: tr('Viteza la tapping, atingeri pe secundă (mai mult e mai bine)'),
          days: days,
          max: 6,
          lines: [(tr('Tapping'), PdfInk.thumb, (d) => d.tapping)],
        ),
    ];
    return [
      if (charts.isEmpty) ...[
        pw.SizedBox(height: 12),
        pw.Text(tr('Prea puține zile cu date pentru grafice.'), style: pw.TextStyle(fontSize: 11, color: PdfInk.muted)),
      ],
      for (final chart in charts)
        // Titlul, graficul și legenda rămân pe aceeași pagină.
        pw.Inseparable(
          child: pw.Padding(padding: const pw.EdgeInsets.only(top: 14), child: chart),
        ),
    ];
  }

  List<pw.Widget> _episodes() {
    final alerts = alertEpisodes(r.periodSessions);
    if (alerts.isEmpty && r.impacts.isEmpty) return const [];
    return _section(tr('Episoade de urmărit'), [
      for (final e in r.impacts.take(12)) _line(tr('{0}: impact detectat, {1}', [Fmt.dayAndTime(e.at, now: r.now), e.outcome.label])),
      for (final s in alerts.take(12)) _line(alertText(s, now: r.now)),
      if (alerts.length > 12) _line(tr('și încă {0} sesiuni cu alerte', [alerts.length - 12])),
    ]);
  }

  pw.Widget _motorBar() {
    final m = r.motor;
    final parts = [
      (tr('Bine (ON)'), m.onCount, PdfInk.ok),
      (tr('Rigid / Tremor (OFF)'), m.offCount, PdfInk.mod),
      (tr('Mișcări involuntare'), m.dyskinesiaCount, PdfInk.spiral),
    ];
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.ClipRRect(
          horizontalRadius: 5,
          verticalRadius: 5,
          child: pw.Row(
            children: [
              for (final (_, count, color) in parts)
                if (count > 0)
                  pw.Expanded(
                    flex: count,
                    child: pw.Container(height: 12, color: color),
                  ),
            ],
          ),
        ),
        pw.SizedBox(height: 5),
        pdfLegend([for (final (label, count, color) in parts) ('$label: $count', color)]),
      ],
    );
  }

  pw.Widget _sessions() => pw.TableHelper.fromTextArray(
    headers: PdfFonts.row([tr('Data'), tr(S.session), tr('Durată'), tr('Media'), tr('Maxim'), tr('Alerte')]),
    data: [
      for (final s in r.periodSessions.take(_maxSessions))
        PdfFonts.row([
          Fmt.dayAndTime(s.startedAt, now: r.now),
          s.title,
          Fmt.duration(s.duration),
          s.hasIndex ? '${s.avgIndex}' : '—',
          s.hasIndex ? '${s.maxIndex}' : '—',
          '${s.alertCount}',
        ]),
    ],
    headerStyle: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, color: PdfInk.muted),
    cellStyle: const pw.TextStyle(fontSize: 10),
    cellHeight: 16,
    cellPadding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 2.5),
    border: pw.TableBorder(horizontalInside: pw.BorderSide(color: PdfInk.border, width: 0.6)),
    headerAlignment: PdfFonts.start,
    cellAlignment: PdfFonts.start,
    tableDirection: PdfFonts.direction,
    headerCellDecoration: pw.BoxDecoration(
      border: pw.Border(bottom: pw.BorderSide(color: PdfInk.border)),
    ),
  );
}

/// Pe fiecare pagină: ce nu este acest document și numărul paginii.
pw.Widget pdfFooter(pw.Context c) => pw.Padding(
  padding: const pw.EdgeInsets.only(top: 8),
  child: pw.Row(
    children: [
      pw.Expanded(
        child: pw.Text(tr(S.pdfFooter), style: pw.TextStyle(fontSize: 8.5, color: PdfInk.muted)),
      ),
      pw.SizedBox(width: 10),
      pw.Text('${c.pageNumber} / ${c.pagesCount}', style: pw.TextStyle(fontSize: 8.5, color: PdfInk.muted)),
    ],
  ),
);

/// Filigranul de pe rapoartele făcute din date simulate.
pw.Widget simulatedWatermark() => pw.Center(
  child: pw.Transform.rotateBox(
    angle: 0.6,
    child: pw.Opacity(
      opacity: 0.10,
      // Pe un singur rând, oricât de lung e textul în limba aleasă.
      child: pw.SizedBox(
        width: 520,
        child: pw.FittedBox(
          child: pw.Text(
            tr('DATE SIMULATE'),
            softWrap: false,
            style: pw.TextStyle(fontSize: 76, fontWeight: pw.FontWeight.bold, color: PdfInk.alertText),
          ),
        ),
      ),
    ),
  ),
);

pw.Widget aiReportBox(AiProgressReport report) => pw.Container(
  width: double.infinity,
  padding: const pw.EdgeInsets.all(10),
  decoration: pw.BoxDecoration(
    color: PdfInk.raised,
    borderRadius: pw.BorderRadius.circular(8),
    border: pw.Border.all(color: PdfInk.border),
  ),
  child: pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: [
      pw.Text(
        tr('Raport automat'),
        style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, color: PdfInk.deep),
      ),
      pw.SizedBox(height: 2),
      pw.Text(report.headline, style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold)),
      pw.SizedBox(height: 3),
      pw.Text(report.summary, style: const pw.TextStyle(fontSize: 10.5)),
      for (final h in report.highlights) ...[
        pw.SizedBox(height: 2),
        pw.Text(PdfFonts.line('• $h'), style: const pw.TextStyle(fontSize: 10.5)),
      ],
    ],
  ),
);

/// Legenda unui grafic. Stă în afara lui: axele merg mereu de la stânga, dar textul urmează limba.
pw.Widget pdfLegend(List<(String, PdfColor)> items) => pw.Wrap(
  spacing: 14,
  runSpacing: 3,
  children: [
    for (final (label, color) in items)
      pw.Row(
        mainAxisSize: pw.MainAxisSize.min,
        children: [
          pw.Container(
            width: 9,
            height: 9,
            decoration: pw.BoxDecoration(color: color, borderRadius: pw.BorderRadius.circular(2)),
          ),
          pw.SizedBox(width: 4),
          pw.Text(label, style: pw.TextStyle(fontSize: 9.5, color: PdfInk.muted)),
        ],
      ),
  ],
);

typedef _DayValue = double? Function(DaySummary d);

/// Un grafic pe zile pentru PDF: linii, coloane, treptele tremorului și pragul. Zilele fără date rămân goale.
class PdfSeriesChart extends pw.StatelessWidget {
  PdfSeriesChart({
    required this.title,
    required this.days,
    required this.lines,
    this.bars,
    this.max = 100,
    this.threshold,
    this.bands = false,
  });

  final String title;
  final List<DaySummary> days;
  final List<(String, PdfColor, _DayValue)> lines;
  final (String, PdfColor, _DayValue)? bars;
  final double max;
  final int? threshold;
  final bool bands;

  static const _height = 96.0;

  @override
  pw.Widget build(pw.Context context) {
    final small = pw.TextStyle(fontSize: 8.5, color: PdfInk.muted);
    // Axele rămân de la stânga la dreapta în toate limbile, ca graficul să nu fie citit invers.
    final dates = [days.first.day, if (days.length > 13) days[days.length ~/ 2].day, days.last.day];
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Text(title, style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold)),
        pw.SizedBox(height: 4),
        pw.Directionality(
          textDirection: pw.TextDirection.ltr,
          child: pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.SizedBox(
                width: 20,
                height: _height,
                child: pw.Column(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    for (final part in [1.0, 0.5, 0.0]) pw.Text(Fmt.fixed(max * part, 0), style: small),
                  ],
                ),
              ),
              pw.Expanded(
                child: pw.Column(
                  children: [
                    pw.SizedBox(
                      height: _height,
                      child: pw.CustomPaint(size: const PdfPoint(double.infinity, _height), painter: _paint),
                    ),
                    pw.SizedBox(height: 3),
                    pw.Row(
                      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                      children: [for (final d in dates) pw.Text(Fmt.shortDate(d), style: small, textDirection: PdfFonts.direction)],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        pw.SizedBox(height: 3),
        pdfLegend([if (bars case final b?) (b.$1, b.$2), for (final l in lines) (l.$1, l.$2)]),
      ],
    );
  }

  void _paint(PdfGraphics g, PdfPoint size) {
    double x(int i) => (i + 0.5) / days.length * size.x;
    double y(double v) => size.y * (v / max).clamp(0, 1);
    void rect(double from, double to, PdfColor color) {
      g
        ..setFillColor(color)
        ..drawRect(0, y(from), size.x, y(to) - y(from))
        ..fillPath();
    }

    if (bands) {
      rect(0, Severity.moderateFrom.toDouble(), PdfInk.okBg);
      rect(Severity.moderateFrom.toDouble(), Severity.strongFrom.toDouble(), PdfInk.modBg);
      rect(Severity.strongFrom.toDouble(), max, PdfInk.badBg);
    } else {
      rect(0, max, PdfInk.raised);
    }
    g
      ..setStrokeColor(PdfInk.border)
      ..setLineWidth(0.5);
    for (var i = 0; i <= 4; i++) {
      g.drawLine(0, size.y * i / 4, size.x, size.y * i / 4);
    }
    g.strokePath();

    if (bars case final b?) {
      final width = (size.x / days.length * 0.62).clamp(0.8, 16.0);
      g.setFillColor(b.$2);
      for (final (i, d) in days.indexed) {
        if (b.$3(d) case final v?) g.drawRect(x(i) - width / 2, 0, width, y(v));
      }
      g.fillPath();
    }
    for (final (_, color, value) in lines) {
      g
        ..setStrokeColor(color)
        ..setFillColor(color)
        ..setLineWidth(1.4);
      int? last;
      for (final (i, d) in days.indexed) {
        final v = value(d);
        if (v == null) continue;
        // Peste o săptămână fără date nu se trage linie: ar părea că a fost măsurat.
        last == null || i - last > 7 ? g.moveTo(x(i), y(v)) : g.lineTo(x(i), y(v));
        last = i;
      }
      g.strokePath();
      if (days.length <= 31) {
        for (final (i, d) in days.indexed) {
          if (value(d) case final v?) g.drawEllipse(x(i), y(v), 1.8, 1.8);
        }
        g.fillPath();
      }
    }
    if (threshold case final t?) {
      g
        ..setStrokeColor(PdfInk.alert)
        ..setLineWidth(1.1)
        ..setLineDashPattern(const [4, 3])
        ..drawLine(0, y(t.toDouble()), size.x, y(t.toDouble()))
        ..strokePath()
        ..setLineDashPattern();
    }
  }
}

/// Curba dozei, cu bare: media indicelui în fiecare oră de după doză și ce se vede din ea.
class PdfDoseCurve extends pw.StatelessWidget {
  PdfDoseCurve(this.curve);

  final DoseCurve curve;

  static const _height = 88.0;

  @override
  pw.Widget build(pw.Context context) {
    final small = pw.TextStyle(fontSize: 8.5, color: PdfInk.muted);
    pw.Widget bar(String label, DoseHour? hour, PdfColor color) => pw.Expanded(
      child: pw.Column(
        children: [
          pw.SizedBox(
            height: _height + 12,
            child: hour == null
                ? pw.SizedBox()
                : pw.Column(
                    mainAxisAlignment: pw.MainAxisAlignment.end,
                    children: [
                      pw.Text('${hour.mean.round()}', style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold)),
                      pw.Container(
                        width: 24,
                        height: _height * hour.mean.clamp(1, 100) / 100,
                        decoration: pw.BoxDecoration(color: color, borderRadius: pw.BorderRadius.circular(2)),
                      ),
                    ],
                  ),
          ),
          pw.Container(height: 0.8, color: PdfInk.border),
          pw.SizedBox(height: 2),
          pw.Text(label, style: small),
        ],
      ),
    );
    final rise = curve.rise;
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Text(
          tr('Efectul dozei, ultimele {0} zile', [DoseCurve.window]),
          style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold),
        ),
        pw.SizedBox(height: 2),
        pw.Text(curve.finding, style: const pw.TextStyle(fontSize: 10.5)),
        // Orele merg de la stânga la dreapta în toate limbile, ca pe celelalte grafice.
        pw.Directionality(
          textDirection: pw.TextDirection.ltr,
          child: pw.Row(
            children: [
              bar('-1', curve.before, PdfInk.adherence),
              for (final (h, hour) in curve.hours.indexed) bar('$h', hour, rise != null && h >= rise ? PdfInk.alert : PdfInk.accent),
            ],
          ),
        ),
        pw.SizedBox(height: 2),
        pw.Text(tr('Media indicelui, după orele trecute de la doză (-1 = ora dinainte)'), style: small),
      ],
    );
  }
}
