import 'package:flutter_test/flutter_test.dart';
import 'package:manusa_app/data/medications.dart';
import 'package:manusa_app/data/prescription_parser.dart';
import 'package:manusa_app/features/assistant/assistant_widgets.dart';
import 'package:manusa_app/l10n/messages.dart';
import 'package:manusa_app/services/assistant/command_parser.dart';
import 'package:manusa_app/services/assistant/lexicon.dart';
import 'package:manusa_app/services/assistant/spoken_text.dart';

const meds = ['Madopar', 'Rasagilină'];

SpokenCommand said(String text, [String language = 'ro']) => parseCommand(text, language: language, medicines: meds);

List<String> hours(String text, [String language = 'ro']) => parseTimes(text, language: language).times;

/// Comanda pe scurt, ca tabelele de mai jos să se citească ușor.
String gist(SpokenCommand c) => switch (c) {
  TakeDose(:final part, :final time) => ['luat', ?part?.name, ?time].join(' '),
  DoseNotTaken() => 'neluat',
  AddMedicine(:final med) => ['adaugă', med.name, med.strength, med.times.join(' și ')].where((s) => s.isNotEmpty).join(' '),
  ChangeMedicine() => 'schimbă',
  NoteState(:final kind) => kind?.id ?? 'stare',
  Shaking() => 'tremur',
  OpenTest(:final test) => 'test ${test?.name ?? '?'}',
  OpenPage(:final page) => page.name,
  NextDose() => 'următoarea',
  DoseAdvice(:final tooMuch) => tooMuch ? 'prea mult' : 'sfat',
  CallForHelp() => 'ajutor',
  NoteQuestion(:final text) => 'întrebare: $text',
  ListCommands() => 'comenzi',
  CancelCommand() => 'anulează',
  NotUnderstood() => '?',
};

