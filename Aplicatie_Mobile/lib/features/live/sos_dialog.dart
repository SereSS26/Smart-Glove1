import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../data/emergency_contact.dart';
import '../../l10n/messages.dart';
import '../../services/share_origin.dart';

/// Afișează dialogul „Ești bine?” cu numărătoare inversă (15 s) atunci când accelerometrul
/// mănușii detectează un șoc brusc urmat de imobilitate (sau la testul din Setări).
Future<void> showSosCheckDialog(
  BuildContext context, {
  EmergencyContact? contact,
  String? patientName,
}) async {
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _SosCheckDialog(contact: contact, patientName: patientName),
  );
}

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
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    final c = widget.contact;
    return AlertDialog(
      scrollable: true,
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
            child: Text(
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
          Text(
            tr('Mănușa a detectat o mișcare sau un impact brusc urmat de repaus.'),
            style: const TextStyle(fontSize: 16, height: 1.35),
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
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: _expired ? AppColors.badFg : AppColors.textMuted),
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
                        if (c.name.isNotEmpty) Text(c.name, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                        if (c.phone.isNotEmpty) Text(c.phone, style: TextStyle(fontSize: 14, color: AppColors.textMuted)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
      actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      actions: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            FilledButton.icon(
              onPressed: () => Navigator.of(context).pop(),
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.ok,
                foregroundColor: Colors.white,
                minimumSize: const Size(double.infinity, 52),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              ),
              icon: const Icon(Symbols.check_circle_rounded),
              label: Text(tr('Sunt bine'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _sending ? null : _sendAlert,
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.badFg,
                side: BorderSide(color: AppColors.bad),
                minimumSize: const Size(double.infinity, 50),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              ),
              icon: const Icon(Symbols.sos_rounded),
              label: Text(tr('Trimite alertă de ajutor'), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
            ),
          ],
        ),
      ],
    );
  }
}
