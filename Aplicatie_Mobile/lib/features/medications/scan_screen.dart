import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../l10n/messages.dart';
import '../../app.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/medicine_catalog.dart';
import '../../data/prescription_parser.dart';
import '../../services/image_reading/image_reading.dart';
import '../../ui/ui.dart';
import 'import_text_screen.dart';
import 'review_medications_screen.dart';

enum ScanTarget { prescription, package }

/// A still photo avoids requiring a steady hand over a live scanning window.
/// Both paths use real, local models. No photo is uploaded to an OCR service.
class ScanScreen extends StatefulWidget {
  const ScanScreen({super.key, this.imagePath, this.reader, this.codeReader, this.target = ScanTarget.prescription});
  final String? imagePath;
  final ScanTarget target;

  /// Text reader injection for existing tests/shared images; production uses rich OCR results.
  final Future<String> Function(String path)? reader;
  final Future<List<String>> Function(String path)? codeReader;

  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> {
  bool _reading = false;
  String? _error;
  bool get _package => widget.target == ScanTarget.package;

  @override
  void initState() {
    super.initState();
    if (widget.imagePath != null) WidgetsBinding.instance.addPostFrameCallback((_) => _read(widget.imagePath!));
  }

  Future<void> _pick(ImageSource source) async {
    if (_reading) return;
    // Pe iOS, UIImagePickerController (image_picker) cere nativ permisiunea de cameră și nu
    // depinde de macro-ul CocoaPods PERMISSION_CAMERA (care lipsește sub Swift Package Manager).
    if (!kIsWeb && !Platform.isIOS && source == ImageSource.camera) {
      try {
        final status = await Permission.camera.request();
        if (!status.isGranted) {
          if (mounted) {
            setState(() {
              _error = status.isPermanentlyDenied
                  ? tr('Camera este blocată din setările telefonului. Permite accesul la cameră pentru a fotografia cutia sau codul.')
                  : tr('Este nevoie de permisiunea pentru cameră ca să fotografiezi cutia, codul QR sau rețeta.');
            });
            if (status.isPermanentlyDenied) {
              showMessage(
                tr('Deschide Setările telefonului pentru a permite camera.'),
                actionLabel: tr('Setări'),
                onAction: openAppSettings,
              );
            }
          }
          return;
        }
      } catch (_) {
        // În medii fără plugin nativ de permisiuni (ex. teste), lăsăm image_picker să continue.
      }
    }
    if (!mounted) return;
    setState(() {
      _reading = true;
      _error = null;
    });
    try {
      // 1600 px este suficient pentru OCR clar și coduri QR/DataMatrix și previne crash-ul OOM pe iPhone.
      final photo = await ImagePicker().pickImage(source: source, maxWidth: 1600, maxHeight: 1600, imageQuality: 85);
      if (photo != null && mounted) await _read(photo.path);
    } catch (_) {
      if (mounted) setState(() => _error = tr('Nu am putut deschide poza. Alege alta sau introdu textul manual.'));
    } finally {
      if (mounted) setState(() => _reading = false);
    }
  }

  Future<void> _read(String path) async {
    if (!mounted) return;
    setState(() {
      _reading = true;
      _error = null;
    });
    List<ParsedMed> found = [];
    List<String> scannedCodes = [];
    String text = '';
    bool unclear = false;
    bool unknownCode = false;
    var origin = _package ? tr('fotografia cutiei') : tr('fotografia rețetei');
    try {
      // Citim coduri QR, DataMatrix și coduri de bare pe ambele fluxuri (cutie și rețetă).
      try {
        scannedCodes = await (widget.codeReader ?? readImageCodes)(path);
      } catch (_) {
        /* OCR remains a real fallback. */
      }
      if (scannedCodes.isNotEmpty) {
        final identities = <String, MedicineIdentity>{};
        for (final code in scannedCodes) {
          final identity = MedicineCatalog.byCode(code) ?? MedicineCatalog.byCim(code);
          if (identity != null) identities[identity.gtin] = identity;
        }
        if (identities.length > 1) {
          if (mounted) setState(() => _error = tr('Am citit mai multe produse. Fotografiază o singură cutie.'));
          return;
        }
        if (identities.length == 1) {
          found = [identities.values.single.toParsedMed()];
          origin = tr('codul cutiei · catalog local');
        } else {
          unknownCode = true;
        }
      }
      if (found.isEmpty) {
        final result = widget.reader == null ? await readImageText(path) : ImageTextResult(await widget.reader!(path));
        text = result.text.trim();
        unclear = result.unclear;
        if (!unclear) found = _package ? parseMedicinePackage(text) : parsePrescription(text);
        // OCR is a transcription, not a confirmed medicine identity.
        for (final med in found) {
          markOcrProposal(med);
        }
        origin = tr('fotografie · concentrație de completat manual');
      }
    } catch (_) {
      if (mounted) setState(() => _error = tr('Nu am putut citi poza. Încearcă una mai clară sau introdu textul manual.'));
      return;
    } finally {
      // Poza trimisă din altă aplicație e ștearsă de cine a primit-o.
      if (path != widget.imagePath) unawaited(discardPhoto(path).catchError((_) {}));
      if (mounted) setState(() => _reading = false);
    }
    if (!mounted) return;
    if (found.isEmpty || unclear) {
      if (unknownCode && scannedCodes.isNotEmpty) {
        final shown = scannedCodes.first.length > 48 ? '${scannedCodes.first.substring(0, 48)}…' : scannedCodes.first;
        showMessage(tr('Cod citit ({0}), dar nu este în catalogul local. Fotografiază numele de pe cutie sau scrie-l manual.', [shown]));
      } else if (unclear) {
        showMessage(tr('Poza nu este suficient de clară. Nu am identificat sigur un medicament.'));
      }
      await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ImportTextScreen(initial: text, fromScan: true)));
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ReviewMedicationsScreen(found: found, originLabel: origin),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(AppSizes.pagePadding, 16, AppSizes.pagePadding, 32),
          children: [
            BackHeader(
              title: _package ? tr('Scanează cutia') : tr('Scanează rețeta'),
              subtitle: tr('Poza se citește pe dispozitiv. Nu o trimitem unui server.'),
            ),
            const SizedBox(height: 18),
            if (_reading)
              AppCard(
                child: Padding(
                  padding: EdgeInsets.symmetric(vertical: 30),
                  child: Column(
                    children: [
                      CircularProgressIndicator(),
                      SizedBox(height: 16),
                      Text(tr('Citesc poza…'), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                    ],
                  ),
                ),
              )
            else ...[
              GradientButton(label: tr('Fă o poză'), icon: Symbols.photo_camera_rounded, onPressed: () => _pick(ImageSource.camera)),
              const SizedBox(height: 12),
              OutlineBigButton(
                icon: Symbols.photo_library_rounded,
                title: tr('Alege din galerie'),
                subtitle: tr('o poză făcută deja'),
                onPressed: () => _pick(ImageSource.gallery),
              ),
              const SizedBox(height: 12),
              TextButton(
                onPressed: () => Navigator.of(context).pushReplacement(MaterialPageRoute<void>(builder: (_) => const ImportTextScreen())),
                style: TextButton.styleFrom(minimumSize: const Size.fromHeight(64)),
                child: Text(tr('Introdu textul manual')),
              ),
              const SizedBox(height: 12),
              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _package ? tr('O singură cutie, în lumină bună') : tr('Pune rețeta pe o masă'),
                      style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      _package
                          ? tr(
                              'Fotografiază codul QR, DataMatrix sau codul de bare. Dacă nu este recunoscut, fotografiază fața cutiei, cu numele și concentrația.',
                            )
                          : tr(
                              'Fotografiază pagina întreagă, drept și fără umbre. Textul tipărit se citește mai bine; scrisul de mână poate necesita corectare.',
                            ),
                      style: const TextStyle(fontSize: 18, height: 1.4),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      _package
                          ? tr('Cutia poate identifica produsul. Doza și orele se completează numai după rețetă.')
                          : tr('Nu stabilim un tratament. Vei confirma numele, doza și fiecare oră înainte de salvare.'),
                      style: TextStyle(fontSize: 17, color: AppColors.textMuted),
                    ),
                  ],
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    _error!,
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: AppColors.warningFg),
                  ),
                ),
              ],
              const SizedBox(height: 18),
              if (kIsWeb)
                Text(
                  tr('La prima citire, browserul descarcă modelul. Fotografia rămâne pe dispozitiv.'),
                  style: TextStyle(fontSize: 16, color: AppColors.textMuted),
                ),
              if (_package) ...[
                const SizedBox(height: 10),
                Text(
                  tr(
                    'Catalogul local acoperă {0} produse. Pentru celelalte folosim textul fotografiei, pe care îl vei verifica. Codul nu confirmă autenticitatea cutiei.',
                    [MedicineCatalog.entries.length],
                  ),
                  style: TextStyle(fontSize: 16, color: AppColors.textMuted),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}
