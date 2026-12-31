import '../../core/glove_source.dart';
import '../../core/strings.dart';
import '../../l10n/messages.dart';

/// Starea mănușii în câteva cuvinte, la fel pe toate ecranele.
String gloveStatusLabel(GloveLink link, {required bool receiving}) => switch (link.issue) {
  GloveIssue.bluetoothOff => tr('Bluetooth oprit'),
  GloveIssue.noPermission => tr('Fără acces la Bluetooth'),
  GloveIssue.locationOff => tr('Localizare oprită'),
  GloveIssue.waitingForPairing => tr('Acceptă asocierea'),
  GloveIssue.pairingFailed => tr('Asociere nereușită'),
  GloveIssue.notFound => tr('Mănușa nu răspunde'),
  GloveIssue.unsupported => tr('Fără Bluetooth'),
  null => switch (link.connection) {
    GloveConnection.connected => receiving ? tr('Conectată') : tr(S.noData),
    GloveConnection.connecting => tr(S.gloveConnecting),
    GloveConnection.disconnected => tr('Neconectată'),
  },
};