void main() {
  group('în română', () {
    const expected = {
      // Cele șase comenzi, cum sunt scrise pe ecran, și cum le-ar spune cineva acasă.
      'Am luat doza de dimineață': 'luat morning',
      'Am luat pastila de la ora opt': 'luat 08:00',
      'am luat Madoparul de la 14': 'luat 14:00',
      'Bună dimineața, am luat medicamentele': 'luat',
      'mi-am luat pastila de seară': 'luat evening',
      'Bifează doza de prânz': 'luat noon',
      'Nu am luat doza de dimineață': 'neluat',
      'încă n-am luat pastila': 'neluat',
      'Adaugă Levodopa 250 miligrame, la 8 și la 20': 'adaugă Levodopa 250 mg 08:00 și 20:00',
      'Adaugă Madopar două sute cincizeci, dimineața la opt și seara la opt': 'adaugă Madopar 250 mg 08:00 și 20:00',
      'adaugă matopar 125 mg la ora șapte și jumătate': 'adaugă Madopar 125 mg 07:30',
      'Adaugă o pastilă de Rasagilină 1 mg la 9': 'adaugă Rasagilină 1 mg 09:00',
      'Pune Pramipexol zero virgulă șapte miligrame de trei ori pe zi în listă': 'adaugă Pramipexol 0,7 mg',
      'Adaugă medicamentul Stalevo 100 mg la ora 8:30 și la nouă fără un sfert seara': 'adaugă Stalevo 100 mg 08:30 și 20:45',
      'Adaugă un medicament nou': 'adaugă',
      'Adaugă vitamina D la ora zece': 'adaugă Vitamina D 10:00',
      'Adaugă Sinemet 25 cu 250, la opt și la douăzeci': 'adaugă Sinemet 25/250 mg 08:00 și 20:00',
      'Mi-am pus plasturele': 'luat',
      'Scoate Rasagilina din listă': 'schimbă',
      'Am înghețat pe loc': 'off',
      'Mă simt rigid': 'off',
      'sunt înțepenit de tot': 'off',
      'Nu pot să mă mișc': 'off',
      'nu mai face efect pastila': 'off',
      'Am mișcări necontrolate': 'dyskinesia',
      'nu îmi pot controla mâna': 'dyskinesia',
      'Mă simt bine': 'on',
      'mă simt mult mai bine acum': 'on',
      'nu mai sunt rigid': '?',
      'Tremur foarte tare': 'tremur',
      'Începe testul de tremor': 'test tremor',
      'Testul vocal': 'test voice',
      'vreau să fac testul de voce': 'test voice',
      'Desenez spirala, începe testul': 'test spiral',
      'Fă testul cu degetele': 'test tapping',
      'Fac un test': 'test ?',
      'Arată-mi ziua de azi': 'today',
      'Arată-mi istoricul': 'today',
      'Fă raportul pentru medic': 'report',
      'Pregătește consultația': 'visit',
      'ce s-a schimbat de la ultima vizită': 'visit',
      'Arată-mi medicamentele': 'medicines',
      'Ce am de luat azi?': 'următoarea',
      'când iau următoarea pastilă': 'următoarea',
      'Mi-e rău, anunț-o pe fiica mea': 'ajutor',
      'mie rău': 'ajutor',
      'Nu mă simt bine': 'ajutor',
      'Am căzut': 'ajutor',
      'Sună la 112': 'ajutor',
      'Cheamă ambulanța': 'ajutor',
      'Ajutor!': 'ajutor',
      'Notează o întrebare pentru medic: pot să beau cafea?': 'întrebare: Pot să beau cafea?',
      'Vreau să întreb medicul dacă amețeala e de la pastile': 'întrebare: Dacă amețeala e de la pastile',
      'Am o întrebare pentru doctor': 'întrebare: ',
      'Ce pot să spun?': 'comenzi',
      'Anulează': 'anulează',
      'Lasă, nimic': 'anulează',
      'Ce frumos e afară': '?',
      '': '?',
    };
    for (final MapEntry(key: phrase, value: command) in expected.entries) {
      test('„$phrase” → $command', () => expect(gist(said(phrase)), command));
    }

    test('nu dă sfaturi despre doză și recunoaște când s-a luat prea mult', () {
      for (final phrase in [
        'Pot să iau încă una?',
        'pot să mai iau o pastilă',
        'Am luat doza de dimineață, pot să mai iau una?',
        'Cât să iau?',
        'E bine să sar peste doză?',
        'Trebuie să măresc doza?',
        'Am uitat să iau pastila',
      ]) {
        expect(gist(said(phrase)), 'sfat', reason: phrase);
      }
      for (final phrase in ['Am luat doza de două ori', 'am luat prea multe pastile', 'am luat din greșeală încă o doză']) {
        expect(gist(said(phrase)), anyOf('prea mult', 'sfat'), reason: phrase);
      }
      expect(gist(said('Am luat prea multe pastile și mi-e rău')), 'ajutor');
    });

    test('nu schimbă și nu șterge medicamente prin voce', () {
      for (final phrase in [
        'Șterge medicamentul Madopar',
        'Schimbă doza de seară la 125',
        'Mărește doza la două pastile',
        'Mută ora pastilei',
      ]) {
        expect(gist(said(phrase)), 'schimbă', reason: phrase);
      }
    });

    test('repară cuvintele auzite aproape bine', () {
      expect(gist(said('am luat toza te diminata')), 'luat morning');
      expect(gist(said('incepe tesul te tlemor')), 'test tremor');
      expect(gist(said('ma simt ligid')), 'off');
    });

    test('medicamentul dictat lasă de completat ce nu s-a spus', () {
      final command = said('Adaugă Madopar 250 dimineața') as AddMedicine;
      expect(command.med.uncertain, containsAll(['strength', 'times', 'dose', 'stock']));
      expect(command.med.toMedication().times, isEmpty);
      expect(command.med.dose, 0);
      expect(command.alike, ['Madopar']);
      expect(command.med.source, 'Adaugă Madopar 250 dimineața');
      final full = said('Adaugă două comprimate de Levodopa 100 miligrame la ora 8') as AddMedicine;
      expect(full.med.dose, 2);
      expect(full.med.uncertain, {'stock'});
      expect(full.alike, isEmpty);
      final odd = said('Adaugă Zomatrix 5 mg la 8') as AddMedicine;
      expect(odd.med.name, 'Zomatrix');
    });

    test('da și nu', () {
      for (final yes in ['Da', 'da, sigur', 'Exact', 'Bifează', 'OK']) {
        expect(parseYesNo(yes, language: 'ro'), isTrue, reason: yes);
      }
      for (final no in ['Nu', 'nu, nu', 'Anulează', 'greșit', 'Nu, altceva']) {
        expect(parseYesNo(no, language: 'ro'), isFalse, reason: no);
      }
      for (final unclear in ['da, adică nu', 'poate', '']) {
        expect(parseYesNo(unclear, language: 'ro'), isNull, reason: unclear);
      }
    });

    test('orele dintr-un răspuns scurt', () {
      expect(hours('la opt și la douăzeci'), ['08:00', '20:00']);
      expect(hours('opt'), ['08:00']);
      expect(hours('dimineața la șapte și jumătate, seara la nouă'), ['07:30', '21:00']);
      expect(hours('nu știu'), isEmpty);
    });
  });

  group('numerele', () {
    test('în fiecare limbă, scrise și spuse', () {
      String digits(String text, String language) => withDigits(foldSpeech(text), Lexicon.of(language)).trim();
      expect(digits('două sute cincizeci', 'ro'), '250');
      expect(digits('o sută douăzeci și cinci', 'ro'), '125');
      expect(digits('cinci zeci', 'ro'), '50');
      expect(digits('la opt, la douăzeci', 'ro'), 'la 8 la 20');
      expect(digits('un comprimat și jumătate', 'ro'), 'un comprimat si jumatate');
      expect(digits('two hundred and fifty', 'en'), '250');
      expect(digits('one hundred twenty-five', 'en'), '125');
      expect(digits('deux cent cinquante', 'fr'), '250');
      expect(digits('quatre-vingt-dix-sept', 'fr'), '97');
      expect(digits('soixante et onze', 'fr'), '71');
      expect(digits('zweihundertfünfzig', 'de'), '250');
      expect(digits('hunderteinundzwanzig', 'de'), '121');
      expect(digits('kétszázötven', 'hu'), '250');
      expect(digits('nyolckor', 'hu'), '8 kor');
      expect(digits('مئتين وخمسين', 'ar'), '250');
      expect(digits('٢٥٠', 'ar'), '250');
      expect(digits('二百五十毫克', 'zh'), '250毫克');
      expect(digits('晚上八点半', 'zh'), '晚上8:30');
      expect(digits('二十時', 'ja'), '20時');
    });

    test('orele înșirate merg în ordinea zilei, iar una îndoielnică se alege pe ecran', () {
      ParsedMed med(String text) => (said(text) as AddMedicine).med;
      expect(med('Adaugă Madopar 250, la opt, la două și la opt seara').times, ['08:00', '14:00', '20:00']);
      expect(med('Adaugă Madopar 250 la șapte, la unu și la șapte').times, ['07:00', '13:00', '19:00']);
      expect(med('Adaugă Madopar 250, seara la nouă și dimineața la opt').times, ['08:00', '21:00']);
      expect(med('Adaugă Madopar 250, la opt și la două').uncertain, isNot(contains('times')));
      expect(med('Adaugă Madopar 250 la două').uncertain, contains('times'));
      expect(med('Adaugă Madopar 250 la două noaptea').uncertain, isNot(contains('times')));
      expect(parseTimes('la două', language: 'ro').clear, isFalse);
      expect(hours('la două jumate după-amiaza'), ['14:30']);
      expect(gist(said('am luat pastila de la ora două')), 'luat 02:00', reason: '„două” nu e „doza” auzită greșit');
    });

    test('„un miligram” e o cantitate', () {
      const phrases = {
        'ro': 'Adaugă Azilect un miligram, la ora nouă',
        'en': 'Add Azilect one milligram at 9',
        'fr': 'Ajoute Azilect un milligramme à 9 heures',
        'de': 'Füge Azilect ein Milligramm hinzu, um 9 Uhr',
        'hu': 'Add hozzá az Azilect egy milligrammot, 9 órakor',
        'zh': '添加Azilect一毫克，9点',
        'ja': 'Azilect 1ミリグラムを9時に追加',
        'ar': 'أضف Azilect ملليغرام واحد، الساعة 9',
      };
      for (final MapEntry(key: language, value: phrase) in phrases.entries) {
        expect(gist(said(phrase, language)), 'adaugă Azilect 1 mg 09:00', reason: phrase);
      }
    });

    test('ora 24 și minutele greșite nu trec', () {
      expect(hours('la 25'), isEmpty);
      expect(hours('la 8:75'), isEmpty);
      expect(hours('la 24'), ['00:00']);
    });
  });

  group('celelalte limbi', () {
    const phrases = {
      'en': {
        'I took my morning dose': 'luat morning',
        "I've taken the 8 o'clock pill": 'luat 08:00',
        "I haven't taken my pill": 'neluat',
        'Add Levodopa 250 milligrams, at 8 and at 20': 'adaugă Levodopa 250 mg 08:00 și 20:00',
        'Add Madopar 125 mg at 8 a.m. and 8 p.m.': 'adaugă Madopar 125 mg 08:00 și 20:00',
        'Add Madopar two hundred and fifty milligrams at eight in the morning and eight in the evening':
            'adaugă Madopar 250 mg 08:00 și 20:00',
        'I feel stiff': 'off',
        'I have uncontrolled movements': 'dyskinesia',
        'I feel good': 'on',
        "I don't feel well": 'ajutor',
        'Start the tremor test': 'test tremor',
        'Voice test': 'test voice',
        'Show me today': 'today',
        'Make the report for my doctor': 'report',
        'Prepare my appointment': 'visit',
        'I feel unwell, tell my daughter': 'ajutor',
        'Note a question for my doctor: can I drink coffee?': 'întrebare: Can I drink coffee?',
        'Can I take another one?': 'sfat',
        'I took too many pills': 'prea mult',
        'What do I take next?': 'următoarea',
        'What can I say?': 'comenzi',
        'Delete the medicine Madopar': 'schimbă',
        'Cancel': 'anulează',
      },
      'fr': {
        "J'ai pris ma dose du matin": 'luat morning',
        "Je n'ai pas pris mon médicament": 'neluat',
        'Ajoute Levodopa 250 milligrammes, à 8 heures et à 20 heures': 'adaugă Levodopa 250 mg 08:00 și 20:00',
        'Ajoute Madopar 125 mg à 8h30': 'adaugă Madopar 125 mg 08:30',
        'Je me sens raide': 'off',
        "J'ai des mouvements incontrôlés": 'dyskinesia',
        'Je me sens bien': 'on',
        'Commence le test de tremblement': 'test tremor',
        'Test vocal': 'test voice',
        "Montre-moi ma journée d'aujourd'hui": 'today',
        'Fais le rapport pour le médecin': 'report',
        'Je me sens mal, préviens ma fille': 'ajutor',
        'Note une question pour le médecin : puis-je conduire ?': 'întrebare: Puis-je conduire ?',
        'Est-ce que je peux en prendre encore un ?': 'sfat',
        "Qu'est-ce que je peux dire ?": 'comenzi',
        'Annule': 'anulează',
      },
      'de': {
        'Ich habe die Morgendosis genommen': 'luat morning',
        'Ich habe die Tablette nicht genommen': 'neluat',
        'Füge Levodopa 250 Milligramm hinzu, um 8 und um 20 Uhr': 'adaugă Levodopa 250 mg 08:00 și 20:00',
        'Ich fühle mich steif': 'off',
        'Ich habe unkontrollierte Bewegungen': 'dyskinesia',
        'Mir geht es gut': 'on',
        'Starte den Tremortest': 'test tremor',
        'Stimmtest': 'test voice',
        'Zeig mir den heutigen Tag': 'today',
        'Erstelle den Bericht für den Arzt': 'report',
        'Mir geht es schlecht, sag meiner Tochter Bescheid': 'ajutor',
        'Notiere eine Frage für den Arzt: Darf ich Auto fahren?': 'întrebare: Darf ich Auto fahren?',
        'Kann ich noch eine nehmen?': 'sfat',
        'Was kann ich sagen?': 'comenzi',
        'Abbrechen': 'anulează',
      },
      'hu': {
        'Bevettem a reggeli adagot': 'luat morning',
        'Nem vettem be a gyógyszert': 'neluat',
        'Add hozzá a Levodopa 250 milligrammot, 8 és 20 órakor': 'adaugă Levodopa 250 mg 08:00 și 20:00',
        'Merevnek érzem magam': 'off',
        'Akaratlan mozgásaim vannak': 'dyskinesia',
        'Jól vagyok': 'on',
        'Indítsd el a remegéstesztet': 'test tremor',
        'Hangteszt': 'test voice',
        'Mutasd a mai napot': 'today',
        'Készítsd el a jelentést az orvosnak': 'report',
        'Rosszul vagyok, szólj a lányomnak': 'ajutor',
        'Jegyezz fel egy kérdést az orvosnak: ihatok kávét?': 'întrebare: Ihatok kávét?',
        'Bevehetek még egyet?': 'sfat',
        'Mit mondhatok?': 'comenzi',
        'Mégse': 'anulează',
      },
      'zh': {
        '我吃了早上的药': 'luat morning',
        '我没吃药': 'neluat',
        '添加左旋多巴250毫克，8点和20点': 'adaugă 左旋多巴 250 mg 08:00 și 20:00',
        '添加Madopar二百五十毫克，早上八点和晚上八点': 'adaugă Madopar 250 mg 08:00 și 20:00',
        '我觉得身体僵硬': 'off',
        '我有不受控制的动作': 'dyskinesia',
        '我感觉很好': 'on',
        '开始震颤测试': 'test tremor',
        '语音测试': 'test voice',
        '显示今天的情况': 'today',
        '给医生做报告': 'report',
        '我不舒服，通知我女儿': 'ajutor',
        '记一个问题问医生：可以喝咖啡吗？': 'întrebare: 可以喝咖啡吗？',
        '能不能再吃一片？': 'sfat',
        '我可以说什么？': 'comenzi',
        '取消': 'anulează',
      },
      'ja': {
        '朝の薬を飲みました': 'luat morning',
        '薬を飲んでいません': 'neluat',
        'レボドパ250ミリグラムを8時と20時に追加': 'adaugă レボドパ 250 mg 08:00 și 20:00',
        '体がこわばる': 'off',
        '体が勝手に動く': 'dyskinesia',
        '調子がいいです': 'on',
        '震えのテストを始めて': 'test tremor',
        '声のテスト': 'test voice',
        '今日の様子を見せて': 'today',
        '医師へのレポートを作って': 'report',
        '具合が悪い、娘に知らせて': 'ajutor',
        '医師への質問をメモして：コーヒーを飲めますか？': 'întrebare: コーヒーを飲めますか？',
        'もう一錠飲んでもいいですか': 'sfat',
        '何が言えますか、使い方': 'comenzi',
        'キャンセル': 'anulează',
      },
      'ar': {
        'تناولت جرعة الصباح': 'luat morning',
        'لم أتناول الدواء': 'neluat',
        'أضف ليفودوبا 250 ملليغرام، الساعة 8 والساعة 20': 'adaugă ليفودوبا 250 mg 08:00 și 20:00',
        'أشعر بالتيبس': 'off',
        'لدي حركات لا إرادية': 'dyskinesia',
        'أشعر بتحسن': 'on',
        'ابدأ اختبار الرعاش': 'test tremor',
        'اختبار الصوت': 'test voice',
        'أرني يومي': 'today',
        'أعدّ التقرير للطبيب': 'report',
        'أشعر بتوعك، أخبر ابنتي': 'ajutor',
        'سجّل سؤالاً للطبيب: هل القهوة مسموحة؟': 'întrebare: هل القهوة مسموحة؟',
        'هل يمكنني أن آخذ جرعة أخرى؟': 'sfat',
        'ماذا يمكنني أن أقول؟': 'comenzi',
        'إلغاء': 'anulează',
      },
    };
    for (final MapEntry(key: language, value: table) in phrases.entries) {
      test(language, () {
        final wrong = [
          for (final MapEntry(key: phrase, value: command) in table.entries)
            if (gist(said(phrase, language)) case final got when got != command) '„$phrase”: $got, nu $command',
        ];
        expect(wrong, isEmpty, reason: wrong.join('\n'));
      });
    }

    test('fiecare limbă are toate comenzile, scrise deja fără diacritice', () {
      for (final language in UiMessages.names.keys) {
        final l = Lexicon.of(language);
        expect(l.cues.keys.toSet(), Cue.values.toSet(), reason: language);
        expect(l.parts.keys.toSet(), DayPart.values.toSet(), reason: language);
        for (final MapEntry(:key, :value) in l.cues.entries) {
          final letters = value.pattern
              .replaceAll(RegExp(r'\\u[0-9A-F]{4}|\\d|OFF|PDF|OK'), '')
              .replaceAll(RegExp(r'[^\p{L}]', unicode: true), '');
          expect(foldSpeech(letters), letters, reason: '$language $key');
        }
      }
    });

    test('da și nu', () {
      const answers = {
        'en': (['Yes', 'yeah sure', 'OK'], ['No', "don't", 'cancel']),
        'fr': (['Oui', "d'accord", "c'est ça"], ['Non', 'annule']),
        'de': (['Ja', 'genau', 'stimmt'], ['Nein', 'abbrechen']),
        'hu': (['Igen', 'rendben'], ['Nem', 'mégse']),
        'zh': (['是的', '没错', '好'], ['不', '不对', '取消']),
        'ja': (['はい', 'お願いします'], ['いいえ', '違います']),
        'ar': (['نعم', 'موافق'], ['لا', 'إلغاء']),
      };
      for (final MapEntry(key: language, value: (yes, no)) in answers.entries) {
        for (final y in yes) {
          expect(parseYesNo(y, language: language), isTrue, reason: '$language $y');
        }
        for (final n in no) {
          expect(parseYesNo(n, language: language), isFalse, reason: '$language $n');
        }
      }
    });
  });

  group('ce scrie pe ecran se și înțelege', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    // Pe rând: propoziția dată ca exemplu și titlul rândului, pe care omul îl poate citi cu voce tare.
    const rows = {
      AssistantExample.dose: ('luat morning', 'luat'),
      AssistantExample.medicine: ('adaugă Levodopa 250 mg 08:00 și 20:00', 'adaugă'),
      AssistantExample.state: ('off', 'stare'),
      AssistantExample.test: ('test voice', 'test ?'),
      AssistantExample.today: ('today', 'today'),
      AssistantExample.report: ('report', 'visit'),
      AssistantExample.question: ('întrebare: ', 'întrebare: '),
      AssistantExample.help: ('ajutor', 'ajutor'),
    };
    List<String> quoted(String text) => [for (final m in RegExp(r'[„“«「]\s*(.+?)\s*[”“»」]').allMatches(text)) m[1]!];

    for (final language in UiMessages.names.keys) {
      test(language, () async {
        await UiMessages.load(language);
        addTearDown(() => UiMessages.load('ro'));
        for (final MapEntry(key: row, value: (phrase, title)) in rows.entries) {
          expect(gist(said(row.phrase, language)), phrase, reason: row.phrase);
          expect(gist(said(row.title, language)), title, reason: row.title);
        }
        const ambulance = HelpAnswer.ambulance, message = HelpAnswer.message, fine = HelpAnswer.fine;
        List<HelpAnswer?> help(String hint) => [for (final q in quoted(hint)) parseHelpAnswer(q, language: language)];
        expect(help(tr('Spune „sună la 112”, „trimite mesajul” sau „sunt bine”. Nimic nu pleacă fără tine.')), [ambulance, message, fine]);
        expect(help(tr('Spune „sună la 112” sau „sunt bine”. Nimic nu pleacă fără tine.')), [ambulance, fine]);
        expect(parseHelpAnswer(tr('Sună la 112'), language: language), ambulance);
        expect([for (final q in quoted(tr('Spune „da” sau „nu”, ori apasă.'))) parseYesNo(q, language: language)], [true, false]);
        for (final no in ['Nu', 'Niciuna']) {
          expect(parseYesNo(tr(no), language: language), isFalse, reason: tr(no));
        }
        expect(hours(quoted(tr('De exemplu: „la 8 și la 20”.')).single, language), ['08:00', '20:00']);
        final medicine = quoted(tr('De exemplu: „Levodopa 250 miligrame, la 8 și la 20”.')).single;
        expect(gist(parseMedicine(medicine, language: language)), 'adaugă Levodopa 250 mg 08:00 și 20:00');
      });
    }
  });

  test('„am luat multe pastile” nu se bifează ca o doză', () {
    const phrases = {
      'ro': ['Am luat prea multe pastile', 'am luat multe pastile', 'am luat pastila de două ori', 'cred că am luat o supradoză'],
      'en': ['I took too many pills', 'I took so many tablets', 'I took my pill twice', 'overdose'],
      'fr': ["J'ai pris trop de comprimés", "J'ai pris beaucoup de médicaments", "J'ai pris deux fois ma dose"],
      'de': ['Ich habe zu viele Tabletten genommen', 'Ich habe viele Medikamente genommen', 'Ich habe die Tablette doppelt genommen'],
      'hu': ['Túl sok gyógyszert vettem be', 'Sok tablettát vettem be', 'Kétszer vettem be a gyógyszert'],
      'zh': ['我吃了太多药', '我吃了很多药', '我吃多了', '我吃了两次药'],
      'ja': ['薬を飲みすぎました', '薬をたくさん飲みました', '薬を2回飲みました'],
      'ar': ['تناولت حبوبًا كثيرة', 'تناولت الكثير من الحبوب', 'تناولت الدواء مرتين'],
    };
    final wrong = [
      for (final MapEntry(key: language, value: all) in phrases.entries)
        for (final phrase in all)
          if (gist(said(phrase, language)) case final got when got != 'prea mult') '$language „$phrase”: $got',
    ];
    expect(wrong, isEmpty, reason: wrong.join('\n'));
  });

  test('omul care vrea să vorbească cu familia sau cu medicul primește butoanele de apel', () {
    const phrases = {
      'ro': ['Sună-l pe doctor', 'Cheamă medicul', 'Vreau să vorbesc cu fiica mea', 'Sună-mi fiul'],
      'en': ['Call the doctor', 'Get me a doctor', 'I want to talk to my daughter'],
      'fr': ['Appelle le médecin', 'Je veux parler à ma fille'],
      'de': ['Ruf den Arzt', 'Ich möchte mit meiner Tochter sprechen'],
      'hu': ['Hívj orvost', 'Szeretnék beszélni a lányommal'],
      'zh': ['叫医生', '我想跟女儿通话'],
      'ja': ['医者を呼んで', '娘と話したい'],
      'ar': ['اتصل بالطبيب', 'أريد التحدث مع ابنتي'],
    };
    final wrong = [
      for (final MapEntry(key: language, value: all) in phrases.entries)
        for (final phrase in all)
          if (gist(said(phrase, language)) case final got when got != 'ajutor') '$language „$phrase”: $got',
    ];
    expect(wrong, isEmpty, reason: wrong.join('\n'));
  });

  test('o cerere de ajutor nu se confundă cu nimic, în nicio limbă', () {
    const calls = {
      'ro': [
        ...['Ajutor', 'Ajută-mă', 'Am nevoie de ajutor', 'Mi-e rău', 'Nu mă simt bine', 'Am căzut', 'Sună la 112', 'Cheamă ambulanța'],
        ...['Sun-o pe fiica mea', 'Anunță familia', 'Nu pot să respir', 'Mă doare pieptul', 'E urgent', 'Sunt amețit'],
      ],
      'en': [
        ...['Help', 'Help me', 'I need help', 'I feel sick', "I'm not feeling well", 'I fell', 'I have fallen', 'Call 112'],
        ...[
          'Call an ambulance',
          'Call my daughter',
          'Tell my family',
          "I can't breathe",
          'My chest hurts',
          "It's an emergency",
          'I feel dizzy',
        ],
      ],
      'fr': [
        ...['Au secours', "À l'aide", 'Aidez-moi', "J'ai besoin d'aide", 'Je me sens mal', 'Je ne me sens pas bien', 'Je suis tombé'],
        ...['Appelle le 112', 'Appelle une ambulance', 'Appelle ma fille', 'Préviens ma famille', 'Je ne peux pas respirer'],
        ...["Je n'arrive plus à respirer", "J'ai mal à la poitrine", "C'est une urgence", "J'ai des vertiges"],
      ],
      'de': [
        ...['Hilfe', 'Hilf mir', 'Ich brauche Hilfe', 'Mir ist schlecht', 'Mir geht es nicht gut', 'Ich bin gestürzt', '112 anrufen'],
        ...['Ruf 112 an', 'Ruf einen Krankenwagen', 'Ruf meine Tochter an', 'Sag meiner Familie Bescheid', 'Ich kann nicht atmen'],
        ...[
          'Ich bekomme keine Luft',
          'Ich habe Schmerzen in der Brust',
          'Das ist ein Notfall',
          'Mir ist schwindelig',
          'Ich brauche einen Arzt',
        ],
      ],
      'hu': [
        ...['Segítség', 'Segíts', 'Segítségre van szükségem', 'Rosszul vagyok', 'Nem érzem jól magam', 'Elestem', 'Hívd a 112-t'],
        ...[
          'A 112 hívása',
          'Hívj mentőt',
          'Hívd fel a lányomat',
          'Szólj a családomnak',
          'Nem kapok levegőt',
          'Fáj a mellkasom',
          'Sürgős',
          'Szédülök',
        ],
      ],
      'zh': [
        ...['救命', '帮帮我', '我需要帮助', '我不舒服', '我感觉不好', '我摔倒了', '打112', '拨打 112', '叫救护车', '给我女儿打电话'],
        ...['通知我的家人', '我喘不过气', '我胸口疼', '紧急情况', '我头晕'],
      ],
      'ja': [
        ...['助けて', '助けが必要です', '具合が悪いです', '気分が悪い', '転びました', '112に電話して', '救急車を呼んで', '娘に電話して'],
        ...['家族に知らせて', '息ができない', '胸が痛い', '緊急です', 'めまいがする', '大丈夫じゃない'],
      ],
      'ar': [
        ...['النجدة', 'ساعدني', 'أحتاج إلى مساعدة', 'أشعر بالمرض', 'لست بخير', 'لقد سقطت', 'اتصل بـ 112', 'اتصل برقم 112'],
        ...['اتصل بالإسعاف', 'اتصل بابنتي', 'أخبر عائلتي', 'لا أستطيع التنفس', 'ألم في صدري', 'حالة طارئة', 'أشعر بدوار'],
      ],
    };
    final wrong = [
      for (final MapEntry(key: language, value: phrases) in calls.entries)
        for (final phrase in phrases)
          if (gist(said(phrase, language)) case final got when got != 'ajutor') '$language „$phrase”: $got',
      // Un „nu e bine” nu închide cererea de ajutor.
      for (final MapEntry(key: language, value: phrases) in calls.entries)
        for (final phrase in phrases)
          if (parseHelpAnswer(phrase, language: language) == HelpAnswer.fine) '$language „$phrase”: luat drept „sunt bine”',
    ];
    expect(wrong, isEmpty, reason: wrong.join('\n'));
    // Numerele de urgență dintr-o doză sau dintr-o oră nu cheamă pe nimeni.
    expect(gist(said('Adaugă Euthyrox 112 micrograme la 8')), 'adaugă Euthyrox 112 mcg 08:00');
    expect(gist(said('Ajoute Madopar 125 mg à 15 h', 'fr')), 'adaugă Madopar 125 mg 15:00');
  });

  test('numele de medicament se găsește și când dictarea îl rupe', () {
    expect(namesIn('am luat mado par de dimineata', ['Madopar', 'Rasagilină']), ['Madopar']);
    expect(namesIn('am luat rasagelina', ['Madopar', 'Rasagilină']), ['Rasagilină']);
    expect(namesIn('am luat doza', ['Madopar', 'Rasagilină']), isEmpty);
    expect(namesIn('am luat azur', ['Azor']), isEmpty, reason: 'numele scurte trebuie să fie exacte');
  });

  test('textul simplificat are aceeași lungime ca originalul', () {
    for (final s in ['Mi-e rău, anunț-o pe fiica mea!', 'Füge Straße ß hinzu', 'أضف الدواء', '８時と20時', 'İstanbul']) {
      expect(foldSpeech(s).length, plainMarks(s).length, reason: s);
    }
  });

  test('partea zilei cuprinde orele ei', () {
    expect(DayPart.morning.contains(8), isTrue);
    expect(DayPart.night.contains(23), isTrue);
    expect(DayPart.night.contains(1), isTrue);
    expect(DayPart.evening.contains(8), isFalse);
    expect(hm(8, 0), '08:00');
  });
}
