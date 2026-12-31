/// O observație din date: propoziția și, când are ce arăta, cele două medii pe care le compară.
class Insight {
  const Insight(this.text, {this.reference, this.value});

  final String text;

  /// Cu ce se compară (numele și media).
  final (String, double)? reference;

  /// Cifra despre care vorbește propoziția.
  final (String, double)? value;
}
