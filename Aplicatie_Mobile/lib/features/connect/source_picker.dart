import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../l10n/messages.dart';
import '../../core/strings.dart';
import '../../core/theme.dart';
import '../../data/settings_store.dart';
import '../../state/providers.dart';
import '../../ui/ui.dart';

/// De unde vin datele: mănușa prin Bluetooth sau date simulate (la dezvoltare, și prin USB).
class SourcePicker extends ConsumerWidget {
  const SourcePicker({super.key, this.onChanged});

  /// Apelat după schimbare pentru actualizarea fluxului de conectare.
  final ValueChanged<DataSource>? onChanged;

  static const _icons = {
    DataSource.demo: Symbols.auto_awesome_rounded,
    DataSource.usb: Symbols.usb_rounded,
    DataSource.ble: Symbols.bluetooth_rounded,
  };

  static String _hint(DataSource source) => switch (source) {
    DataSource.demo => tr('Mănușă simulată, fără hardware.'),
    DataSource.usb => tr('Doar pentru dezvoltare: mănușa legată prin USB la calculator.'),
    DataSource.ble => tr('Mănușa reală, prin Bluetooth.'),
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tr = translationsOf(context);
    final source = ref.watch(settingsProvider.select((s) => s.source));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(tr(S.dataSource), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
        const SizedBox(height: 10),
        ChoiceTiles<DataSource>(
          minTileWidth: 136,
          options: [for (final s in DataSource.visible) Choice(s, s.label, icon: _icons[s])],
          selected: source,
          onChanged: (v) {
            ref.read(settingsProvider.notifier).update((s) => s.copyWith(source: v));
            onChanged?.call(v);
          },
        ),
        const SizedBox(height: 8),
        Text(_hint(source), style: TextStyle(fontSize: 15, color: AppColors.textMuted)),
      ],
    );
  }
}
