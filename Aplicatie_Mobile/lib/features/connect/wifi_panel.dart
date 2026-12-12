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
    ref.read(settingsProvider.notifier).update((s) => s.copyWith(wifiHost: host.trim(), wifiName: name ?? s.wifiName ?? tr('Mănușa')));
    _address.text = host.trim();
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
          title: _searching ? tr('Caut în rețea…') : tr('Caută mănușa în rețea'),
          subtitle: tr('telefonul și mănușa trebuie să fie în aceeași rețea'),
          onPressed: _searching ? null : _search,
        ),
        if (_found != null) ...[
          const SizedBox(height: 12),
          if (_found!.isEmpty)
            Text(
              tr('Nicio mănușă nu a răspuns. Verifică dacă mănușa e pornită și pusă pe Wi-Fi. În emulator, scrie adresa de mână.'),
              style: TextStyle(fontSize: 16, color: AppColors.textMuted),
            )
          else
            for (final g in _found!) ...[
              AppCard(
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(g.name, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
                          Text(g.host, style: TextStyle(fontSize: 15, color: AppColors.textMuted)),
                        ],
                      ),
                    ),
                    SizedBox(
                      width: 150,
                      child: GradientButton(
                        label: tr(S.connect),
                        height: 52,
                        onPressed: () => _use(g.host, name: g.name),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
            ],
        ],
        const SizedBox(height: 16),
        if (!connected) ...[
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(Symbols.auto_awesome_rounded, color: AppColors.accentDark, size: 24),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(tr('Conectare în 3 pași simpli'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  tr('1. Pornește mănușa pe baterie și las-o nemișcată 2 secunde.\n2. Asigură-te că telefonul și mănușa sunt pe același Wi-Fi (sau conectează-te la rețeaua „Manusa-XXXX”).\n3. Apasă „Caută mănușa în rețea” sau „Conectează direct”.'),
                  style: TextStyle(fontSize: 15, height: 1.45, color: AppColors.textMuted),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(Symbols.router_rounded, color: AppColors.accentDark, size: 26),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(tr('Conectare directă (fără laptop)'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                tr('Dacă mănușa nu găsește un Wi-Fi salvat, își pornește propria rețea „Manusa-XXXX” (parolă: {0}). Conectează telefonul la ea și apasă mai jos.', [WifiFinder.apPassword]),
                style: TextStyle(fontSize: 15, height: 1.35, color: AppColors.textMuted),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () => _use(WifiFinder.apHost, name: tr('Mănușa (direct)')),
                icon: const Icon(Symbols.wifi_tethering_rounded),
                label: Text(tr('Conectează direct ({0})', [WifiFinder.apHost])),
              ),
            ],
          ),
        ),
        if (connected) ...[const SizedBox(height: 16), const WifiSetupCard()],
        const SizedBox(height: 16),
        SectionLabel(tr('Adresa scrisă de mână')),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _address,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                style: const TextStyle(fontSize: 18),
                decoration: InputDecoration(hintText: tr('ex. 192.168.1.37')),
              ),
            ),
            const SizedBox(width: 10),
            SizedBox(
              width: 120,
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 60)),
                onPressed: () {
                  if (!WifiFinder.isValidHost(_address.text)) {
                    showMessage(tr('Adresa nu e bună. Scrie-o ca în exemplu: 192.168.1.37'));
                    return;
                  }
                  _use(_address.text);
                },
                child: Text(tr('Folosește')),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          tr('Adresa o vezi în monitorul serial al mănușii, pe rândul „Wi-Fi conectat”.'),
          style: TextStyle(fontSize: 15, color: AppColors.textMuted),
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
