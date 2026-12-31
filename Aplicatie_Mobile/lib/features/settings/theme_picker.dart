import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/strings.dart';
import '../../l10n/messages.dart';
import '../../state/providers.dart';
import '../../ui/ui.dart';

/// Tema aplicației: ca telefonul, deschisă sau întunecată.
class ThemePicker extends ConsumerWidget {
  const ThemePicker({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tr = translationsOf(context);
    return AppSegmented<ThemeMode>(
      options: [
        Choice(ThemeMode.system, tr(S.themeSystem)),
        Choice(ThemeMode.light, tr(S.themeLight)),
        Choice(ThemeMode.dark, tr(S.themeDark)),
      ],
      selected: ref.watch(settingsProvider.select((s) => s.themeMode)),
      onChanged: (mode) => ref.read(settingsProvider.notifier).update((s) => s.copyWith(themeMode: mode)),
    );
  }
}
