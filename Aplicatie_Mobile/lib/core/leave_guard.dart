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
      content: body == null ? null : FitWords.text(body, style: const TextStyle(fontSize: 18, height: 1.4)),
      actionsOverflowButtonSpacing: 8,
      actions: [
        TextButton(
          style: TextButton.styleFrom(minimumSize: const Size(96, AppSizes.touchTarget)),
          onPressed: () => Navigator.pop(c, false),
          child: FitWords.text(cancelLabel ?? tr('Renunță'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 18)),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            minimumSize: const Size(110, AppSizes.touchTarget),
            backgroundColor: danger ? AppColors.recording : null,
            foregroundColor: danger ? AppColors.onDanger : null,
          ),
          onPressed: () => Navigator.pop(c, true),
          child: FitWords.text(confirmLabel, textAlign: TextAlign.center, style: const TextStyle(fontSize: 18)),
        ),
      ],
    ),
  );
  return confirmed ?? false;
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
