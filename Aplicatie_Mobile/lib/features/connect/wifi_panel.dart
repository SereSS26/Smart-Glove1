import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../l10n/messages.dart';
import '../../app.dart';
import '../../core/glove_source.dart';
import '../../core/strings.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/usb_glove.dart';
import '../../data/wifi_finder.dart';
import '../../state/providers.dart';
import '../../ui/ui.dart';

/// Mănușa prin Wi-Fi: căutarea în rețea, lista găsită și adresa scrisă de mână.
class WifiPanel extends ConsumerStatefulWidget {
  const WifiPanel({super.key});

  @override
  ConsumerState<WifiPanel> createState() => _WifiPanelState();
}

class _WifiPanelState extends ConsumerState<WifiPanel> {
  final _address = TextEditingController();
  List<WifiGlove>? _found;
  bool _searching = false;

  @override
  void initState() {
    super.initState();
    _address.text = ref.read(settingsProvider).wifiHost ?? '';
  }

  @override
  void dispose() {
    _address.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    setState(() => _searching = true);
    final list = await WifiFinder.find();
    if (mounted) {
      setState(() {
        _found = list;
        _searching = false;
      });
    }
  }

  void _use(String host, {String? name}) {
    final trimmed = host.trim();
    ref.read(settingsProvider.notifier).update((s) => s.copyWith(wifiHost: trimmed, wifiName: name ?? tr('Mănușa')));
    _address.text = trimmed;
    FocusScope.of(context).unfocus();
  }

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    final settings = ref.watch(settingsProvider);
    final connection = ref.watch(connectionProvider).value ?? GloveConnection.disconnected;
    final connected = connection == GloveConnection.connected;
    final hasHost = settings.wifiHost != null && settings.wifiHost!.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppCard(
          child: Row(
            children: [
              Icon(
                connected ? Symbols.wifi_rounded : (hasHost ? Symbols.sync_rounded : Symbols.wifi_find_rounded),
                color: connected ? AppColors.connected : AppColors.amber,
                size: 30,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      connected
                          ? tr('Primesc date prin Wi-Fi')
                          : (hasHost ? tr('Mă conectez la {0}…', [settings.wifiName ?? tr('mănușă')]) : tr('Nicio mănușă aleasă')),
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                    ),
                    Text(
                      hasHost ? settings.wifiHost! : tr('Caută mănușa în rețea sau scrie adresa ei.'),
                      style: TextStyle(fontSize: 15, color: AppColors.textMuted),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        OutlineBigButton(
          icon: Symbols.wifi_find_rounded,
          title: _searching ? tr('Caut mănușa…') : tr('Caută mănușa'),
          onPressed: _searching ? null : _search,
        ),
        if (_found != null) ...[
          const SizedBox(height: 12),
          if (_found!.isEmpty)
            Text(
              tr('Nicio mănușă găsită. Verifică dacă e pornită și pe același Wi-Fi.'),
              style: TextStyle(fontSize: 16, color: AppColors.textMuted),
            )
          else
            for (final g in _found!) ...[
              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(g.name, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
                    Text(g.host, style: TextStyle(fontSize: 15, color: AppColors.textMuted)),
                    const SizedBox(height: 10),
                    GradientButton(
                      label: tr(S.connect),
                      height: 52,
                      onPressed: () => _use(g.host, name: g.name),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
            ],
        ],
        const SizedBox(height: 12),
        OutlineBigButton(
          icon: Symbols.wifi_tethering_rounded,
          title: tr('Conectare directă'),
          subtitle: tr('rețea „Manusa-XXXX” · parolă {0}', [WifiFinder.apPassword]),
          onPressed: () => _use(WifiFinder.apHost, name: tr('Mănușa (direct)')),
        ),
        const SizedBox(height: 14),
        AppCard(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          child: Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              tilePadding: EdgeInsets.zero,
              childrenPadding: const EdgeInsets.only(bottom: 12),
              leading: Icon(Symbols.tune_rounded, color: AppColors.accentDark),
              title: Text(tr('Opțiuni avansate și ajutor'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
              children: [
                if (!connected) ...[
                  Text(
                    tr('1. Pornește mănușa și las-o nemișcată 2 secunde.\n2. Conectează telefonul la același Wi-Fi (sau la „Manusa-XXXX”).\n3. Apasă „Caută mănușa” sau „Conectare directă”.'),
                    style: TextStyle(fontSize: 15, height: 1.45, color: AppColors.textMuted),
                  ),
                  const SizedBox(height: 14),
                ],
                if (connected) ...[const WifiSetupCard(), const SizedBox(height: 14)],
                Align(alignment: AlignmentDirectional.centerStart, child: SectionLabel(tr('Adresa IP manuală'))),
                const SizedBox(height: 8),
                TextField(
                  controller: _address,
                  // TextInputType.url afișează punctul „.” pe iOS indiferent de limba tastaturii (RO/FR/DE/HU).
                  keyboardType: TextInputType.url,
                  textDirection: TextDirection.ltr,
                  style: const TextStyle(fontSize: 18),
                  decoration: InputDecoration(hintText: tr('ex. 192.168.1.37')),
                ),
                const SizedBox(height: 10),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(54)),
                  onPressed: () {
                    if (!WifiFinder.isValidHost(_address.text)) {
                      showMessage(tr('Adresa nu e bună. Scrie-o ca în exemplu: 192.168.1.37'));
                      return;
                    }
                    _use(_address.text);
                  },
                  child: Text(tr('Folosește')),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Cât timp mănușa e pe USB: îi trimite rețeaua Wi-Fi (comanda „W rețea;parolă”), ca s-o poți folosi fără cablu.
class WifiSetupCard extends ConsumerStatefulWidget {
  const WifiSetupCard({super.key});

  @override
  ConsumerState<WifiSetupCard> createState() => _WifiSetupCardState();
}

class _WifiSetupCardState extends ConsumerState<WifiSetupCard> {
  final _ssid = TextEditingController();
  final _password = TextEditingController();
  bool _show = false;

  @override
  void dispose() {
    _ssid.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final ssid = _ssid.text.replaceAll(RegExp(r'[\r\n]'), '').trim();
    final password = _password.text.replaceAll(RegExp(r'[\r\n]'), '');
    if (ssid.isEmpty || ssid.contains(';')) {
      showMessage(tr('Scrie numele rețelei (fără „;”).'));
      return;
    }
    final source = ref.read(gloveSourceProvider);
    final ok = source is UsbGlove && await source.sendLine('W $ssid;$password');
    if (!mounted) return;
    if (ok) {
      _password.clear();
      FocusScope.of(context).unfocus();
      showMessage(tr('Am trimis rețeaua mănușii. Se va reconecta automat la ea.'));
    } else {
      showMessage(tr('Mănușa nu este conectată.'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Symbols.wifi_rounded, color: AppColors.accentDark, size: 26),
              const SizedBox(width: 10),
              Expanded(
                child: Text(tr('Pune mănușa pe Wi-Fi'), style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            tr('Mănușa ține minte rețeaua. Data viitoare o folosești fără cablu de date: alege Wi-Fi ca sursă.'),
            style: TextStyle(fontSize: 15, color: AppColors.textMuted),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _ssid,
            style: const TextStyle(fontSize: 18),
            decoration: InputDecoration(hintText: tr('Numele rețelei')),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _password,
            obscureText: !_show,
            style: const TextStyle(fontSize: 18),
            decoration: InputDecoration(
              hintText: tr('Parola rețelei'),
              suffixIcon: IconButton(
                tooltip: _show ? tr('Ascunde parola') : tr('Arată parola'),
                onPressed: () => setState(() => _show = !_show),
                icon: Icon(_show ? Symbols.visibility_off_rounded : Symbols.visibility_rounded),
              ),
            ),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(onPressed: _send, icon: const Icon(Symbols.send_rounded), label: Text(tr('Trimite mănușii'))),
        ],
      ),
    );
  }
}
