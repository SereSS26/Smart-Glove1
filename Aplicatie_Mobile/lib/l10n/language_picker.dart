import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../core/fit_words.dart';
import '../core/theme.dart';
import '../state/providers.dart';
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
    return OutlinedButton.icon(
      icon: const Icon(Symbols.language_rounded),
      label: Text(UiMessages.names[current]!, semanticsLabel: '${tr('Limbă')} · ${UiMessages.names[current]}', textAlign: TextAlign.center),
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(56, 56),
        padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 20, 8),
        side: hairline(),
      ),
      onPressed: () async {
        final chosen = await showModalBottomSheet<String>(
          context: context,
          showDragHandle: true,
          isScrollControlled: true,
          builder: (context) => SafeArea(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .78),
              child: ListView(
                shrinkWrap: true,
                children: [
                  Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(20, 0, 20, 8),
                    child: FitWords.text(tr('Alege limba'), style: Theme.of(context).textTheme.titleLarge),
                  ),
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
            ),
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
