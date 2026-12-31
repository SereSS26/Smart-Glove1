import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:printing/printing.dart';

import '../app.dart' show showMessage;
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
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(AppSizes.pagePadding, 16, AppSizes.pagePadding, 10),
              child: BackHeader(title: widget.report.title, subtitle: widget.report.subtitle),
            ),
            Expanded(
              child: PdfPreview(
                build: (_) => _pdf,
                useActions: false,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                scrollViewDecoration: BoxDecoration(color: AppColors.background),
                loadingWidget: CircularProgressIndicator(color: AppColors.accent),
                onError: (_, _) => Padding(
                  padding: const EdgeInsets.all(24),
                  child: EmptyState(
                    icon: Symbols.picture_as_pdf_rounded,
                    text: tr('Raportul nu se poate arăta aici, dar îl poți trimite sau deschide în altă aplicație.'),
                  ),
                ),
              ),
            ),
            Padding(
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
            ),
          ],
        ),
      ),
    );
  }
}
