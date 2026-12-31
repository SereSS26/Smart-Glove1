import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/clinic_repository.dart';
import '../../l10n/messages.dart';
import '../../services/feedback.dart';
import '../../services/image_reading/image_reading.dart';
import '../../state/clinic_providers.dart';
import '../../ui/ui.dart';
import '../auth/register_screen.dart';

/// Codul din pozele sau textele citite: șase litere și cifre, cu sau fără liniuță. null = altceva.
String? careCodeFrom(String text) {
  final match = RegExp(r'^\s*([A-Za-z0-9]{3})[\s-]?([A-Za-z0-9]{3})\s*$').firstMatch(text);
  return match == null ? null : '${match[1]}-${match[2]}'.toUpperCase();
}

/// Medicul adaugă un pacient cu codul lui, scris sau scanat de pe ecranul pacientului.
/// Se închide cu `true` după ce pacientul a fost adăugat.
class AddPatientScreen extends ConsumerStatefulWidget {
  const AddPatientScreen({super.key});

  @override
  ConsumerState<AddPatientScreen> createState() => _AddPatientScreenState();
}

class _AddPatientScreenState extends ConsumerState<AddPatientScreen> {
  final _code = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } on ClinicException catch (e) {
      Haptics.medium();
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _link() => _run(() async {
    final code = careCodeFrom(_code.text);
    if (code == null) throw ClinicException(tr('Codul are 6 caractere, ca „K7P-3QX”.'));
    await ref.read(clinicProvider).linkPatient(code);
    if (mounted) Navigator.of(context).pop(true);
  });

  Future<void> _scan() => _run(() async {
    if (!kIsWeb && !Platform.isIOS && !(await Permission.camera.request()).isGranted) {
      throw ClinicException(tr('Aplicația nu are voie să folosească camera. Scrie codul sau permite accesul din setările telefonului.'));
    }
    final XFile? photo;
    final List<String> found;
    try {
      photo = await ImagePicker().pickImage(source: ImageSource.camera, maxWidth: 1600, maxHeight: 1600, imageQuality: 90);
      if (photo == null) return;
      found = await readImageCodes(photo.path);
    } catch (_) {
      throw ClinicException(tr('Nu am putut citi poza. Încearcă din nou sau scrie codul.'));
    }
    await discardPhoto(photo.path);
    final code = found.map(careCodeFrom).nonNulls.firstOrNull;
    if (code == null) throw ClinicException(tr('Nu am găsit un cod de pacient în poză. Apropie telefonul de codul QR.'));
    _code.text = code;
    await ref.read(clinicProvider).linkPatient(code);
    if (mounted) Navigator.of(context).pop(true);
  });

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: ListView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.fromLTRB(AppSizes.pagePadding, 16, AppSizes.pagePadding, 24),
              children: [
                BackHeader(title: tr('Adaugă pacient')),
                const SizedBox(height: 12),
                Text(
                  tr('Pacientul găsește codul în aplicația lui, la Setări › Codul pentru medic.'),
                  style: TextStyle(fontSize: 17, height: 1.35, color: AppColors.textMuted),
                ),
                LabeledField(
                  label: tr('Codul pacientului'),
                  child: TextField(
                    controller: _code,
                    textCapitalization: TextCapitalization.characters,
                    textDirection: TextDirection.ltr,
                    textAlign: TextAlign.center,
                    autocorrect: false,
                    enableSuggestions: false,
                    inputFormatters: [FilteringTextInputFormatter.allow(RegExp('[A-Za-z0-9 -]')), LengthLimitingTextInputFormatter(8)],
                    style: const TextStyle(fontSize: 24, letterSpacing: 3, fontWeight: FontWeight.w800),
                    decoration: const InputDecoration(hintText: 'K7P-3QX'),
                    onSubmitted: (_) => _link(),
                  ),
                ),
                FormError(_error),
                GradientButton(
                  label: _busy ? tr('Se caută…') : tr('Adaugă'),
                  icon: Symbols.person_add_rounded,
                  onPressed: _busy ? null : _link,
                ),
                const SizedBox(height: 10),
                OutlineBigButton(
                  icon: Symbols.qr_code_scanner_rounded,
                  title: tr('Scanează codul QR'),
                  subtitle: tr('de pe ecranul pacientului'),
                  onPressed: _busy ? null : _scan,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
