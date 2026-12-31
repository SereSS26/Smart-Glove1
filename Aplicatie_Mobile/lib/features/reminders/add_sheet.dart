import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../l10n/messages.dart';
import '../../core/fit_words.dart';
import '../../core/theme.dart';
import '../../data/medications.dart';
import '../../ui/ui.dart';
import '../medications/import_text_screen.dart';
import '../medications/scan_screen.dart';
import 'medication_form.dart';
import 'reminder_edit_screen.dart';

/// Ce se poate adăuga din fila Remindere: rețeta (scanată sau ca text), un medicament, un reminder.
Future<void> showAddSheet(BuildContext context) {
  void go(Widget screen) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (c) {
      void pick(VoidCallback f) {
        Navigator.pop(c);
        f();
      }

      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(AppSizes.pagePadding, 0, AppSizes.pagePadding, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FitWords.text(tr('Ce adaugi?'), style: Theme.of(c).textTheme.titleLarge),
              const SizedBox(height: 12),
              SettingsGroup(
                icons: true,
                children: [
                  NavRow(
                    icon: Symbols.medication_rounded,
                    iconColor: AppColors.accent,
                    title: tr('Adaugă manual'),
                    subtitle: tr('denumire, notă și orele alese de tine'),
                    onTap: () => pick(() => go(const MedicationEditScreen())),
                  ),
                  NavRow(
                    icon: Symbols.photo_camera_rounded,
                    iconColor: AppColors.healthTeal,
                    title: tr('Scanează cutia sau codul'),
                    subtitle: tr('fotografie, cod de bare sau cod 2D'),
                    onTap: () => pick(() => go(const ScanScreen(target: ScanTarget.package))),
                  ),
                  NavRow(
                    icon: Symbols.document_scanner_rounded,
                    iconColor: AppColors.healthIndigo,
                    title: tr('Scanează rețeta'),
                    subtitle: tr('cu camera sau o fotografie'),
                    onTap: () => pick(() => go(const ScanScreen(target: ScanTarget.prescription))),
                  ),
                  NavRow(
                    icon: Symbols.content_paste_rounded,
                    iconColor: AppColors.healthPurple,
                    title: tr('Importă din notițe'),
                    subtitle: tr('lipești textul rețetei'),
                    onTap: () => pick(() => go(const ImportTextScreen())),
                  ),
                  NavRow(
                    icon: Symbols.ecg_heart_rounded,
                    iconColor: AppColors.healthRed,
                    title: tr('Reminder de test'),
                    subtitle: tr('evaluarea zilnică, la ora aleasă'),
                    onTap: () => pick(() => go(const ReminderEditScreen(kind: ReminderKind.test))),
                  ),
                  NavRow(
                    icon: Symbols.notifications_rounded,
                    iconColor: AppColors.mod,
                    title: tr('Alt reminder'),
                    subtitle: tr('exerciții, plimbare, apă…'),
                    onTap: () => pick(() => go(const ReminderEditScreen())),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );
}
