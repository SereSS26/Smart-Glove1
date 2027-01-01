import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../core/theme.dart';
import '../core/widgets.dart';
import '../state/providers.dart';
import '../ui/app_sheet.dart';
import '../ui/settings_rows.dart';
import 'messages.dart';

class LanguageController extends Notifier<String> {
  @override
  String build() => UiMessages.language;

  Future<void> select(String code) async {
    if (await UiMessages.load(code)) {
      state = code;
      await ref.read(prefsProvider).setString('ui.language', code);
    }
  }
}

final languageProvider = NotifierProvider<LanguageController, String>(LanguageController.new);

class LanguagePicker extends ConsumerWidget {
  const LanguagePicker({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(languageProvider);
    return GlassCapsuleButton(
      icon: Symbols.language_rounded,
      label: UiMessages.names[current]!,
      semanticsLabel: '${tr('Limbă')} · ${UiMessages.names[current]}',
      onPressed: () async {
        final chosen = await showAppSheet<String>(
          context,
          (context) => AppSheet(
            title: tr('Alege limba'),
            children: [
              SettingsGroup(
                children: [
                  for (final entry in UiMessages.names.entries)
                    ListTile(
                      minTileHeight: 58,
                      selected: current == entry.key,
                      title: Text(
                        entry.value,
                        locale: UiMessages.localeFor(entry.key),
                        style: TextStyle(fontFamily: UiMessages.scriptFonts[entry.key]),
                      ),
                      trailing: current == entry.key ? Icon(Symbols.check_rounded, color: AppColors.accentDark) : null,
                      onTap: () => Navigator.pop(context, entry.key),
                    ),
                ],
              ),
            ],
          ),
        );
        if (chosen != null && chosen != current && context.mounted) {
          try {
            await ref.read(languageProvider.notifier).select(chosen);
          } catch (_) {
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Limba nu s-a putut încărca. Încearcă din nou.'))));
            }
          }
        }
      },
    );
  }
}
