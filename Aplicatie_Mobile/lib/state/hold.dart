import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;

extension HoldProvider on WidgetRef {
  /// Un obiect care se închide singur când nu-l mai folosește nimeni (microfon, redare, voce), ținut deschis
  /// cât trăiește ecranul. Cu un simplu `read` s-ar închide imediat, iar ecranul ar rămâne cu el închis.
  T hold<T>(ProviderListenable<T> provider) => listenManual(provider, (_, _) {}).read();
}
