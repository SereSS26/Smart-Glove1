import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/fit_words.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../data/emergency_contact.dart';
import '../../data/safety_event.dart';
import '../../l10n/messages.dart';
import '../../services/share_origin.dart';

/// Afișează dialogul „Ești bine?” cu numărătoare inversă (15 s) atunci când accelerometrul
/// mănușii detectează un șoc brusc urmat de imobilitate (sau la testul din Setări).
/// Întoarce ce a răspuns omul.
Future<SafetyOutcome> showSosCheckDialog(BuildContext context, {EmergencyContact? contact, String? patientName}) async =>
    await showDialog<SafetyOutcome>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _SosCheckDialog(contact: contact, patientName: patientName),
    ) ??
    SafetyOutcome.noAnswer;

class _SosCheckDialog extends StatefulWidget {
  const _SosCheckDialog({this.contact, this.patientName});

  final EmergencyContact? contact;
  final String? patientName;

  @override
  State<_SosCheckDialog> createState() => _SosCheckDialogState();
}

class _SosCheckDialogState extends State<_SosCheckDialog> {
  static const _totalSeconds = 15;
  int _left = _totalSeconds;
  bool _sending = false;
  bool _expired = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      if (_left <= 1) {
        t.cancel();
        setState(() {
          _left = 0;
          _expired = true;
        });
      } else {
        setState(() => _left--);
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _sendAlert() async {
    if (_sending) return;
    _timer?.cancel();
    setState(() => _sending = true);
    final who = (widget.patientName ?? '').trim().isEmpty ? tr('Pacient') : widget.patientName!.trim();
    final contactParts = [
      if ((widget.contact?.name ?? '').trim().isNotEmpty) widget.contact!.name.trim(),
      if ((widget.contact?.phone ?? '').trim().isNotEmpty) widget.contact!.phone.trim(),
    ];
    final contactText = contactParts.isEmpty ? '' : '\n${tr('Contact de urgență')}: ${contactParts.join(' · ')}';
    final msg = tr(
      'ALERTĂ SOS — {0} a avut un șoc brusc detectat de mănușa inteligentă la ora {1}. Te rugăm să verifici dacă este bine.{2}',
      [who, Fmt.time(DateTime.now()), contactText],
    );
    try {
      await SharePlus.instance.share(
        ShareParams(text: msg, subject: tr('Alertă SOS · Mănușa Inteligentă'), sharePositionOrigin: shareOrigin()),
      );
    } catch (_) {
      // Pe simulatoare fără aplicații de partajare, dialogul se închide curat.
    }
    if (mounted) Navigator.of(context).pop(SafetyOutcome.help);
  }

  static Widget _label(String text) => FitWords(
    child: Text(
      text,
      textAlign: TextAlign.center,
      textWidthBasis: TextWidthBasis.longestLine,
      style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    final c = widget.contact;
    return AlertDialog(
      scrollable: true,
      insetPadding: const EdgeInsets.all(20),
      titlePadding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
      contentPadding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
      backgroundColor: AppColors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      title: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(color: AppColors.badBg, shape: BoxShape.circle),
            child: Icon(Symbols.emergency_rounded, color: AppColors.badFg, size: 26),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: FitWords.text(
              tr('Ești bine?'),
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: AppColors.badFg),
            ),
          ),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FitWords.text(
            tr('Mănușa a detectat o mișcare sau un impact brusc urmat de repaus.'),
            style: const TextStyle(fontSize: 18, height: 1.35),
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: _left / _totalSeconds,
              minHeight: 8,
              backgroundColor: AppColors.track,
              color: _expired ? AppColors.bad : AppColors.accent,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            _expired
                ? tr('Timpul de confirmare a expirat. Apasă mai jos pentru a trimite mesajul de ajutor.')
                : tr('Confirmă în {0} s dacă totul este în regulă.', [_left]),
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: _expired ? AppColors.badFg : AppColors.textMuted),
          ),
          if (c != null && c.isValid) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: AppColors.surfaceRaised,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.cardBorder),
              ),
              child: Row(
                children: [
                  Icon(Symbols.contact_phone_rounded, size: 20, color: AppColors.accentDark),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (c.name.isNotEmpty) Text(c.name, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                        if (c.phone.isNotEmpty) Text(c.phone, style: TextStyle(fontSize: 16, color: AppColors.textMuted)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
      actionsPadding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
      actions: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            FilledButton.icon(
              onPressed: () => Navigator.of(context).pop(_expired ? SafetyOutcome.noAnswer : SafetyOutcome.ok),
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.okFg,
                foregroundColor: AppColors.okBg,
                minimumSize: const Size.fromHeight(AppSizes.buttonHeight),
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              ),
              icon: const Icon(Symbols.check_circle_rounded),
              label: _label(tr('Sunt bine')),
            ),
            const SizedBox(height: 14),
            OutlinedButton.icon(
              onPressed: _sending ? null : _sendAlert,
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.badFg,
                side: BorderSide(color: AppColors.bad),
                minimumSize: const Size.fromHeight(AppSizes.buttonHeight),
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              ),
              icon: const Icon(Symbols.sos_rounded),
              label: _label(tr('Trimite alertă de ajutor')),
            ),
          ],
        ),
      ],
    );
  }
}
