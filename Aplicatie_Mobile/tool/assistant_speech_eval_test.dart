import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrintSynchronously;
import 'package:flutter_test/flutter_test.dart';
import 'package:manusa_app/services/assistant/command_parser.dart';

import '../test/assistant_parser_test.dart' show gist;

/// Câte comenzi nimeresc regulile din aplicație după ce fiecare model de voce le-a transcris.
/// Pornirea e descrisă în `assistant_speech_eval.py`.
void main() {
  const path = String.fromEnvironment('HEARD');

  test('comenzile înțelese, pe modele și condiții', () {
    final rows = (jsonDecode(File(path).readAsStringSync()) as List).cast<Map<String, dynamic>>();
    final score = <String, ({int all, int right, int wrong})>{};
    for (final row in rows) {
      final want = row['want'] as String;
      final got = gist(parseCommand(row['heard'] as String, language: 'ro', medicines: const ['Madopar', 'Rasagilină']));
      // Comanda e bună și dacă o oră sau o doză s-a auzit greșit: acestea se citesc înapoi și se corectează pe ecran.
      final right = want.startsWith('test') ? got == want : got.split(RegExp('[ :]')).first == want.split(' ').first;
      final understood = got != '?';
      final key = '${row['model']} · ${row['condition']}', before = score[key] ?? (all: 0, right: 0, wrong: 0);
      score[key] = (all: before.all + 1, right: before.right + (right ? 1 : 0), wrong: before.wrong + (!right && understood ? 1 : 0));
      if (!right) debugPrintSynchronously('$key: „${row['phrase']}” s-a auzit „${row['heard']}” → $got');
    }
    for (final MapEntry(:key, value: (:all, :right, :wrong)) in score.entries) {
      debugPrintSynchronously('$key: $right din $all (${(100 * right / all).round()} %); altă comandă de $wrong ori');
    }
    expect(score, isNotEmpty);
  }, skip: path.isEmpty ? 'fără --dart-define=HEARD=…' : false);
}
