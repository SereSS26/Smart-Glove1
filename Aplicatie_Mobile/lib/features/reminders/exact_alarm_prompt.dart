import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/leave_guard.dart';
import '../../l10n/messages.dart';
import '../../state/providers.dart';
import '../../state/reminder_providers.dart';

/// La primul reminder: dacă telefonul nu lasă aplicația să sune la minut, explică de ce e nevoie
/// de „Alarme și mementouri” și deschide setarea. Se întreabă o singură dată.
Future<void> askExactAlarms(BuildContext context, WidgetRef ref) async {
  final notes = ref.read(notificationsProvider);
  final prefs = ref.read(prefsProvider);
  try {
    await notes.requestPermission();
  } catch (_) {
    // Programul este deja salvat; refuzul sistemului nu trebuie să repete inserarea.
  }
  await ref.read(remindersActionsProvider).reschedule();
  if (prefs.getBool('rem.exactAsked') == true || await notes.canScheduleExact()) return;
  await prefs.setBool('rem.exactAsked', true);
  if (!context.mounted) return;
  final go = await confirmDialog(
    context,
    title: tr('Remindere la ora exactă'),
    body: tr(
      'Ca reminderul pentru medicament să sune exact la ora aleasă, telefonul cere permisiunea „Alarme și mementouri”.\n\nFără ea, notificarea poate întârzia câteva minute.',
    ),
    confirmLabel: tr('Deschide setarea'),
    cancelLabel: tr('Mai târziu'),
  );
  if (!go) return;
  await notes.requestExact();
  await ref.read(remindersActionsProvider).reschedule();
}
