import '../l10n/messages.dart';

/// Ce a răspuns omul după un impact semnalat de mănușă.
enum SafetyOutcome {
  ok('ok', 'a răspuns că e bine'),
  help('help', 'a cerut ajutor'),
  noAnswer('no_answer', 'nu a răspuns');

  const SafetyOutcome(this.id, this._label);

  final String id;
  final String _label;
  String get label => tr(_label);

  static SafetyOutcome byId(Object? id) => values.firstWhere((o) => o.id == id, orElse: () => noAnswer);
}

class SafetyEvent {
  const SafetyEvent({required this.at, required this.outcome});

  final DateTime at;
  final SafetyOutcome outcome;
}
