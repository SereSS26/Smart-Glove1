import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:printing/printing.dart';

import '../app.dart' show showMessage;
import '../core/responsive.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import '../l10n/messages.dart';
import '../services/report_service.dart';
import '../ui/ui.dart';

/// Raportul așa cum va fi trimis: pagina PDF pe ecran, apoi trimiterea ca PDF sau CSV.
class ReportPreviewScreen extends StatefulWidget {
  const ReportPreviewScreen({super.key, required this.report});

  final PrintableReport report;

  @override
  State<ReportPreviewScreen> createState() => _ReportPreviewScreenState();
}

class _ReportPreviewScreenState extends State<ReportPreviewScreen> {
  late final Future<Uint8List> _pdf = widget.report.build();
  bool _busy = false;

  Future<void> _share({required bool pdf}) async {
    setState(() => _busy = true);
    try {
      await widget.report.share(pdf: pdf);
    } catch (_) {
      showMessage(tr('Nu am putut trimite raportul. Încearcă din nou.'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    final header = Padding(
      padding: const EdgeInsets.fromLTRB(AppSizes.pagePadding, 16, AppSizes.pagePadding, 10),
      child: BackHeader(title: widget.report.title, subtitle: widget.report.subtitle),
    );
    final page = PdfPreview(
      build: (_) => _pdf,
      useActions: false,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      scrollViewDecoration: BoxDecoration(color: AppColors.background),
      loadingWidget: CircularProgressIndicator(color: AppColors.accent),
      onError: (_, _) => SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: EmptyState(
          icon: Symbols.picture_as_pdf_rounded,
          text: tr('Raportul nu se poate arăta aici, dar îl poți trimite sau deschide în altă aplicație.'),
        ),
      ),
    );
    final buttons = Padding(
      padding: const EdgeInsets.fromLTRB(AppSizes.pagePadding, 12, AppSizes.pagePadding, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          GradientButton(
            label: _busy ? tr('Se pregătește…') : tr('Trimite PDF'),
            icon: Symbols.send_rounded,
            onPressed: _busy ? null : () => _share(pdf: true),
          ),
          if (widget.report.hasCsv) ...[
            const SizedBox(height: 10),
            OutlineBigButton(
              icon: Symbols.table_rows_rounded,
              title: tr('Trimite datele ca CSV'),
              subtitle: tr('un rând pe zi, pentru Excel'),
              onPressed: _busy ? null : () => _share(pdf: false),
            ),
          ],
        ],
      ),
    );
    final size = MediaQuery.sizeOf(context);
    final Widget body;
    if (size.width > size.height && size.height < AppBreakpoints.compact) {
      // Telefonul ținut culcat: documentul stă lângă butoane, pe toată înălțimea.
      body = Row(
        children: [
          Expanded(child: page),
          SizedBox(
            width: size.width * 0.42,
            child: SingleChildScrollView(child: Column(children: [header, buttons])),
          ),
        ],
      );
    } else if (MediaQuery.textScalerOf(context).scale(16) * 22 > size.height) {
      // Ecran mic și text foarte mare: titlul și butoanele ocupă tot ecranul, iar documentul vine sub ele. Invers, cine ar
      // trage de document l-ar derula numai pe el și n-ar mai ajunge la butoane.
      body = ListView(
        children: [
          header,
          buttons,
          SizedBox(height: size.height * 0.8, child: page),
        ],
      );
    } else {
      body = Column(
        children: [
          header,
          Expanded(child: page),
          buttons,
        ],
      );
    }
    return Scaffold(body: SafeArea(child: body));
  }
}
