/// O întrebare notată de pacient pentru următoarea consultație.
class DoctorQuestion {
  const DoctorQuestion({this.id, required this.text, required this.createdAt, this.answeredAt});

  final int? id;
  final String text;
  final DateTime createdAt;

  /// Când a bifat omul că a vorbit cu medicul despre ea.
  final DateTime? answeredAt;

  bool get answered => answeredAt != null;

  DoctorQuestion copyWith({int? id, String? text}) =>
      DoctorQuestion(id: id ?? this.id, text: text ?? this.text, createdAt: createdAt, answeredAt: answeredAt);

  DoctorQuestion answer(DateTime? at) => DoctorQuestion(id: id, text: text, createdAt: createdAt, answeredAt: at);

  Map<String, Object?> toRow() => {
    'text': text,
    'created_at': createdAt.millisecondsSinceEpoch,
    'answered_at': answeredAt?.millisecondsSinceEpoch,
  };

  static DoctorQuestion fromRow(Map<String, Object?> r) => DoctorQuestion(
    id: r['id']! as int,
    text: r['text']! as String,
    createdAt: DateTime.fromMillisecondsSinceEpoch(r['created_at']! as int),
    answeredAt: switch (r['answered_at']) {
      final int at => DateTime.fromMillisecondsSinceEpoch(at),
      _ => null,
    },
  );
}
