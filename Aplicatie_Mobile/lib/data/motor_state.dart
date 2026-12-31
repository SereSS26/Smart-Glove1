import '../l10n/messages.dart';

/// Starea motorie raportată rapid de pacient (corelată cu efectul medicației în Parkinson).
enum MotorStateKind {
  on('on', 'Bine (ON)', 'Bine', 'ON'),
  off('off', 'Rigid / Tremor (OFF)', 'Rigid', 'OFF'),
  dyskinesia('dyskinesia', 'Mișcări involuntare', 'Mișcări', '');

  const MotorStateKind(this.id, this._label, this._shortLabel, this.tag);
  final String id;
  final String _label;
  final String _shortLabel;
  final String tag;

  String get label => tr(_label);
  String get shortLabel => tr(_shortLabel);

  static MotorStateKind? byId(String id) {
    for (final k in values) {
      if (k.id == id) return k;
    }
    return null;
  }
}

class MotorStateEntry {
  const MotorStateEntry({required this.at, required this.kind});

  final DateTime at;
  final MotorStateKind kind;

  static MotorStateEntry? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final ms = raw['at'];
    final id = raw['kind'];
    if (ms is! int || id is! String) return null;
    final kind = MotorStateKind.byId(id);
    if (kind == null) return null;
    return MotorStateEntry(at: DateTime.fromMillisecondsSinceEpoch(ms), kind: kind);
  }
}

class MotorStateSummary {
  const MotorStateSummary({required this.onCount, required this.offCount, required this.dyskinesiaCount, this.latest});

  final int onCount;
  final int offCount;
  final int dyskinesiaCount;
  final MotorStateEntry? latest;

  int get total => onCount + offCount + dyskinesiaCount;
  bool get isEmpty => total == 0;

  factory MotorStateSummary.of(List<MotorStateEntry> entries, {DateTime? from, DateTime? to}) {
    var on = 0, off = 0, dysk = 0;
    MotorStateEntry? latest;
    for (final e in entries) {
      if (from != null && e.at.isBefore(from)) continue;
      if (to != null && !e.at.isBefore(to)) continue;
      latest ??= e;
      switch (e.kind) {
        case MotorStateKind.on:
          on++;
        case MotorStateKind.off:
          off++;
        case MotorStateKind.dyskinesia:
          dysk++;
      }
    }
    return MotorStateSummary(onCount: on, offCount: off, dyskinesiaCount: dysk, latest: latest);
  }
}
