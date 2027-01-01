import 'dart:math' show min;

import 'package:flutter/material.dart';

import '../l10n/messages.dart';
import 'fit_words.dart';
import 'theme.dart';

/// O întrebare cu două răspunsuri. Cel sigur e primul și închide fereastra; `true` = [confirmLabel].
Future<bool> confirmDialog(
  BuildContext context, {
  required String title,
  String? body,
  required String confirmLabel,
  String? cancelLabel,
  bool danger = false,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      scrollable: true,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
      title: FitWords.text(title),
      content: body == null ? null : FitWords.text(body, style: const TextStyle(fontSize: 17.5, height: 1.4)),
      actionsPadding: DialogButtons.padding,
      actions: [
        DialogButtons(
          cancelLabel: cancelLabel ?? tr('Renunță'),
          onCancel: () => Navigator.pop(c, false),
          confirmLabel: confirmLabel,
          onConfirm: () => Navigator.pop(c, true),
          danger: danger,
        ),
      ],
    ),
  );
  return confirmed ?? false;
}

/// Butoanele unei ferestre: două capsule la fel de late; dacă textele nu încap alături, una sub alta, cu cel sigur jos.
class DialogButtons extends StatelessWidget {
  const DialogButtons({
    super.key,
    required this.cancelLabel,
    required this.onCancel,
    required this.confirmLabel,
    required this.onConfirm,
    this.danger = false,
  });

  final String cancelLabel, confirmLabel;
  final VoidCallback onCancel, onConfirm;
  final bool danger;

  static const padding = EdgeInsets.fromLTRB(20, 4, 20, 20);
  static const _style = TextStyle(fontSize: 17.5, height: 1.25, fontWeight: FontWeight.w600);

  @override
  Widget build(BuildContext context) {
    final cancel = OutlinedButton(
      style: OutlinedButton.styleFrom(foregroundColor: AppColors.text, padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10)),
      onPressed: onCancel,
      child: FitWords.text(cancelLabel, textAlign: TextAlign.center, style: _style),
    );
    final confirm = FilledButton(
      style: FilledButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        backgroundColor: danger ? AppColors.danger : null,
        foregroundColor: danger ? AppColors.onDanger : null,
      ),
      onPressed: onConfirm,
      child: FitWords.text(confirmLabel, textAlign: TextAlign.center, style: _style),
    );
    // Lățimea ferestrei se știe abia la așezare, iar fereastra își cere lățimea de la conținut: o calculăm din ecran.
    final width = min(MediaQuery.sizeOf(context).width - 48, 400) - padding.horizontal;
    final beside = widestOf(context, [cancelLabel, confirmLabel], _style).line + 28 <= (width - 10) / 2;
    return SizedBox(
      width: width,
      child: beside
          ? Row(
              spacing: 10,
              children: [
                Expanded(child: cancel),
                Expanded(child: confirm),
              ],
            )
          : Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 10, children: [confirm, cancel]),
    );
  }
}

/// Întreabă înainte de a pierde ceva nesalvat sau aflat în desfășurare. Funcționează la fel pentru
/// butonul de pe ecran, gestul „înapoi” din Android și închiderea foilor de jos.
class LeaveGuard extends StatelessWidget {
  const LeaveGuard({
    super.key,
    required this.active,
    required this.title,
    required this.body,
    required this.leaveLabel,
    required this.child,
  });

  /// Fals = ecranul se poate închide direct.
  final bool active;
  final String title;
  final String body;
  final String leaveLabel;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return PopScope<Object?>(
      canPop: !active,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final navigator = Navigator.of(context);
        final leave = await confirmDialog(
          context,
          title: title,
          body: body,
          confirmLabel: leaveLabel,
          cancelLabel: tr('Rămân aici'),
          danger: true,
        );
        if (leave && context.mounted) navigator.pop();
      },
      child: child,
    );
  }
}

/// Formular cu modificări nesalvate.
class UnsavedGuard extends StatelessWidget {
  const UnsavedGuard({super.key, required this.changed, required this.child});

  final bool changed;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    return LeaveGuard(
      active: changed,
      title: tr('Ieși fără să salvezi?'),
      body: tr('Modificările făcute aici se pierd.'),
      leaveLabel: tr('Nu salva'),
      child: child,
    );
  }
}
