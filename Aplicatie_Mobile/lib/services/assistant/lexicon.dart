import '../../data/medications.dart';
import 'spoken_text.dart';

/// Ce se poate recunoaște într-o propoziție spusă asistentului.
enum Cue {
  greeting,
  question,
  commands,
  help,
  tooMuch,
  next,
  advice,
  change,
  add,

  /// „De 3 ori pe zi”, „timp de 5 zile”: se citește de pe rețetă, nu intră în numele medicamentului.
  schedule,
  not,
  notTaken,
  take,

  /// „Cum mă simt”, fără să spună cum: starea se întreabă.
  state,
  dyskinesia,
  off,
  on,
  shaking,
  report,
  visit,
  test,
  tremor,
  voice,
  spiral,
  tapping,
  today,
  medicines,
  cancel,
  yes,
  no,

  /// Răspunsurile de la „Ești bine?”.
  ambulance,
  call,
  send,
}

/// Cuvintele unei limbi. Tiparele se scriu ca după [foldSpeech] (litere mici, fără diacritice); „~” ține locul
/// oricărei terminații, iar spațiul acceptă și punctuația dintre cuvinte.
class Lexicon {
  Lexicon._(
    this.code, {
    required Map<Cue, String> cues,
    required Map<DayPart, String> parts,
    required String clock,
    required this.clockWords,
    required String glue,
    required Map<String, String> strength,
    required Map<MedForm, String> forms,
    required String one,
    required String half,
    required String fillers,
    required String vocabulary,
    this._words,
    this.numberAliases = const {},
    this.numberEnding = '',
    this._moreNumbers = const {},
  }) {
    this.cues = {for (final MapEntry(:key, :value) in cues.entries) key: _re(value)};
    this.parts = {for (final MapEntry(:key, :value) in parts.entries) key: _re(value)};
    this.strength = {for (final MapEntry(:key, :value) in strength.entries) key: value.replaceAll('~', _any)};
    this.forms = {for (final MapEntry(:key, :value) in forms.entries) key: value.replaceAll('~', _any)};
    this.clock = RegExp(_plain(clock));
    this.glue = cjk ? glue.split('').toSet() : glue.split(' ').toSet();
    this.one = _plain(one);
    this.half = _plain(half);
    this.fillers = fillers.split(' ').toSet();
    this.vocabulary = vocabulary.split(' ');
  }

  final String code;
  late final Map<Cue, RegExp> cues;
  late final Map<DayPart, RegExp> parts;

  /// Orele, cu grupurile „h”/„m” sau „hh”/„mm”.
  late final RegExp clock;

  /// Felul în care se spune ora în cuvinte: „8 și jumătate” → „8:30”.
  final List<(RegExp, String Function(Match))> clockWords;

  /// Cuvintele care pot sta între oră și partea zilei: „8 in the evening”.
  late final Set<String> glue;

  /// Unitatea scrisă pe cutie → cum se spune.
  late final Map<String, String> strength;
  late final Map<MedForm, String> forms;
  late final String one;
  late final String half;

  /// Cuvinte care nu pot fi nume de medicament.
  late final Set<String> fillers;

  /// Cuvintele comenzilor, pentru când dictarea a greșit o literă-două.
  late final List<String> vocabulary;

  final Iterable<String> Function(int n)? _words;
  final Map<String, String> numberAliases;
  final Map<String, int> _moreNumbers;

  /// Terminația lipită de oră: „nyolckor”.
  final String numberEnding;

  bool get cjk => code == 'zh' || code == 'ja';

  late final Map<String, int> numbers = {
    if (_words != null)
      for (var n = 0; n < 1000; n++)
        for (final phrase in _words(n)) phrase: n,
    ..._moreNumbers,
  };

  String get _any => code == 'ar' ? '[\u0621-\u064A]*' : '[a-z]*';

  String _plain(String pattern) => pattern.replaceAll('~', _any).replaceAllMapped(RegExp(r' (\??)'), (m) => m[1]!.isEmpty ? ' +' : ' *');

  RegExp _re(String pattern) => cjk
      ? RegExp(pattern)
      : code == 'ar'
      ? RegExp('(?<![\u0621-\u064A])[وف]?(?:${_plain(pattern)})(?![\u0621-\u064A])')
      : RegExp('(?<![a-z0-9])(?:${_plain(pattern)})(?![a-z0-9])');

  bool has(Cue cue, String folded) => cues[cue]!.hasMatch(folded);

  static final _built = <String, Lexicon>{};

  static Lexicon of(String language) => _built[language] ??= switch (language) {
    'en' => _en(),
    'fr' => _fr(),
    'de' => _de(),
    'hu' => _hu(),
    'ar' => _ar(),
    'zh' => _zh(),
    'ja' => _ja(),
    _ => _ro(),
  };
}

String _join(String a, String b, [String between = ' ']) => b.isEmpty ? a : '$a$between$b';

// ---------------------------------------------------------------- Română

Lexicon _ro() {
  const units = [
    ...['', 'unu', 'doi', 'trei', 'patru', 'cinci', 'sase', 'sapte', 'opt', 'noua', 'zece', 'unsprezece', 'doisprezece', 'treisprezece'],
    ...['paisprezece', 'cincisprezece', 'saisprezece', 'saptesprezece', 'optsprezece', 'nouasprezece'],
  ];
  const tens = ['', '', 'douazeci', 'treizeci', 'patruzeci', 'cincizeci', 'saizeci', 'saptezeci', 'optzeci', 'nouazeci'];
  String under100(int n) => n < 20 ? units[n] : _join(tens[n ~/ 10], units[n % 10], ' si ');
  Iterable<String> words(int n) sync* {
    final h = n ~/ 100;
    final phrase = n == 0 ? 'zero' : _join(h == 0 ? '' : (h == 1 ? 'o suta' : '${units[h]} sute'), under100(n % 100)).trim();
    yield phrase;
    if (phrase.contains('zeci')) yield phrase.replaceAll('zeci', ' zeci').replaceFirst('doua zeci', 'doi zeci');
  }

  const family = 'fiic~|fiul~|fata|fetei|baiat~|soti~|sotul~|mama|mamei|tata|tatei|famili~|contact~|cineva|vecin~|nepo~';
  const doctor = 'medic~|doctor~|doamna doctor|neurolog~';
  return Lexicon._(
    'ro',
    words: words,
    numberAliases: const {
      ...{'doua': 'doi', 'una': 'unu', 'un': 'un', 'douasprezece': 'doisprezece', 'patrusprezece': 'paisprezece'},
      ...{'cinsprezece': 'cincisprezece', 'sasesprezece': 'saisprezece', 'sasezeci': 'saizeci', 'unspe': 'unsprezece'},
      ...{'doispe': 'doisprezece', 'douaspe': 'doisprezece', 'treispe': 'treisprezece', 'paispe': 'paisprezece'},
      ...{'cinspe': 'cincisprezece', 'saispe': 'saisprezece', 'saptespe': 'saptesprezece', 'optispe': 'optsprezece'},
      ...{'optspe': 'optsprezece', 'nouaspe': 'nouasprezece'},
    },
    moreNumbers: const {'suta': 100, 'o mie': 1000},
    cues: const {
      Cue.greeting: 'buna (?:dimineata|ziua|seara)|noapte buna|salut~|te rog(?: frumos)?|va rog(?: frumos)?|multumesc',
      Cue.question:
          '(?:noteaza|notez|scrie|trece|adauga|salveaza|tine minte|am|vreau sa notez)(?: mi)?(?: si)?(?: o| aceasta| urmatoarea| inca o)? '
          'intrebar~(?: noua)?(?: pentru| catre| la)?(?: (?:$doctor))?|'
          '(?:(?:vreau|trebuie|as vrea|aminteste mi|adu mi aminte|sa nu uit) sa |sa )(?:il |o |l )?intreb(?: pe| pe doamna)? (?:$doctor)|'
          'intreab~(?: pe)? (?:$doctor)|(?:o |inca o )?intrebare(?: noua)? pentru (?:$doctor)',
      Cue.commands:
          'ce (?:pot|poti|stii|as putea)(?: sa)?(?: iti| ti)? (?:spun|spui|zic|cer|ceri|fac|faci|face|intreb)|ce comenzi|ce comanda|'
          'cum (?:te folosesc|functionezi|vorbesc cu tine)',
      Cue.help:
          'mi ?e (?:foarte |tare |cam |asa )?rau|imi (?:e|este) (?:foarte |tare )?rau|ma simt (?:foarte |tare |cam |asa )?(?:rau|prost|groaznic|ingrozitor)|'
          'nu (?:ma simt|mi ?e|imi e|sunt)(?: prea| deloc)? bine|ajut(?:or|a ma|ati ma)|am cazut|m am (?:lovit|prabusit)|'
          '(?:cheama|chemati|sun|suna|sunati|telefoneaza)(?: la| pe| o| il| i| l| ii| mi| te rog| repede)* (?:ambulanta|salvarea|urgent~|112|1 1 2|ajutor|$family|$doctor)|vorb~ cu (?:$family)|'
          '(?:anunt~|spune~|trimite~)(?: i| o| l| le| pe| ii| il| la| un| mesaj)* (?:$family)|'
          '(?:durere|dureri) in piept|ma doare(?: tare| rau)?(?: in)? pieptul?|nu(?: mai)? pot(?: sa)? respir~|urgent~|lesin~|ametit~|ametesc',
      Cue.tooMuch:
          '(?:am|mi am) (?:luat|inghitit|baut)(?: [a-z0-9]+){0,3} (?:prea mult~|de (?:doua|2|trei|3) ori|din greseala|in plus|dublu~|dubla)|'
          'mult~ (?:pastil~|medicament~|comprimat~|tablet~|doz~)|supradoz~|doza dubla',
      Cue.next:
          'ce (?:medicament~ |pastil~ |doz~ )?(?:mai )?(?:am de luat|urmeaza|iau|trebuie sa(?: mai)? iau|am (?:acum|azi|astazi|diseara))|'
          'urmator~ (?:doz~|pastil~|medicament~)|(?:cand|la ce ora)(?: [a-z]+){0,4} (?:iau|luat|doza|pastil~|medicament~)',
      Cue.advice:
          '(?:pot|as putea|am voie|e voie|e bine|este bine|ar trebui|trebuie|e ok|e in regula|n ar trebui)(?: oare)?(?: sa)?(?: mai| nu mai)? '
          '(?:iau|luam|beau|inghit|sar|opresc|intrerup|renunt|dublez|maresc|cresc|scad|reduc|schimb|amestec|combin)|'
          'inca (?:una|un comprimat|o (?:pastila|doza|tableta|data))|(?:mai|sa mai) iau (?:una|un|o|inca)|'
          '(?:cat|cate|cata|ce doza)(?: [a-z]+){0,3} (?:iau|beau)|sa (?:maresc|cresc|scad|reduc|dublez|sar|opresc)(?: [a-z]+)? ?(?:doz~|pastil~|medicament~)?|'
          'am uitat|am sarit(?: o| peste)? (?:doz~|pastil~)|ce fac daca',
      Cue.change:
          '(?:sterge~|scoate~|elimina~|opreste~|schimba~|modifica~|muta~|mareste~|creste~|scade~|reduce~|redu|dubleaza~|inlocui~)(?: [a-z0-9]+){0,3} '
          '(?:medicament~|pastil~|doz~|ora|orele|reteta|tratament~|din lista)',
      Cue.add:
          'adaug~|introdu~|(?:pune|trece)~(?=.* (?:in lista|la medicamente|la remindere))|medicament nou|pastila noua|'
          'mi (?:a|au) (?:prescris|dat) (?:medic~|doctor~|un medicament|o pastila)',
      Cue.schedule: r'(?:de )?(?:o data|\d+ (?:ori|data))(?: pe zi| in zi| la zi| zilnic)?|zilnic|(?:in fiecare|pe|la) zi|(?:la|din)(?: fiecare)? \d+(?: in \d+)? ore|(?:timp de|pentru) \d+ (?:de )?(?:zile|saptamani|luni)',
      Cue.not: 'nu|n|nici|niciun~|inca nu',
      Cue.notTaken: '(?:nu|n)(?: mi| l| le| o| mai)*(?: am)?(?: mai| inca| si)* (?:luat|inghitit|baut)~',
      Cue.take:
          '(?:am|mi am|le am|l am|tocmai am|deja am)(?: si| deja| tocmai)? (?:luat|inghitit|baut)~|luat~ (?:doza|pastil~|medicament~|tableta)|'
          'am (?:facut|pus|aplicat|lipit) (?:injecti~|plasture~)|bifeaz~|bifat~|bifez|marcheaz~|noteaz~ (?:doza|pastil~|medicament~)|doza (?:e |este |a fost )?luata',
      Cue.state: 'cum (?:ma simt|imi (?:e|este)|sunt)|starea(?: mea)?',
      Cue.dyskinesia:
          'necontrola~|involuntar~|di[sc]~kine~|dis?chine~|fara sa vreau|(?:se misca|mi se misca)(?: [a-z]+)? singur~|'
          'nu (?:imi |mi |le |ma )?(?:mai )?pot (?:sa )?controle?~|miscari (?:ciudate|multe|in plus|bruste)',
      Cue.off:
          'rigid~|intepen~|teapan~|tapan~|blocat~|blocaj~|incordat~|incremenit~|inghetat~|(?:stare~ |perioad~ |sunt |in )?off|'
          '(?:nu|n)(?: [a-z]+){0,2} (?:pot|putut)(?: sa)?(?: ma| m)? ?(?:misc~|ridic~|merg|mers|deschid)|ma misc (?:greu|incet|cu greu|foarte greu)|'
          '(?:a|s a)(?: mi)? (?:trecut|dus|terminat) efectul|(?:nu|n)(?: [a-z]+){0,2} (?:face|facut|are) (?:niciun )?efect',
      Cue.on:
          'ma simt(?: foarte| mult| mai| destul de| ok)* (?:bine|ok|grozav|excelent)|sunt (?:foarte )?(?:bine|ok)|mi ?e(?: foarte| mult| mai)* bine|'
          '(?:stare~ |perioad~ |sunt |in )on|ma misc (?:bine|usor|normal)|m am dezmortit|(?:a facut|face|si a facut) efect',
      Cue.shaking: 'tremu?r~|tremor~',
      Cue.report: 'raport~|pdf|rezumat~|document~',
      Cue.visit:
          'consultati~|consult|vizit~|programare~|ce s a schimbat|(?:merg|ma duc|am fost|pregat~|ce ii spun|ce ii arat|ce sa ii spun)(?: [a-z]+){0,3} (?:$doctor)|'
          '(?:pagina|foaia|fisa|intrebarile)(?: mea| mele)?(?: pentru| la)? (?:$doctor)',
      Cue.test: 'test~|incep~|porn~|masoar~|masur~|fac|facem|fa|faca|deschide~|verific~|evalu~|vreau|hai',
      Cue.tremor: 'trem~',
      Cue.voice: 'voc~|vorb~',
      Cue.spiral: 'spiral~|desen~',
      Cue.tapping: 'tap~|tep~|atinger~|deget~',
      Cue.today: 'azi|astazi|istoric~|ziua|grafic~|evoluti~|saptaman~|masurator~|cum (?:am fost|stau|a fost)',
      Cue.medicines: 'medicament~|pastil~|reminder~|tratament~|program~|reteta',
      Cue.cancel: 'anulea~|renunt~|lasa|las|stop|opreste~|gata|inchide~|nimic|inapoi',
      Cue.yes: 'da|sigur|corect|exact|ok|okay|bine|asa e|asa este|confirm~|bifeaz~|trimite~|desigur|perfect|e bun~|toate|amandoua',
      Cue.no: 'nu|nici~|gresit~|anulea~|renunt~|lasa|stop|altceva|alta|altul',
      Cue.ambulance: '112|1 1 2|ambulant~|salvar~|urgent~',
      Cue.call: 'sun|suna~|sunati|telefon~|apel~|cheam~',
      Cue.send: 'trimi~|mesaj~|anunt~|scrie~|spune~',
    },
    parts: const {
      DayPart.morning: 'dimineat~|dimineti~|matinal~|micul dejun',
      DayPart.noon: 'pranz~|amiaz~|amiez~|dupa amiaz~',
      DayPart.evening: 'seara|serii|seri|diseara|cina',
      DayPart.night: 'noapte~|noptii|culcare~|inainte de somn',
    },
    clock:
        r'(?:(?<![a-z])(?:la|ora|orele|si) (?<h>\d{1,2})(?::(?<m>\d\d))?|(?<![\d:.,])(?<hh>\d{1,2})(?::(?<mm>\d\d)|(?= (?:dimineata|seara|noaptea|la pranz))))'
        r'(?![\d:.,]| ?(?:mg|mili|g(?![a-z])|gram|mcg|micro|ml|ui|compri|pastil|tablet|capsul|pic|plic|bucat|ori(?![a-z])|zile|saptam|luni|in \d|ore(?![a-z])))',
    clockWords: [
      (RegExp(r'(\d{1,2}) (?:si jumatate|si jumate|jumate)(?! (?:de )?(?:compri|pastil|tablet))'), (m) => '${m[1]}:30'),
      (RegExp(r'(\d{1,2}) si un? sfert'), (m) => '${m[1]}:15'),
      (RegExp(r'(\d{1,2}) fara un? sfert'), (m) => clockBefore(m[1]!, 15)),
      (RegExp(r'(\d+) si jumatate'), (m) => '${m[1]},5'),
      (RegExp(r'(\d+) (?:virgula|punct) (\d+)'), (m) => '${m[1]},${m[2]}'),
    ],
    glue: 'la ora orele pe de din doza',
    strength: const {'mg': 'mg|mili ?gram~', 'mcg': 'mcg|micro ?gram~', 'g': 'g|gr|gram~', 'UI': 'ui|unitati'},
    forms: const {
      MedForm.tablet: 'comprimat~|pastil~|tablet~|drajeu~|cp',
      MedForm.capsule: 'capsul~',
      MedForm.drops: 'picatur~',
      MedForm.sachet: 'plic~',
      MedForm.ml: 'ml|mili ?litr~',
    },
    one: 'o|un|una|cate o|cate un',
    half: 'o jumatate(?: de)?|jumatate(?: de)?',
    fillers:
        'de la si cu pe in din un o una te rog as vrea vreau sa am medicament medicamentul medicamente pastila pastile pastilele comprimat '
        'comprimate tableta lista mea nou noua ora orele doza cate fiecare zi zilnic care se numeste numit iau trebuie imi mi medicul doctorul '
        'doctorita a au prescris dat pentru timp zile dupa inainte masa mese atat inca si reminder remindere pune trece adauga adaug adaugi '
        'introdu miligrame mg data ori apoi iar acum bine e este pana luat luata inghitit baut tocmai deja bifeaza bifez marcheaza meu mele ei el lor toate amandoua altul alta aceasta asta acum azi astazi prima ultima',
    vocabulary:
        'luat doza pastila medicamentul dimineata pranz seara noapte adauga miligrame levodopa madopar rigid intepenit miscari necontrolate '
        'involuntare tremor tremur testul incepe porneste vocal voce spirala degete arata astazi istoric raportul medic doctor consultatie '
        'anunta fiica fiul sotia ajutor ambulanta bifeaza anuleaza intrebare noteaza simt',
  );
}

// ---------------------------------------------------------------- English

Lexicon _en() {
  const units = [
    ...['', 'one', 'two', 'three', 'four', 'five', 'six', 'seven', 'eight', 'nine', 'ten', 'eleven', 'twelve', 'thirteen', 'fourteen'],
    ...['fifteen', 'sixteen', 'seventeen', 'eighteen', 'nineteen'],
  ];
  const tens = ['', '', 'twenty', 'thirty', 'forty', 'fifty', 'sixty', 'seventy', 'eighty', 'ninety'];
  String under100(int n) => n < 20 ? units[n] : _join(tens[n ~/ 10], units[n % 10]);
  Iterable<String> words(int n) sync* {
    if (n == 0) {
      yield 'zero';
    } else if (n < 100) {
      yield under100(n);
    } else {
      for (final h in [units[n ~/ 100], if (n < 200) 'a']) {
        yield _join('$h hundred', under100(n % 100));
        if (n % 100 > 0) yield '$h hundred and ${under100(n % 100)}';
      }
    }
  }

  const family = 'daughter|son|wife|husband|partner|mother|mom|mum|father|dad|sister|brother|family|contact|someone|somebody|neighbo~';
  const doctor = 'doctor|neurologist|physician|gp';
  return Lexicon._(
    'en',
    words: words,
    moreNumbers: const {'two fifty': 250, 'one twenty five': 125, 'one thousand': 1000, 'a thousand': 1000},
    cues: const {
      Cue.greeting: 'good (?:morning|afternoon|evening|night)|hello|please|thank you|thanks',
      Cue.question:
          '(?:(?:note|write|save|add|remember|record|put)(?: down)?|i have|i ve got)(?: a| the| this| my| another)? question(?: for| to ask)?(?: my| the)?(?: (?:$doctor))?|'
          '(?:(?:i (?:want|need|have)|i d like|remind me|remember|don t forget) to |i ll |to )?ask (?:my |the )?(?:$doctor)|(?:a |another )?question for (?:my |the )?(?:$doctor)',
      Cue.commands: 'what (?:can|could|should|do) (?:i|you) (?:say|ask|do|tell)(?: you)?|what are the commands|how do (?:i use|you work)',
      Cue.help:
          'help|i (?:feel|am feeling|m feeling)(?: very| really| so| quite)? (?:sick|unwell|ill|bad|awful|terrible|faint|dizzy)|'
          'i (?:m|am) not (?:feeling )?(?:very |so )?(?:well|good|ok|okay|alright|all right)|i don t feel (?:very |so |too )?(?:well|good|right)|'
          'i (?:ve |have )?(?:fell|fallen|had a fall)|(?:call|phone|ring|get)(?: me)?(?: an?| the| my| for)* (?:ambulance|911|112|999|emergency~|help|$family|$doctor)|'
          '(?:talk|speak) (?:to|with)(?: my| the)* (?:$family)|'
          '(?:tell|let|text|notify|alert|warn|message)(?: my| the)* (?:$family)|emergency|chest pain~|my chest hurts|(?:can t|cannot|can not) breathe',
      Cue.tooMuch: 'i (?:ve |have )?(?:took|taken|had)(?: [a-z0-9]+){0,4} (?:too many|too much|twice|by mistake|double|extra)|many (?:pills|tablets|doses|medicines)|overdos~|double dose',
      Cue.next:
          '(?:what|which)(?: [a-z]+){0,3} (?:do i|should i|have i got to|must i) take(?: now| next| today| tonight)?|(?:when|what time)(?: [a-z]+){0,5} (?:dose|pill|tablet|medicine|medication|take)|'
          '(?:what s|whats|what is)(?: my)? next(?: dose| pill| medicine| medication)?|next (?:dose|pill|tablet|medicine|medication)',
      Cue.advice:
          '(?:can|could|may|should|shall|do) i(?: also| now| just)? (?:take|have|skip|stop|double|increase|reduce|lower|raise|change|split|mix)|'
          'is it (?:ok|okay|safe|fine|all right) (?:to|if i) (?:take|skip|stop|mix|have|drink|eat)~|another (?:one|pill|dose|tablet)|one more|'
          '(?:increase|reduce|lower|raise|double) (?:my|the) dose|how (?:much|many)(?: [a-z]+){0,3} (?:should|can|do) i|'
          'i (?:ve )?(?:forgot|forgotten|missed|skipped)|what (?:do i do |happens )?if i',
      Cue.change: '(?:delete|remove|change|edit|move|replace|stop|increase|reduce|double)(?: [a-z0-9]+){0,3} (?:medicine|medication|pill~|tablet~|dose|time~|prescription|treatment|from (?:my |the )?list)',
      Cue.add:
          'add|new (?:medicine|medication|drug|pill|tablet)|put(?=.* (?:list|medicines|reminders))|(?:my |the )?(?:$doctor) (?:prescribed|gave)',
      Cue.schedule: r'(?:once|twice|\d+ times?)(?: a day| per day| daily)?|daily|every (?:day|morning|evening|night)|(?:a|per) day|every \d+ hours|for \d+ (?:days|weeks|months)',
      Cue.not: 'not|no|never|didn t|haven t|hasn t|don t|isn t|won t|t',
      Cue.notTaken: '(?:haven t|didn t|did not|have not|not|never)(?: [a-z]+){0,2} (?:take|taken|took|had)',
      Cue.take:
          'i (?:ve |have |just |already |did |also )*(?:took|taken|take|had|swallowed)|(?:took|taken) (?:my|the)|(?:mark|tick|check|log)(?: off)?(?: [a-z0-9]+){0,4} '
          '(?:dose|pill~|tablet~|medicine|medication|taken|done)|(?:dose|pill|medicine|medication)(?: is| was)? taken',
      Cue.state: 'how i (?:feel|m feeling|am feeling|am)|my (?:state|condition)',
      Cue.dyskinesia: 'involuntar~|uncontroll~|(?:can t|cannot|can not) control|dys?kin~|dis?kin~|twitch~|writh~|jerk~|(?:mov~|moving)(?: [a-z]+)? (?:by (?:it|them)sel~|on (?:its|their) own)',
      Cue.off:
          'stiff~|rigid~|frozen|freez~|stuck|(?:i m |feel~ |state |am |in )off|off state|(?:can t|cannot|can not|hard to|difficult to|trouble) (?:move|walk|moving|walking|get up)|'
          'moving slowly|(?:wear~|worn|wore) off|(?:medicine|medication|pill~|dose)(?: [a-z]+){0,2} (?:not|isn t|stopped) working',
      Cue.on:
          'i (?:feel|m feeling|am feeling|am|m)(?: very| really| quite| pretty| much| doing)* (?:good|well|fine|great|ok|okay|better)|(?:i m |state |am |in )on|on state|'
          'moving (?:well|easily|freely|normally)|(?:medicine|medication|pill~)(?: is| s)? working',
      Cue.shaking: 'shak~|trembl~|tremor~',
      Cue.report: 'report~|pdf|summary',
      Cue.visit:
          'consultation|appointment|(?:$doctor)(?: s)? (?:visit|page)|visit(?: to| with)?(?: my| the)?(?: (?:$doctor))?|what (?:has |s )?changed|'
          '(?:prepare|get ready|see|seeing|going)(?: [a-z]+){0,3} (?:$doctor)|(?:questions|page) for (?:my |the )?(?:$doctor)',
      Cue.test: 'test~|start~|begin~|measur~|check~|record~|do|run|open|assess~',
      Cue.tremor: 'tremor~|shak~|trembl~',
      Cue.voice: 'voice|vocal|speech|speak~',
      Cue.spiral: 'spiral~|draw~',
      Cue.tapping: 'tap~|finger~',
      Cue.today: 'today|histor~|my day|chart|graph|progress|(?:this|my|last) week|how (?:was|am|did) i|measurements',
      Cue.medicines: 'medicine~|medication~|pill~|tablet~|reminder~|treatment|schedule|prescription',
      Cue.cancel: 'cancel~|never ?mind|stop|quit|close|nothing|go back|forget it',
      Cue.yes: 'yes|yeah|yep|yup|sure|correct|right|ok|okay|confirm~|do it|tick~|send~|exactly|go ahead|all|both|of course',
      Cue.no: 'no|nope|none|neither|not|don t|cancel~|wrong|stop|never ?mind|another|something else',
      Cue.ambulance: '112|911|999|ambulance|emergency~',
      Cue.call: 'call~|phone|ring',
      Cue.send: 'send~|message|text|tell|notify|let',
    },
    parts: const {
      DayPart.morning: r'morning|breakfast|(?<=\d ?)a m|(?<=\d ?)am',
      DayPart.noon: 'noon|midday|lunch~|afternoon',
      DayPart.evening: r'evening|dinner|supper|tonight|(?<=\d ?)p m|(?<=\d ?)pm',
      DayPart.night: 'night|bedtime|before bed|before sleep~',
    },
    clock:
        r'(?:(?<![a-z])(?:at|and|around|about) (?<h>\d{1,2})(?:[: ](?<m>[0-5]\d))?|(?<![\d:.,])(?<hh>\d{1,2})(?::(?<mm>\d\d)|(?= (?:o clock|a ?m|p ?m|in the (?:morning|evening|afternoon)|at night)(?![a-z]))))'
        r'(?![\d:.,]| ?(?:mg|milli|g(?![a-z])|gram|mcg|micro|ml|iu|unit|pill|tablet|capsul|drop|sachet|time|days|weeks|hours|month))',
    clockWords: [
      (RegExp(r'half past (\d{1,2})'), (m) => '${m[1]}:30'),
      (RegExp(r'(?:a )?quarter past (\d{1,2})'), (m) => '${m[1]}:15'),
      (RegExp(r'(?:a )?quarter to (\d{1,2})'), (m) => clockBefore(m[1]!, 15)),
      (RegExp(r'(\d+) and a half'), (m) => '${m[1]}.5'),
      (RegExp(r'(\d+) point (\d+)'), (m) => '${m[1]}.${m[2]}'),
    ],
    glue: 'in the at o clock around about dose of',
    strength: const {'mg': 'mg|mgs|milli ?gram~', 'mcg': 'mcg|micro ?gram~', 'g': 'g|gram~', 'UI': 'iu|units?'},
    forms: const {
      MedForm.tablet: 'tablet~|pill~',
      MedForm.capsule: 'capsul~',
      MedForm.drops: 'drops?',
      MedForm.sachet: 'sachet~',
      MedForm.ml: 'ml|milli ?lit~',
    },
    one: 'a|an|1',
    half: 'half(?: of)?(?: an?)?|half',
    fillers:
        'a an and at of the in on to my for me with please medicine medication medicines drug pill pills tablet tablets capsule dose doses list new '
        'called named i want need would like have take taking it is every day daily times time once twice add put doctor prescribed gave after before '
        'meals food then also o clock morning evening noon night milligrams mg each i ve took taken have had just already swallowed mark tick check off today now all both this that one first last some',
    vocabulary:
        'took taken dose pill tablet medicine medication morning noon evening night milligrams levodopa madopar stiff rigid uncontrolled '
        'involuntary movements tremor start test voice spiral tapping finger show today history report doctor daughter unwell ambulance cancel question',
  );
}

// ---------------------------------------------------------------- Français

Lexicon _fr() {
  const units = [
    ...['', 'un', 'deux', 'trois', 'quatre', 'cinq', 'six', 'sept', 'huit', 'neuf', 'dix', 'onze', 'douze', 'treize', 'quatorze', 'quinze'],
    ...['seize', 'dix sept', 'dix huit', 'dix neuf'],
  ];
  const tens = ['', '', 'vingt', 'trente', 'quarante', 'cinquante', 'soixante', 'soixante', 'quatre vingt', 'quatre vingt'];
  String under100(int n) {
    if (n < 20) return units[n];
    final ten = n ~/ 10, rest = n % 10 + (ten == 7 || ten == 9 ? 10 : 0);
    return _join(tens[ten], units[rest], ten < 8 && (rest == 1 || rest == 11) ? ' et ' : ' ');
  }

  Iterable<String> words(int n) sync* {
    final h = n ~/ 100;
    yield n == 0 ? 'zero' : _join(h == 0 ? '' : (h == 1 ? 'cent' : '${units[h]} cent'), under100(n % 100)).trim();
  }

  const family = 'fille|fils|femme|mari|mere|pere|soeur|frere|famille|contact|quelqu un|voisin~';
  const doctor = 'medecin|docteur|neurologue';
  return Lexicon._(
    'fr',
    words: words,
    numberAliases: const {'cents': 'cent', 'vingts': 'vingt', 'une': 'un'},
    moreNumbers: const {'mille': 1000},
    cues: const {
      Cue.greeting: 'bonjour|bonsoir|bonne nuit|s il (?:te|vous) plait|merci',
      Cue.question:
          '(?:note~|ecri~|ajoute~|enregistre~|j ai|garde~)(?: moi)?(?: une| la| cette| ma| encore une)? question(?: pour| a poser)?(?: au| le| mon| la)?(?: (?:$doctor))?|'
          '(?:(?:je (?:veux|voudrais|dois)|rappelle moi de|n oublie pas de) )?demande~ (?:au|a mon|a la|a ma) (?:$doctor)|(?:une |encore une )?question pour (?:le |la |mon |ma )?(?:$doctor)',
      Cue.commands: 'que (?:puis je|peux tu|sais tu) (?:dire|faire|demander)|qu est ce que (?:je peux|tu peux) (?:dire|faire|te demander)|quelles commandes',
      Cue.help:
          'au secours|a l aide|aide~ moi|besoin d aide|j ai (?:des |la )?(?:vertige~|tete qui tourne)|je (?:ne )?me sens(?: tres| vraiment| pas)? (?:mal|bien mal|malade)|je (?:ne )?(?:me sens|vais) pas(?: tres)? bien|'
          'je suis (?:tombe~|malade)|j ai fait un malaise|(?:appel~|telephone~)(?: les| une| un| le| l| a| ma| mon| la)* (?:secours|ambulance|112|15|samu|urgence~|$family|$doctor)|parler (?:a|avec)(?: ma| mon| la| le)* (?:$family)|'
          '(?:previen~|avert~|dis|dites|envoi~|envoy~)(?: un message)?(?: a| ma| mon| la| le)* (?:$family)|urgence~|mal a la poitrine|douleur~ (?:a|dans) la poitrine|'
          '(?:n arrive|peux) (?:pas|plus)(?: a)?(?: bien)? respirer',
      Cue.tooMuch: 'j ai (?:pris|avale)(?: [a-z0-9]+){0,4} (?:trop|deux fois|2 fois|par erreur|en double|en trop)|j ai (?:pris|avale) trop|(?:trop|beaucoup) de (?:comprimes|medicaments|pilules|doses)|surdos~|double dose',
      Cue.next:
          'que(?:ls?|lles?)?(?: [a-z]+){0,2} (?:dois je|je dois|faut il) prendre|qu est ce que je (?:dois )?(?:prends|prendre)|(?:quand|a quelle heure)(?: [a-z]+){0,5} (?:dose|prise|medicament~|comprime~|prendre)|'
          'prochain~ (?:dose|prise|medicament|comprime)',
      Cue.advice:
          '(?:puis je|je peux|est ce que je peux|dois je|faut il|je dois)(?: aussi| en| encore| maintenant)* (?:prendre|reprendre|sauter|arreter|doubler|augmenter|diminuer|reduire|changer|melanger)|'
          'encore un~|un~ autre (?:dose|comprime)|(?:augmenter|diminuer|reduire|doubler) (?:la|ma) dose|combien(?: [a-z]+){0,4} prendre|'
          'j ai (?:oublie|saute|manque)|que faire si',
      Cue.change: '(?:supprime~|efface~|enleve~|change~|modifie~|deplace~|remplace~|arrete~|augmente~|diminue~|double~)(?: [a-z0-9]+){0,3} (?:medicament~|comprime~|dose~|heure~|ordonnance|traitement|de la liste)',
      Cue.add: 'ajout~|nouveau (?:medicament|comprime|traitement)|(?:mets|mettez)(?=.* liste)|(?:$doctor) m a (?:prescrit|donne)',
      Cue.schedule: r'\d+ fois(?: par jour)?|(?:par|chaque) (?:jour|matin|soir)|tous les (?:jours|matins|soirs)|toutes les \d+ h(?:eures)?|pendant \d+ (?:jours|semaines|mois)',
      Cue.not: 'ne|n|pas|jamais|non',
      Cue.notTaken: 'n ai (?:pas|jamais)(?: encore)? (?:pris|avale)|(?:pas|jamais)(?: encore)? pris~',
      Cue.take: 'j ai (?:bien |deja |aussi )*(?:pris|avale|bu)|je viens de prendre|coche~|(?:dose|medicament|comprime)(?: est| a ete)? pris~|marque~(?: [a-z0-9]+){0,4} (?:pris~|dose|medicament)',
      Cue.state: 'comment je (?:me sens|vais)|mon etat',
      Cue.dyskinesia: 'incontrol~|involontaire~|dyskine~|diskine~|sans le vouloir|bouge~(?: [a-z]+)? tout~ seul~|(?:ne )?(?:peux|arrive) (?:pas|plus)(?: a)? controler',
      Cue.off:
          'raide~|rigid~|fige~|bloque~|coince~|engourdi~|(?:suis |etat |en |phase )?off|(?:n arrive|peux) (?:pas|plus)(?: a)?(?: me)? (?:bouger|marcher|lever)|'
          'du mal a(?: me)? (?:bouger|marcher|lever)|(?:ne fait|fait) (?:plus|pas) effet|plus d effet',
      Cue.on: 'je (?:me sens|vais)(?: tres| vraiment| beaucoup)* (?:bien|mieux)|(?:suis |etat |en |phase )on|je bouge (?:bien|facilement|normalement)|(?:a fait|fait) effet',
      Cue.shaking: 'trembl~',
      Cue.report: 'rapport~|pdf|resume|bilan',
      Cue.visit:
          'consultation|rendez vous|visite|ce qui a change|(?:je vais|je vois|prepare~)(?: [a-z]+){0,4} (?:$doctor)|(?:page|questions) pour (?:le |mon |la )?(?:$doctor)',
      Cue.test: 'test~|commenc~|demarr~|lance~|mesur~|fais|faire|ouvre~|evalu~',
      Cue.tremor: 'trembl~|tremor~',
      Cue.voice: 'voix|vocal~|parole',
      Cue.spiral: 'spiral~|dessin~',
      Cue.tapping: 'tap~|doigt~|frappe~',
      Cue.today: 'aujourd hui|historique|ma journee|journee|graphique|evolution|cette semaine|mesures',
      Cue.medicines: 'medicament~|comprime~|rappel~|traitement|ordonnance|pilule~',
      Cue.cancel: 'annul~|laisse~|stop|arrete~|ferme~|rien|retour',
      Cue.yes: 'oui|ouais|d accord|exact~|correct~|ok|okay|c est (?:ca|bon|juste)|bien sur|valid~|confirm~|coche~|envoi~|envoy~|tous|toutes|les deux',
      Cue.no: 'non|aucun~|pas|annul~|stop|faux|laisse~|autre',
      Cue.ambulance: '112|15|ambulance|samu|secours|urgence~',
      Cue.call: 'appel~|telephon~',
      Cue.send: 'envoi~|envoy~|message|previen~|avert~|dis',
    },
    parts: const {
      DayPart.morning: 'matin~|petit dejeuner',
      DayPart.noon: 'midi|apres midi|(?<!petit )dejeuner',
      DayPart.evening: 'soir~|diner',
      DayPart.night: 'nuit|coucher',
    },
    clock:
        r'(?:(?<!les )(?<![\d:.,])(?<h>\d{1,2}) ?h(?:eures?)?(?![a-z]) ?(?<m>\d\d(?!\d))?|(?<![a-z])(?:a|et|vers) (?<hh>\d{1,2})(?! ?h)(?::(?<mm>\d\d))?)'
        r'(?![\d:.,]| ?(?:mg|milli|g(?![a-z])|gramme|mcg|micro|ml|ui|compri|gelul|goutt|sachet|pilul|fois|jours|semain|mois))',
    clockWords: [
      (RegExp(r'(\d{1,2}) ?h(?:eures?)? et demie?'), (m) => '${m[1]} h 30'),
      (RegExp(r'(\d{1,2}) ?h(?:eures?)? et quart'), (m) => '${m[1]} h 15'),
      (RegExp(r'(\d{1,2}) ?h(?:eures?)? moins le quart'), (m) => clockBefore(m[1]!, 15).replaceFirst(':', ' h ')),
      (RegExp(r'(\d+) virgule (\d+)'), (m) => '${m[1]},${m[2]}'),
    ],
    glue: 'h heure heures du de l a le vers en dans la dose',
    strength: const {'mg': 'mg|milli ?gramme~', 'mcg': 'mcg|micro ?gramme~', 'g': 'g|gramme~', 'UI': 'ui|unites?'},
    forms: const {
      MedForm.tablet: 'comprime~|cachet~|pilule~',
      MedForm.capsule: 'gelule~|capsule~',
      MedForm.drops: 'goutte~',
      MedForm.sachet: 'sachet~',
      MedForm.ml: 'ml|milli ?litre~',
    },
    one: 'un|une|1',
    half: '(?:un )?demi(?:e)?|la moitie d un|moitie',
    fillers:
        'a au aux et de des du d le la les l un une mon ma mes pour moi medicament medicaments comprime comprimes gelule dose doses liste nouveau '
        'nouvelle appele qui s appelle je veux voudrais dois prendre prends fois par jour jours tous toutes heure heures h matin midi soir nuit '
        'medecin docteur m prescrit donne ajoute ajouter ajoutez mets avec apres avant repas pendant chaque milligrammes mg 1 en j ai je viens pris prise avale bien deja aussi coche cochez marque aujourd hui maintenant celle celui du soir tout toutes les deux ce cette',
    vocabulary:
        'pris dose medicament comprime matin midi soir ajoute milligrammes levodopa madopar raide rigide mouvements incontroles involontaires '
        'tremblement commence test vocal voix spirale doigts montre journee aujourd historique rapport medecin docteur fille previens ambulance annule question',
  );
}

// ---------------------------------------------------------------- Deutsch

Lexicon _de() {
  const units = [
    ...['', 'eins', 'zwei', 'drei', 'vier', 'funf', 'sechs', 'sieben', 'acht', 'neun', 'zehn', 'elf', 'zwolf', 'dreizehn', 'vierzehn'],
    ...['funfzehn', 'sechzehn', 'siebzehn', 'achtzehn', 'neunzehn'],
  ];
  const tens = ['', '', 'zwanzig', 'dreisig', 'vierzig', 'funfzig', 'sechzig', 'siebzig', 'achtzig', 'neunzig'];
  String under100(int n) => n < 20
      ? units[n]
      : n % 10 == 0
      ? tens[n ~/ 10]
      : '${n % 10 == 1 ? 'ein' : units[n % 10]}und${tens[n ~/ 10]}';
  Iterable<String> words(int n) sync* {
    if (n == 0) yield 'null';
    if (n > 0 && n < 100) yield under100(n);
    if (n >= 100) {
      for (final h in [
        if (n < 200) ...['', 'ein'] else units[n ~/ 100],
      ]) {
        yield '${h}hundert${under100(n % 100)}';
      }
    }
  }

  const family = 'tochter|sohn|frau|mann|mutter|vater|schwester|bruder|familie|kontakt~|jemand~|nachbar~|partner~';
  const doctor = 'arzt|arztin|doktor|neurologe~|neurologin';
  return Lexicon._(
    'de',
    words: words,
    numberAliases: const {'zwo': 'zwei', 'dreissig': 'dreisig'},
    moreNumbers: const {'tausend': 1000, 'eintausend': 1000},
    cues: const {
      Cue.greeting: 'guten (?:morgen|tag|abend)|gute nacht|hallo|bitte|danke~',
      Cue.question:
          '(?:(?:notier~|schreib~|speicher~|merk~|fug~)(?: dir| mir)?|ich habe)(?: eine| die| diese| meine| noch eine)? frage(?: auf| hinzu)?(?: fur| an)?(?: den| meinen| die| meine)?(?: (?:$doctor))?|'
          'frag~ (?:den |meinen |die |meine )?(?:$doctor)|(?:den |meinen |die |meine )(?:$doctor) fragen|(?:eine |noch eine )?frage (?:an|fur) (?:den |meinen |die |meine )?(?:$doctor)',
      Cue.commands: 'was (?:kann|soll) ich (?:sagen|fragen|tun)|was kannst du|welche befehle',
      Cue.help:
          'hilfe|hilf mir|helfen sie mir|112 (?:anrufen|rufen|wahlen)|brauche(?: dringend| sofort| einen| eine)* (?:notarzt|$doctor)|mir (?:ist|geht es|geht s)(?: sehr| so| gar| ganz)? (?:schlecht|ubel|nicht gut|schwindelig|elend)|es geht mir(?: sehr| so| gar)? (?:schlecht|nicht gut)|'
          'ich fuhle mich(?: sehr| so| gar| ganz)? (?:schlecht|krank|elend|nicht gut|nicht wohl|unwohl)|bin(?: gerade)? (?:gefallen|gesturzt|hingefallen|umgefallen)|'
          '(?:ruf~|hol~)(?: den| einen| die| meine~| bitte)* (?:notarzt|krankenwagen|rettung~|notruf|112|hilfe|$family|$doctor)|mit (?:meine~ |de[rmn] )?(?:$family) (?:sprechen|reden|telefonieren)|(?:sag~|benachrichtig~|informier~|schreib~)(?: bitte| den| der| die| meine~)* (?:$family)|'
          'notfall~|schmerzen in der brust|brustschmerz~|(?:kann|bekomme)(?: ich)? (?:nicht (?:mehr )?atmen|keine luft|schlecht luft)',
      Cue.tooMuch: 'habe?(?: [a-z0-9]+){0,5} (?:zu viel~?|zweimal|2 mal|doppelt|aus versehen|versehentlich)(?: [a-z0-9]+){0,3} ?(?:genommen|eingenommen|geschluckt)?|viele (?:tabletten|medikamente|pillen)|uberdos~|doppelte dosis',
      Cue.next:
          '(?:was|welche~)(?: [a-z]+){0,3} (?:muss|soll|nehme) ich(?: [a-z]+){0,3} ?(?:nehmen|einnehmen|jetzt|heute)?|(?:wann|um wie viel uhr)(?: [a-z]+){0,5} (?:dosis|tablette~|medikament~|nehmen|einnehmen)|'
          'nachste~ (?:dosis|tablette|medikament|einnahme)',
      Cue.advice:
          '(?:kann|darf|soll|sollte|muss) ich(?: [a-z0-9]+){0,5} (?:nehmen|einnehmen|auslassen|absetzen|verdoppeln|erhohen|reduzieren|verringern|andern|mischen)|'
          'noch eine~|(?:dosis|menge) (?:erhohen|reduzieren|verdoppeln|andern)|wie viel~(?: [a-z]+){0,4} (?:nehmen|einnehmen)|(?:vergessen|verpasst|ausgelassen)|was (?:mache|tue) ich wenn',
      Cue.change: '(?:losch~|entfern~|ander~|verschieb~|ersetz~|stopp~|erhoh~|reduzier~|verdoppel~|streich~)(?: [a-z0-9]+){0,4} (?:medikament~|tablette~|dosis|uhrzeit~|rezept|behandlung|aus der liste|von der liste)',
      Cue.add:
          'fug~(?=.* hinzu)|hinzufug~|trag~(?=.* ein)|eintragen|neue~ (?:medikament|arzneimittel|tablette)|(?:$doctor)(?=.* (?:verschrieben|verordnet))',
      Cue.schedule: r'(?:ein|zwei|drei|vier)mal(?: am tag| taglich| pro tag)?|\d+ mal(?: am tag| taglich| pro tag)?|taglich|(?:jeden|am|pro) tag|jeden (?:morgen|abend)|alle \d+ stunden|(?:fur )?\d+ (?:tage|wochen|monate)(?: lang)?',
      Cue.not: 'nicht|kein~|nie|nein',
      Cue.notTaken: '(?:nicht|kein~|nie)(?: [a-z]+){0,2} (?:genommen|eingenommen|geschluckt)',
      Cue.take: 'habe?(?: [a-z0-9:]+){0,8} (?:genommen|eingenommen|geschluckt|getrunken)|(?:dosis|tablette~|medikament~)(?: ist| wurde~| sind)?(?: schon)? (?:genommen|eingenommen)|hak~(?: [a-z0-9]+){0,5} ab|abhaken|markier~(?: [a-z0-9]+){0,5} (?:genommen|eingenommen)',
      Cue.state: 'wie (?:es mir|ich mich|geht es mir|geht s mir|fuhle ich mich)(?: geht| fuhle)?|mein~ (?:zustand|befinden)',
      Cue.dyskinesia: 'unkontroll~|unwillkur~|dyskine~|diskine~|ohne es zu wollen|beweg~ sich(?: [a-z]+)? von (?:selbst|allein)|(?:nicht|kaum)(?: mehr)? kontrollieren',
      Cue.off:
          'steif~|starr~|blockiert|eingefroren|unbeweglich|(?:bin |zustand |im |phase )?off|(?:kann|konnte) mich (?:nicht|kaum|schlecht)(?: mehr)?(?: gut)? bewegen|(?:kann|konnte) (?:nicht|kaum)(?: mehr)? (?:gehen|laufen|aufstehen)|'
          '(?:wirkung|wirkt)(?: [a-z]+){0,3} (?:nicht|nach|vorbei|weg)|lasst nach',
      Cue.on: '(?:mir geht es|mir geht s|es geht mir|ich fuhle mich)(?: sehr| richtig| wieder| viel)* (?:gut|besser|wohl)|(?:bin |zustand |im |phase )on|kann mich (?:gut|leicht|normal) bewegen|(?:tablette|medikament|dosis) wirkt',
      Cue.shaking: 'zitter~|tremor~',
      Cue.report: 'bericht~|pdf|zusammenfassung',
      Cue.visit:
          'arzttermin|arztbesuch|sprechstunde|termin|untersuchung|was hat sich (?:verandert|geandert)|(?:gehe|vorbereit~|bereite)(?: [a-z]+){0,4} (?:$doctor)|(?:seite|fragen) (?:fur|an) (?:den |meinen |die )?(?:$doctor)',
      Cue.test: '[a-z]*test~|start~|beginn~|miss|mess~|mach~|offne~|prufe~',
      Cue.tremor: '[a-z]*tremor~|zitter~',
      Cue.voice: 'stimm~|sprach~|vokal~',
      Cue.spiral: 'spiral~|zeichn~',
      Cue.tapping: 'tap~|tipp~|finger~',
      Cue.today: 'heut~|verlauf~|mein tag|meinen tag|diagramm|diese woche|messungen|entwicklung',
      Cue.medicines: 'medikament~|tablette~|erinnerung~|behandlung|rezept|einnahmeplan',
      Cue.cancel: 'abbrech~|brich ab|stopp?|lass~|schlies~|nichts|zuruck|vergiss es',
      Cue.yes: 'ja|jawohl|genau|richtig|stimmt|ok|okay|korrekt|bestatig~|klar|abhaken|send~|naturlich|alle|beide',
      Cue.no: 'nein|kein~|nicht|falsch|abbrech~|stopp?|lass~|andere~',
      Cue.ambulance: '112|notarzt|krankenwagen|rettung~|notruf',
      Cue.call: 'ruf~|anruf~|anrufen',
      Cue.send: 'send~|schick~|nachricht|sag~|benachrichtig~',
    },
    parts: const {
      DayPart.morning: 'morgen~|fruh~|vormittag~',
      DayPart.noon: 'mittag~|nachmittag~',
      DayPart.evening: 'abend~|heute abend',
      DayPart.night: 'nacht|nachts|nachtdosis|schlafengehen|zur nacht',
    },
    clock:
        r'(?:(?<![a-z])(?:um|und|gegen|ab) (?<h>\d{1,2})(?::(?<m>\d\d))?|(?<![\d:.,])(?<hh>\d{1,2})(?::(?<mm>\d\d))?(?= uhr))'
        r'(?![\d:.,]| ?(?:mg|milli|g(?![a-z])|gramm|mcg|mikro|ml|ie(?![a-z])|einheit|tablett|kapsel|tropf|beutel|mal(?![a-z])|tage|woche|stunde|monat))',
    clockWords: [
      (RegExp(r'(?<![a-z])ein uhr'), (m) => '1 uhr'),
      (RegExp(r'halb (\d{1,2})(?: uhr)?'), (m) => '${clockBefore(m[1]!, 30)} uhr'),
      (RegExp(r'viertel nach (\d{1,2})(?: uhr)?'), (m) => '${m[1]}:15 uhr'),
      (RegExp(r'viertel vor (\d{1,2})(?: uhr)?'), (m) => '${clockBefore(m[1]!, 15)} uhr'),
      (RegExp(r'(\d{1,2}) uhr (\d\d)(?!\d| ?m)'), (m) => '${m[1]}:${m[2]} uhr'),
      (RegExp(r'(\d+) komma (\d+)'), (m) => '${m[1]},${m[2]}'),
    ],
    glue: 'uhr um am gegen in der dosis',
    strength: const {'mg': 'mg|milli ?gramm', 'mcg': 'mcg|mikro ?gramm', 'g': 'g|gramm', 'UI': 'ie|einheiten'},
    forms: const {
      MedForm.tablet: 'tablette~|pille~',
      MedForm.capsule: 'kapsel~',
      MedForm.drops: 'tropfen',
      MedForm.sachet: 'beutel',
      MedForm.ml: 'ml|milli ?liter',
    },
    one: 'ein|eine|einen|1|je ein|je eine',
    half: '(?:eine )?halbe',
    fillers:
        'und um am im in der die das den dem ein eine einen mein meine meinen fur mich mir mit zu zur bitte medikament medikamente tablette tabletten '
        'kapsel dosis liste neu neue neues namens ich mochte will muss nehmen einnehmen mal taglich tag tage uhr morgens mittags abends nachts morgen '
        'abend mittag nacht arzt hat verschrieben fug fuge fugen hinzu hinzufugen trag trage ein eintragen nach vor dem essen je milligramm mg 1 jeden ich habe hab genommen eingenommen geschluckt schon gerade heute jetzt alle beide diese diesen hake markiere von',
    vocabulary:
        'genommen eingenommen dosis tablette medikament morgendosis mittag abend hinzu milligramm levodopa madopar steif starr unkontrollierte '
        'bewegungen unwillkurliche tremortest starte stimmtest sprachtest spirale finger zeige heutigen verlauf bericht arzt tochter schlecht notarzt abbrechen frage',
  );
}

// ---------------------------------------------------------------- Magyar

Lexicon _hu() {
  const units = ['', 'egy', 'ketto', 'harom', 'negy', 'ot', 'hat', 'het', 'nyolc', 'kilenc'];
  const tens = ['', 'tizen', 'huszon', 'harminc', 'negyven', 'otven', 'hatvan', 'hetven', 'nyolcvan', 'kilencven'];
  String under100(int n) => switch (n) {
    10 => 'tiz',
    20 => 'husz',
    _ => '${tens[n ~/ 10]}${units[n % 10]}',
  };
  Iterable<String> words(int n) sync* {
    if (n == 0) yield 'nulla';
    if (n > 0 && n < 100) yield under100(n);
    if (n >= 100) {
      final h = n ~/ 100;
      for (final hundreds in h == 1 ? ['', 'egy'] : [units[h], if (h == 2) 'ket']) {
        yield '${hundreds}szaz${under100(n % 100)}';
      }
    }
  }

  const family = 'lany~|fia~|feleseg~|ferj~|anya~|apa~|csalad~|testver~|kapcsolat~|valaki~|szomszed~';
  const doctor = 'orvos~|doktor~|neurologus~';
  return Lexicon._(
    'hu',
    words: words,
    numberAliases: const {'ket': 'ketto'},
    moreNumbers: const {'ezer': 1000},
    numberEnding: 'kor',
    cues: const {
      Cue.greeting: 'jo (?:reggelt|napot|estet|ejszakat)|szia|kerlek|legyszives|koszonom',
      Cue.question:
          '(?:jegyez~|jegyzet~|ird|irj|irja|mentsd|mentse|vegyel|adj)(?: fel| le| el| hozza)?(?: meg)?(?: egy| a| az| ezt a)? kerdes~(?: az| a)?(?: (?:$doctor))?|'
          '(?:van )?egy kerdesem(?: van)?(?: az| a)?(?: (?:$doctor))?|(?:kerdez~|megkerdez~)(?: meg)?(?: az| a)? (?:$doctor)|(?:uj )?kerdes(?: az| a)? (?:$doctor)',
      Cue.commands: 'mit (?:mondhatok|kerdezhetek|tudsz|lehet mondani)|milyen parancs~',
      Cue.help:
          'segits~|rosszul (?:vagyok|erzem magam|lettem)|nem (?:vagyok|erzem magam)(?: tul| valami)? jol|nem erzem(?: tul| valami)? jol magam|elestem|eleset~|leestem|'
          '(?:hiv~|telefonalj~)(?: fel| ki| a| az| egy)* (?:ment~|112|segitseg~|$family|$doctor)|beszelni(?: [a-z]+){0,2} (?:$family)|(?:$family)(?: [a-z]+)? beszelni|(?:szolj~|ertesit~|uzenj~|ird meg|mondd meg)(?: a| az| meg)* (?:$family)|'
          '112(?: t)? hiv~|szedul~|veszhelyzet|surgos~|mellkasi fajdal~|faj a mellkas~|nem kapok levego~',
      Cue.tooMuch: '(?:tul sok|ketszer|dupla|veletlenul)(?: [a-z0-9]+){0,4} (?:vettem|bevettem|gyogyszer~|tablett~|adag~)|(?:be)?vettem(?: [a-z0-9]+){0,4} (?:tul sok~|ketszer|dupla~|veletlenul)|(?:be)?vettem(?: [a-z0-9]+)? sok~ (?:gyogyszer~|tablett~)|sok (?:gyogyszer~|tablett~)(?: [a-z]+)? (?:be)?vett~|tuladagol~|dupla adag~',
      Cue.next: 'mi(?:t|lyen|kor)?(?: [a-z]+){0,3} (?:kell|kellene)(?: most| ma)? ?(?:bevenn~|szedn~|beszedn~)|mikor(?: [a-z]+){0,4} (?:adag~|gyogyszer~|tablett~)|kovetkezo (?:adag~|gyogyszer~|tablett~)',
      Cue.advice:
          '(?:bevehet~|vehetek~|szabad~|lehet|kihagyhat~|abbahagyhat~|emelhet~|csokkenthet~)(?: [a-z0-9]+){0,4}(?: adag~| gyogyszer~| tablett~| egyet| be)?|meg egy(?:et| tablett~| adag~| szem~)|'
          '(?:emeljem|csokkentsem|duplazzam|kihagyjam|abbahagyjam)|mennyit (?:vegyek|szedjek)|elfelejtett~|kihagyt~|mit tegyek ha',
      Cue.change: '(?:torol~|torold~|vedd ki|modosit~|valtoztat~|helyezd at|csereld|allitsd le|emeld|csokkentsd)(?: [a-z0-9]+){0,4} (?:gyogyszer~|tablett~|adag~|idopont~|recept~|kezeles~|listarol)',
      Cue.add:
          '(?:add|adj|adja|adjuk|adjad|vedd|vegyel|vegye|ird|irj)(?=.* (?:hozza|fel))|hozzaad~|felvesz~|felvenn~|uj (?:gyogyszer~|tablett~)|(?:$doctor)(?=.* (?:felirt|irt fel))',
      Cue.schedule: r'(?:naponta|napi)(?: egyszer| ketszer| haromszor| negyszer| \d+ ?(?:szor|szer|x|alkalommal))?|minden (?:nap|reggel|este)|\d+ orankent|\d+ (?:napig|hetig|honapig)',
      Cue.not: 'nem|ne|sem|soha|meg nem',
      Cue.notTaken: '(?:nem|meg nem)(?: [a-z]+)? (?:vettem|szedtem|nyeltem|ittam)(?: be| le| meg)?',
      Cue.take: 'bevett~|beszedt~|(?:mar )?vettem be|lenyelt~|megitt~|pipald~|kipipal~|jelold~(?: [a-z0-9]+){0,4} (?:bevett~|adag~)',
      Cue.state: 'hogy (?:vagyok|erzem magam)|allapotom~|allapotomat',
      Cue.dyskinesia: 'akaratlan~|kontrollalhatatlan~|onkentelen~|diszkinez~|dyskine~|diskine~|magatol (?:mozog|mozdul)~|(?:nem tudom|nem birom)(?: [a-z]+){0,3} (?:kontrollalni|iranyitani)',
      Cue.off: 'merev~|lefagyt~|megmerevedt~|beallt~|(?:allapot |vagyok |fazis )?off|(?:nem|alig|nehezen)(?: tudok| birok)? (?:mozogni|jarni|menni|felallni|mozgok|megmozdulni)|(?:elmult|elment)(?: a)?(?: gyogyszer~)? hatas~|nem hat(?: a)?(?: gyogyszer~)?',
      Cue.on:
          '(?:nagyon |sokkal )?(?:jol|jobban) (?:vagyok|erzem magam)|(?:allapot |vagyok |fazis )on|(?:konnyen|jol) mozgok|hat a gyogyszer~',
      Cue.shaking: 'remeg~|reszket~|tremor~',
      Cue.report: 'jelentes~|pdf|osszefoglalo~|riport~',
      Cue.visit:
          'konzultacio~|vizit~|rendeles~|idopontom|kontroll|mi valtozott|(?:megyek|keszul~|keszits~ elo)(?: [a-z]+){0,3} (?:$doctor)|(?:oldal|kerdesek)(?: az| a)? (?:$doctor)',
      Cue.test: '[a-z]*teszt~|ind[iu]~|kezd~|merj~|merd~|meres~|csinalj~|nyisd~|vizsgal~',
      Cue.tremor: 'remeg~|tremor~|reszket~',
      Cue.voice: 'hang~|beszed~',
      Cue.spiral: 'spiral~|rajzol~',
      Cue.tapping: 'koppint~|ujj~|tapping',
      Cue.today: 'mai|ma|elozmeny~|napom~|grafikon~|heti|meresek~|alakul~',
      Cue.medicines: 'gyogyszer~|tablett~|emlekezteto~|recept~|kezeles~|beveteli',
      Cue.cancel: 'megse~|hagyd~|allj~|stop|zard be|semmi~|vissza',
      Cue.yes: 'igen|jo|rendben|helyes|persze|ok|oke|okay|pontosan|jelold~|pipald~|kuldd~|mind|mindket~|igy van',
      Cue.no: 'nem|ne|egyik~ sem|megse~|rossz|allj|hagyd~|masik~|stop',
      Cue.ambulance: '112|ment~|segelyhiv~',
      Cue.call: 'hiv~|telefonal~',
      Cue.send: 'kuld~|uzen~|ertesit~|szolj~',
    },
    parts: const {
      DayPart.morning: 'reggel~|delelott~',
      DayPart.noon: 'delben|deli|del|delutan~|ebed~',
      DayPart.evening: 'este~|esti|vacsora~',
      DayPart.night: 'ejjel~|ejszaka~|lefekves~',
    },
    clock:
        r'(?:(?<![\d:.,])(?<h>\d{1,2})(?::(?<m>\d\d))?(?= (?:orakor|kor|ora|orai)(?![a-z])| es (?:este |reggel )?\d{1,2}(?::\d\d)? (?:orakor|kor|ora)(?![a-z]))|'
        r'(?<![a-z])(?:reggel|este|delben|ejjel|delutan) (?<hh>\d{1,2})(?::(?<mm>\d\d))?)'
        r'(?![\d:.,]| ?(?:mg|milli|g(?![a-z])|gramm|mcg|mikro|ml|tablett|kapszul|csepp|tasak|szer|napig|orank|naponta))',
    clockWords: [
      (RegExp(r'haromnegyed (\d{1,2})'), (m) => clockBefore(m[1]!, 15)),
      (RegExp(r'fel (\d{1,2})(?= (?:kor|ora))'), (m) => clockBefore(m[1]!, 30)),
      (RegExp(r'negyed (\d{1,2})'), (m) => clockBefore(m[1]!, 45)),
      (RegExp(r'(\d+) (?:egesz|vesszo) (\d+)(?: tized)?'), (m) => '${m[1]},${m[2]}'),
    ],
    glue: 'orakor ora orai kor a az adag',
    strength: const {'mg': 'mg~|milli ?gramm~', 'mcg': 'mcg|mikro ?gramm~', 'g': 'g|gramm~', 'UI': 'ne|egyseg~'},
    forms: const {
      MedForm.tablet: 'tablett~|szem~|pirula~',
      MedForm.capsule: 'kapszul~',
      MedForm.drops: 'csepp~',
      MedForm.sachet: 'tasak~',
      MedForm.ml: 'ml|milli ?liter~',
    },
    one: 'egy|1',
    half: 'fel|egy fel',
    fillers:
        'a az es egy uj hozza fel meg gyogyszer gyogyszert gyogyszeres tablettat tabletta kapszula adag adagot lista listahoz listara kerlek nevu '
        'szeretnek szeretnem kell orakor ora kor reggel este delben ejjel naponta minden nap napi add adj adja vegyel vedd ird irj orvos felirta etkezes '
        'utan elott milligramm mg milligrammot milligrammos 1 is be bevettem beszedtem lenyeltem mar most ma mai mind mindket ezt azt pipald jelold a reggeli esti deli',
    vocabulary:
        'bevettem adagot gyogyszert tablettat reggeli deli esti hozza milligramm levodopa madopar merev merevnek akaratlan mozgasaim remeges '
        'remegestesztet inditsd hangteszt spiral ujjak mutasd elozmenyek jelentest orvosnak rosszul lanyomnak segitseg megse kerdest',
  );
}

// ---------------------------------------------------------------- العربية

Lexicon _ar() {
  const units = ['', 'واحد', 'اثنين', 'ثلاثه', 'اربعه', 'خمسه', 'سته', 'سبعه', 'ثمانيه', 'تسعه', 'عشره'];
  const tens = ['', '', 'عشرين', 'ثلاثين', 'اربعين', 'خمسين', 'ستين', 'سبعين', 'ثمانين', 'تسعين'];
  const hundreds = ['', 'ميه', 'ميتين', 'ثلاثميه', 'اربعميه', 'خمسميه', 'ستميه', 'سبعميه', 'ثمانميه', 'تسعميه'];
  Iterable<String> words(int n) sync* {
    if (n == 0) yield 'صفر';
    final rest = n % 100;
    if (n == 0 || rest > 10 && rest < 20) return;
    final small = [
      if (rest > 0 && rest <= 10) units[rest],
      if (rest >= 20 && rest % 10 > 0) units[rest % 10],
      if (rest >= 20) tens[rest ~/ 10],
    ];
    yield [if (n >= 100) hundreds[n ~/ 100], ...small].join(' و');
  }

  const family = 'ابنتي|بنتي|ابني|زوجتي|زوجي|امي|ابي|اختي|اخي|عايلتي|اسرتي|احدا|شخصا|جاري';
  const doctor = 'الطبيب~|طبيب~|للطبيب~|لطبيب~|الدكتور~|للدكتور~|دكتور~';
  return Lexicon._(
    'ar',
    words: words,
    numberAliases: const {
      ...{'مايه': 'ميه', 'ميتان': 'ميتين', 'مايتين': 'ميتين', 'مايتان': 'ميتين', 'اثنان': 'اثنين', 'عشرون': 'عشرين', 'وعشرون': 'وعشرين'},
      ...{'خمسون': 'خمسين', 'وخمسون': 'وخمسين', 'ثلاثون': 'ثلاثين', 'وثلاثون': 'وثلاثين', 'خمسمايه': 'خمسميه'},
    },
    moreNumbers: const {
      ...{'الواحده': 1, 'الثانيه': 2, 'الثالثه': 3, 'الرابعه': 4, 'الخامسه': 5, 'السادسه': 6, 'السابعه': 7, 'الثامنه': 8, 'التاسعه': 9},
      ...{'العاشره': 10, 'الحاديه عشره': 11, 'الثانيه عشره': 12, 'الحاديه عشر': 11, 'الثانيه عشر': 12, 'الف': 1000},
    },
    cues: const {
      Cue.greeting: 'صباح الخير|مساء الخير|السلام عليكم|من فضلك|لو سمحت|شكرا',
      Cue.question:
          '(?:سجل|اكتب|دون|اضف|احفظ)(?: لي)? (?:سوالا?|السوال)(?: (?:$doctor))?|(?:لدي|عندي) سوال(?: (?:$doctor))?|(?:اريد ان |ذكرني ان |ذكرني بان )?(?:اسال|تسال) (?:$doctor)|سوال(?: جديد)? (?:$doctor)',
      Cue.commands: 'ماذا (?:يمكنني|استطيع|تستطيع|يمكنك)(?: ان)? (?:اقول|افعل|تفعل|اطلب)|ما هي الاوامر|ما الاوامر',
      Cue.help:
          'النجده|ساعد~|(?:ال)?مساعده|انقذ~|(?:انا )?مريض جدا|(?:اشعر|احس)(?: ب| بال| بانني| باني)? ?(?:بتوعك|بسوء|بالسوء|بالمرض|بدوار|بالدوار|سيي~)|(?:لست|لا اشعر انني|لا اشعر باني) بخير|لا اشعر (?:بخير|جيدا)|'
          'سقطت|وقعت|تعثرت|(?:اتصل|اتصلي) (?:بالاسعاف|بالطواري|بالنجده|(?:ب|برقم|بالرقم|علي) ?112|ب(?:$family)|ب(?:$doctor))|(?:اتحدث|التحدث|اتكلم)(?: مع| الي)? (?:$family)|(?:اخبر|بلغ|ابلغ|نبه|ارسل)(?: رساله)?(?: الي| ل)? ?(?:$family)|الاسعاف|طواري|حاله طاريه|الم في (?:الصدر|صدري)|لا استطيع التنفس',
      Cue.tooMuch: '(?:تناولت|اخذت|شربت)(?: [\u0621-\u064A0-9]+){0,4} (?:كثيرا|مرتين|بالخطا|زايده|مضاعفه|اكثر من اللازم)|جرعه (?:زايده|مضاعفه)|(?:جرعات|حبوبا|حبوب|ادويه) كثيره|(?:الكثير|كثيرا) من (?:الحبوب|الادويه|الجرعات)',
      Cue.next: '(?:ما|ماذا|متي|اي)(?: [\u0621-\u064A]+){0,4} (?:الجرعه|جرعتي|الدواء|دوايي|اتناول|اخذ)(?: القادمه| التاليه| الان| اليوم)?|(?:الجرعه|جرعتي|الدواء) (?:القادمه|التاليه|التالي|القادم)',
      Cue.advice: '(?:هل )?(?:يمكنني|استطيع|يجوز|اقدر|يجب|ينبغي|علي)(?: لي)?(?: ان)? (?:اتناول|اخذ|تناول|اخذ|اترك|اتخطي|اوقف|ازيد|زياده|اقلل|تقليل|اضاعف|مضاعفه)~|جرعه اخري|حبه اخري|واحده اخري|كم(?: [\u0621-\u064A]+){0,3} (?:اتناول|اخذ)|نسيت|فاتتني|فوت~|ماذا افعل اذا',
      Cue.change: '(?:احذف|امسح|ازل|غير|عدل|انقل|استبدل|اوقف|زد|قلل|ضاعف)(?: [\u0621-\u064A0-9]+){0,3} (?:الدواء|دواء|الجرعه|جرعه|الجرعات|الموعد|الساعه|الوصفه|العلاج|من القايمه)',
      Cue.add: 'اضف|اضيفي?|اضافه|ضيف|دواء جديد|وصف(?: لي)? (?:$doctor)|ادخل دواء',
      Cue.schedule: r'مره(?: واحده)?(?: في اليوم| يوميا)?|مرتين(?: في اليوم| يوميا)?|\d+ مرات(?: في اليوم| يوميا)?|يوميا|كل (?:يوم|صباح|مساء)|كل \d+ ساعات|لمده \d+ (?:ايام|اسابيع|يوما)',
      Cue.not: 'لم|لا|ما|لن|ليس|لست|بعد لم',
      Cue.notTaken: '(?:لم|ما)(?: [\u0621-\u064A]+)? (?:اتناول|اخذ|اشرب|تناولت|اخذت|اتناولها|اخذها)',
      Cue.take: 'تناولت~|اخذت~|شربت~|ابتلعت~|بلعت~|علم(?: علي)? (?:الجرعه|الدواء)|تم (?:تناول|اخذ)',
      Cue.state: 'كيف (?:اشعر|احس|حالي)|حالتي',
      Cue.dyskinesia: 'لا ?اراديه|غير (?:اراديه|مسيطر عليها|متحكم بها)|لا ارادي|خارجه عن (?:ارادتي|السيطره)|لا استطيع (?:السيطره|التحكم)|خلل الحركه|(?:تتحرك|يتحرك)(?: [\u0621-\u064A]+)? (?:وحدها|وحده|لوحدها)',
      Cue.off: '(?:التيبس|بالتيبس|تيبس|تصلب|بتصلب|بالتصلب|متيبس~|متصلب~|متجمد~|تجمد|جمود|بجمود)|لا استطيع (?:الحركه|التحرك|المشي|النهوض|ان اتحرك)|(?:انتهي|زال|ذهب) (?:مفعول|تاثير)~|اتحرك (?:ببطء|بصعوبه)|توقف~ off',
      Cue.on: '(?:اشعر|احس)(?: انني| اني| باني| بانني)?(?: بحاله)? ?(?:بخير|بتحسن|افضل|جيد~|بحاله جيده)|انا (?:بخير|جيد~|افضل)|اتحرك (?:بسهوله|جيدا|بشكل طبيعي)',
      Cue.shaking: 'ارتجف|ارتعش|ارتعاش|رعاش|الرعاش|رعشه|الرعشه|رجفه|الرجفه|يدي ترتجف|ترتجف|ترتعش',
      Cue.report: 'التقرير|تقرير~|تقريرا|ملخص~|الملخص|بي دي اف',
      Cue.visit:
          'الموعد|موعدي|موعد|الاستشاره|استشاره|الزياره|زياره|للزياره|للاستشاره|ماذا تغير|ما الذي تغير|(?:ساذهب|اذهب)(?: [\u0621-\u064A]+){0,2} (?:$doctor)|(?:صفحه|اسيله)(?: ال)? ?(?:$doctor)',
      Cue.test: 'اختبار~|الاختبار|اختبر|ابدا|ابدي|قس|قياس|القياس|افتح|شغل',
      Cue.tremor: 'الرعاش|رعاش|الرعشه|رعشه|الرجفه|رجفه|الارتعاش|ارتعاش',
      Cue.voice: 'الصوت|صوت~|الصوتي|الكلام',
      Cue.spiral: 'الحلزون~|حلزون~|اللولب~|لولب~|الرسم|رسم',
      Cue.tapping: 'النقر|نقر|الاصابع|اصابع~|الاصبع',
      Cue.today: 'اليوم|يومي|السجل|سجلي|الرسم البياني|هذا الاسبوع|القياسات|تطور~',
      Cue.medicines: 'ادويتي|الادويه|الدواء|دوايي|التذكيرات|العلاج|الوصفه|الحبوب',
      Cue.cancel: 'الغ|الغي|الغاء|توقف|قف|اترك|اغلق|لا شيء|رجوع|ارجع',
      Cue.yes: 'نعم|اجل|ايوه|ايوا|صحيح|موافق|تمام|حسنا|اكيد|ارسل~|علم|طبعا|كلها|كلاهما',
      Cue.no: 'لا|كلا|الغ~|خطا|توقف|ليس|غير',
      Cue.ambulance: '112|الاسعاف|بالاسعاف|الطواري|بالطواري|النجده',
      Cue.call: 'اتصل~|كلم~',
      Cue.send: 'ارسل~|رساله|الرساله|اخبر~|بلغ~',
    },
    parts: const {
      DayPart.morning: '(?:ال|ب)?صباح~|الصباحيه|الصبح|الفطور|الافطار|فجرا',
      DayPart.noon: '(?:ال)?ظهر~|بعد الظهر|الغداء|العصر|عصرا',
      DayPart.evening: '(?:ال)?مساء~|المسايي~|العشاء|المغرب',
      DayPart.night: '(?:ال)?ليل~|الليليه|قبل النوم',
    },
    clock:
        r'(?:(?<![\u0621-\u064A])(?:الساعه|والساعه|في|عند|و) ?(?<h>\d{1,2})(?::(?<m>\d\d))?|(?<![\d:.,])(?<hh>\d{1,2})(?::(?<mm>\d\d))?(?= (?:صباحا|مساء|ظهرا|ليلا|في ال)))'
        r'(?![\d:.,]| ?(?:مل|مجم|ملغ|ميل|ميكرو|جرام|غرام|حب|قرص|اقراص|كبسول|قطر|كيس|مر|ايام|يوم|ساع|اسبوع|mg|ml))',
    clockWords: [
      (RegExp(r'(\d{1,2}) والنصف|(\d{1,2}) ونصف'), (m) => '${m[1] ?? m[2]}:30'),
      (RegExp(r'(\d{1,2}) والربع|(\d{1,2}) وربع'), (m) => '${m[1] ?? m[2]}:15'),
      (RegExp(r'(\d{1,2}) الا (?:ربع|الربع|ربعا)'), (m) => clockBefore(m[1]!, 15)),
      (RegExp(r'(\d+) فاصله (\d+)'), (m) => '${m[1]},${m[2]}'),
    ],
    glue: 'الساعه في عند من جرعه',
    strength: const {
      'mg': 'mg|مجم|ملغ|ملغم|ملي ?غرام~|ملل?ي? ?جرام~|ملليغرام~|ميلي ?غرام~|ميلي ?جرام~',
      'mcg': 'mcg|ميكرو ?غرام~|ميكرو ?جرام~',
      'g': 'g|غرام~|جرام~|غ',
      'UI': 'وحده|وحدات',
    },
    forms: const {
      MedForm.tablet: 'قرص~|اقراص|حبه|حبوب|حبتين|حبات',
      MedForm.capsule: 'كبسول~',
      MedForm.drops: 'قطره|قطرات',
      MedForm.sachet: 'كيس|اكياس',
      MedForm.ml: 'مل|ملليلتر~',
    },
    one: 'واحد|واحده|1',
    half: 'نصف',
    fillers:
        'و في من الي على علي عن مع لي ان اريد دواء الدواء دوايي ادويتي قائمه القايمه جديد جديده اسمه حبه حبوب قرص جرعه الجرعه الساعه والساعه صباحا مساء ظهرا '
        'ليلا كل يوم يوميا مره مرات الطبيب وصف اضف اضيف ضيف اضافه بعد قبل الاكل ملليغرام ملغ مجم mg من فضلك تناولت اخذت شربت ابتلعت لقد قد للتو اليوم الان هذه هذا كلها',
    vocabulary:
        'تناولت اخذت جرعه الجرعه الدواء الصباح المساء الظهر اضف ملليغرام اشعر بالتيبس حركات اراديه اختبار الرعاش الصوت الحلزون ارني التقرير للطبيب اخبر ابنتي '
        'النجده الغاء سوالا',
  );
}

// ---------------------------------------------------------------- 简体中文

Lexicon _zh() => Lexicon._(
  'zh',
  cues: const {
    Cue.greeting: '早上好|上午好|下午好|晚上好|晚安|你好|您好|请|谢谢',
    Cue.question: '(?:帮我)?(?:记(?:录|下来?|一下|住)?|写下来?|添加|保存|存)(?:一个|这个|个|一下)?(?:要)?(?:给医生的|问医生的)?问题(?:给|问|要问)?(?:我的)?(?:医生|大夫)?|(?:我)?有(?:一)?个问题(?:要|想)?(?:问|给)(?:我的)?(?:医生|大夫)|(?:提醒我|我想|我要|想|要)(?:问|咨询)(?:一下)?(?:我的)?(?:医生|大夫)|问(?:一下|问)?(?:我的)?(?:医生|大夫)|^ *(?:一个|新的)?(?:给|问)(?:医生|大夫)的(?:新)?问题 *\$',
    Cue.commands: '(?:我)?(?:可以|能|该)(?:对你)?(?:说|问)(?:些)?什么|你(?:会|能)(?:做)?(?:什么|些什么)|有(?:什么|哪些)命令',
    Cue.help: '救命|救救我|帮帮我|求助|(?:需要|要)(?:人)?(?:帮助|帮忙|救助)|(?:我|感觉|觉得|身体)(?:很|非常|有点|有些|好|身体|觉得|感觉)*(?:不舒服|难受|不太好|不好|头晕|要晕)|我(?:摔倒|跌倒|摔|跌)了?|(?:打|拨打|叫|拨)(?:一下|个)?(?:电话)?(?:给)?(?:120|112|110|救护车|急救|我女儿|我儿子|女儿|儿子|我老婆|我妻子|我丈夫|我老公|家人|家里)|(?:通知|告诉|联系|发消息给|发短信给)(?:一下)?(?:我的?)?(?:女儿|儿子|老婆|妻子|丈夫|老公|家人|家里人?|妈妈|爸爸|联系人)|给(?:我的?)?(?:女儿|儿子|老婆|妻子|丈夫|老公|家人|家里人?|妈妈|爸爸|联系人)(?:打|发)|(?:跟|和|与)(?:我的?)?(?:女儿|儿子|老婆|妻子|丈夫|老公|家人|妈妈|爸爸)(?:说|通|讲|聊)|(?:叫|找|打电话给)(?:一下)?(?:我的)?(?:医生|大夫)|急救|紧急|胸口?(?:痛|疼)|喘不(?:过|上)气|不能呼吸|无法呼吸',
    Cue.tooMuch: '(?:吃|服|用)(?:了)?(?:太多|很多|好多|多了|两次|2次|两遍|重复)|(?:多|重复|误)(?:吃|服)(?:了)?|过量|双倍',
    Cue.next: '(?:下一?(?:次|个|顿|剂)|接下来)(?:的)?(?:药|剂量|吃什么|该吃)?|(?:现在|今天|还)(?:要|该|有)(?:吃|服)?(?:什么|哪些|哪种)药|什么时候(?:该|要)?(?:吃|服)(?:药|下一)?|几点(?:该|要)?(?:吃|服)药',
    Cue.advice: '(?:能不能|可不可以|可以|能|应该|该不该|要不要|是否)(?:再|多|少|停|不|继续|现在)*(?:吃|服|加|减|停|跳过|换)(?!了)|(?:再|多)(?:吃|服)(?:一|1)(?:片|粒|次|颗)|(?:增加|减少|加大|降低|加倍|停掉?)(?:剂量|用药|药)|(?:吃|服)多少|忘(?:了|记)(?:吃|服)?|漏(?:吃|服)|怎么办',
    Cue.change: '(?:删除|删掉|去掉|修改|更改|改|换|移动|停止)(?:一下)?.{0,8}(?:药|剂量|时间|处方|治疗)|从(?:列表|清单)(?:中|里)?(?:删|去|移)',
    Cue.add: '添加|新增|加上|增加|加入|录入|新药|开了(?:新)?(?:药)?',
    Cue.schedule: r'(?:每天|每日|1天)(?:\d+次)?|每(?:隔)?\d+个?小时(?:1次)?|(?:连续|吃|服)?\d+(?:天|周|个月)(?!\d)',
    Cue.not: '没有?|不|未|别',
    Cue.notTaken: '(?:没有?|未|还没)(?:吃|服|用|喝)',
    Cue.take: '(?:吃|服|用|喝)(?:过|了|完|好)|(?<![该要能])(?:吃|服|用)药了|已(?:经)?(?:吃|服|用)|(?:吃|服)(?:过)?(?:早上|中午|晚上|睡前)的?药了|打勾|勾选|标记(?:为)?已服',
    Cue.state: '我的(?:感受|感觉|状态)|我(?:感觉|觉得)怎么样|(?:记录|记下)(?:一下)?(?:感受|感觉|状态)',
    Cue.dyskinesia: '不受控制|控制不(?:住|了)|不自主|不由自主|异动|无法控制|自己(?:乱)?动',
    Cue.off: '僵硬|发僵|僵|动(?:不了|弹不得)|不能动|走不(?:了|动)|冻结|卡住|关期|药效(?:过了|没了|消失|退了)|药(?:不|没)(?:起作用|管用|有效)|动作(?:很)?慢|OFF|off',
    Cue.on: '(?:我|感觉|觉得)(?:很|非常|挺|还|现在|感觉|觉得|好|更)*(?:好|不错|舒服|好多了|好转)|开期|活动自如|动作(?:很)?(?:灵活|自如)|药(?:起作用|有效|见效)了?',
    Cue.shaking: '发抖|颤抖|抖|震颤|手颤',
    Cue.report: '报告|PDF|pdf|总结|摘要',
    Cue.visit: '看(?:医生|病|诊)|就诊|复诊|门诊|(?:有)?什么变化|哪些变化|见医生|准备.{0,4}(?:医生|就诊)|(?:给|要问)医生(?:的)?(?:页面|问题)',
    Cue.test: '测试|测|检测|开始|做|打开|测量|评估|检查',
    Cue.tremor: '震颤|颤抖|抖动?|手抖',
    Cue.voice: '语音|声音|嗓音|说话|发音',
    Cue.spiral: '螺旋|画圈|画图',
    Cue.tapping: '敲击|手指|点击',
    Cue.today: '今天|今日|历史|记录|图表|这周|本周|趋势',
    Cue.medicines: '药物?|提醒|处方|用药|吃药',
    Cue.cancel: '取消|算了|停止?|关闭|没事|不用了|返回|退出',
    Cue.yes: '没错|是的?|对的?|好的?|可以|确认|确定|嗯|行|发送|勾选|全部|都是',
    Cue.no: '不是|不对|否|不好|不行|不要|不用|不|没有|取消|错了|错误|别的?|其他',
    Cue.ambulance: '112|120|110|救护车|急救',
    Cue.call: '打电话|拨打|呼叫|打给',
    Cue.send: '发送|发|短信|消息|通知|告诉',
  },
  parts: const {
    DayPart.morning: '早上|早晨|上午|早餐|早饭|清晨|今早|早',
    DayPart.noon: '中午|下午|午餐|午饭|午后',
    DayPart.evening: '晚上|傍晚|晚餐|晚饭|今晚|晚间',
    DayPart.night: '睡前|夜里|半夜|深夜|夜间',
  },
  clock: r'(?:(?<![\d:.,])(?<h>\d{1,2})(?<m>(?!))?(?=[点點时](?!\d))|(?<![\d:.,])(?<hh>\d{1,2}):(?<mm>\d\d))(?!\d)',
  clockWords: [
    (RegExp(r'(\d+)点(\d+)(?=毫克|微克|克|片|mg|毫升)'), (m) => '${m[1]}.${m[2]}'),
    (RegExp(r'(\d{1,2})[点點时]半'), (m) => '${m[1]}:30'),
    (RegExp(r'(\d{1,2})[点點时](?:(\d)刻)'), (m) => '${m[1]}:${m[2] == '3' ? '45' : '15'}'),
    (RegExp(r'(\d{1,2})[点點时](\d{1,2})分?(?!\d|毫克|mg|片|粒)'), (m) => '${m[1]}:${m[2]!.padLeft(2, '0')}'),
  ],
  glue: '的点钟整药在',
  strength: const {'mg': '毫克|mg', 'mcg': '微克|mcg', 'g': '克|g', 'UI': '单位'},
  forms: const {MedForm.tablet: '片|粒|颗', MedForm.capsule: '胶囊', MedForm.drops: '滴', MedForm.sachet: '袋|包', MedForm.ml: '毫升|ml'},
  one: '1',
  half: '半',
  fillers: '的 和 在 把 给 我 请 药 了 每 天 次 点 时 钟 一 个 新 要 想 加 上 吃 服 用 早 中 午 晚 到 列 表 名 叫 医 生 开 以 及 、 整 ， 物',
  vocabulary: '',
);

// ---------------------------------------------------------------- 日本語

Lexicon _ja() => Lexicon._(
  'ja',
  cues: const {
    Cue.greeting: 'おはようございます|おはよう|こんにちは|こんばんは|おやすみ|すみません|ありがとう',
    Cue.question: '(?:医師|医者|先生|主治医|担当医|お医者さん)(?:への?|に)(?:の)?(?:質問|聞きたい(?:こと)?|尋ねたい(?:こと)?)(?:を|が)?(?:メモ|記録|追加|ある|あります)?(?:して(?:ください)?)?|質問を(?:メモ|記録|追加|保存)(?:して(?:ください)?)?|(?:医師|医者|先生|主治医)に(?:聞いて|質問)',
    Cue.commands: '何(?:が|を)(?:できる|言える|言えば|話せ)|(?:どんな|使える)(?:コマンド|言葉)|使い方',
    Cue.help: '助けて|たすけて|助けが(?:必要|いる|ほしい|欲しい)|大丈夫(?:では|じゃ)(?:ない|ありません)|(?:具合|気分|体調|調子)が(?:とても|すごく)?(?:悪|わる)|苦しい|(?:転|ころ)(?:んだ|びました|んで)|倒れ(?:た|ました)|めまい|救急車|(?:119|112|110)(?:番)?(?:に|へ|を)?(?:電話|かけ|呼)?|(?:娘|息子|妻|夫|母|父|家族|連絡先|誰か)(?:に|を|へ)(?:知らせ|連絡|電話|伝え|呼)|(?:娘|息子|妻|夫|母|父|家族)と(?:話|はな)|(?:医師|医者|先生|お医者さん)(?:を呼|に電話)|緊急|胸が(?:痛|苦)|息が(?:でき|苦|吸え)|体調不良',
    Cue.tooMuch:
        '(?:飲み|のみ)(?:過ぎ|すぎ)|(?:たくさん|いっぱい)(?:飲|の)(?:んだ|んで|みました)|(?:2回|二回|二度|2度|多く|余分に|間違えて|まちがえて|倍)(?:も)?(?:飲|の)(?:んだ|んで|みました)|過剰|飲みすぎ',
    Cue.next: '次(?:の)?(?:薬|くすり|服用|分)|(?:今|今日)(?:は)?(?:何|どの薬|どれ)を?(?:飲|の)(?:む|め|み)|(?:いつ|何時に)(?:薬を)?(?:飲|の)(?:む|め|み)|何を飲めば',
    Cue.advice: '(?:飲|の)んで(?:も)?(?:いい|良い|大丈夫|よい)|もう(?:一|1)(?:錠|回|つ|度)|(?:増や|減ら|やめ|止め|飛ばし?|抜い?)(?:して|て|し)?(?:も)?(?:いい|良い|大丈夫|たい)|(?:どのくらい|どれくらい|何錠)(?:飲|の)|(?:飲|の)み忘れ|忘れ(?:た|ました)|どうすれば',
    Cue.change: '(?:薬|用量|時間|時刻|処方|量)(?:を|の.{0,6}を)(?:削除|消|変更|変え|修正|移動|増や|減ら|やめ|止め)|(?:リスト|一覧)から(?:削除|消|外)',
    Cue.add: '追加|登録|新しい(?:薬|くすり)|(?:処方|もらい?)(?:され|まし)',
    Cue.schedule: r'(?:1日|毎日)(?:\d+回)?|毎(?:朝|晩|食後)|\d+時間(?:おき|ごと|毎)(?:に)?|\d+(?:日間|週間)',
    Cue.not: 'ない|ません|なかった|まだ',
    Cue.notTaken: '(?:飲|の)(?:んでいません|んでいない|んでない|んでません|みませんでした)|まだ(?:飲|の)',
    Cue.take: '(?:飲|の)(?:みました|んだ|んで(?:い|き)|み終わ|んどいた)|服用(?:しました|した|済み?)|チェック(?:して|を)|記録して',
    Cue.state: '(?:今の|自分の)?(?:調子|気分|状態|体調)を(?:記録|メモ|入力|伝え)',
    Cue.dyskinesia: '勝手に(?:動|うご)|不随意|ジスキネジア|(?:コントロール|制御)(?:が)?でき(?:ない|ません)|止められない(?:動き)?|意思に反して',
    Cue.off: 'こわば|強張|固(?:い|ま)|かた(?:い|まっ)|動け(?:ない|ません)|動(?:かない|きにくい|きづらい)|歩け(?:ない|ません)|すくみ|オフ|薬が切れ|効(?:かない|いていない|果が切れ)|(?:off|OFF)',
    Cue.on: '大丈夫(?!で?すか)|(?:調子|気分|具合|体調)(?:が|は)(?:とても|すごく)?(?:いい|良い|よい|良く|よく)|元気|よく動け|楽に動け|オン(?:です|状態)|薬が効い(?:て(?:い)?る|た|てき)',
    Cue.shaking: '震え|ふるえ|震戦|振戦',
    Cue.report: 'レポート|報告(?:書)?|PDF|pdf|まとめ',
    Cue.visit: '診察|受診|通院|(?:何が|どう)変わ|先生に(?:見せ|会)|病院(?:に|へ)行',
    Cue.test: 'テスト|検査|測|はかっ|始め|開始|開いて|チェック',
    Cue.tremor: '震え|ふるえ|振戦|震戦',
    Cue.voice: '声|音声|こえ|発声|話し',
    Cue.spiral: 'らせん|螺旋|渦巻|描',
    Cue.tapping: 'タッピング|指|タップ',
    Cue.today: '今日|本日|履歴|きょう|グラフ|今週|記録|様子',
    Cue.medicines: '薬|くすり|リマインダー|処方|服薬',
    Cue.cancel: 'キャンセル|取り?消|やめ|中止|閉じ|戻|何でもない|もういい',
    Cue.yes: 'はい|うん|ええ|そう(?:です)?|お願い|オーケー|OK|ok|いいです|いいよ|正しい|送って|送信|全部|両方',
    Cue.no: 'いいえ|いや|どれでもない|どれも|違|ちが|やめ|キャンセル|だめ|いらない|しない|別の|ほか',
    Cue.ambulance: '112|119|110|救急車',
    Cue.call: '電話|かけて|呼んで',
    Cue.send: '送|メッセージ|知らせ|連絡|伝え',
  },
  parts: const {
    DayPart.morning: '朝食?|午前|けさ|今朝|モーニング',
    DayPart.noon: '昼食?|お昼|午後|正午|ひる',
    DayPart.evening: '夕方|夕食?|晩|夜(?!中)|よる',
    DayPart.night: '寝る前|就寝前?|深夜|夜中|ねるまえ',
  },
  clock: r'(?:(?<![\d:.,])(?<h>\d{1,2})(?<m>(?!))?(?=時(?!間|\d))|(?<![\d:.,])(?<hh>\d{1,2}):(?<mm>\d\d))(?!\d)',
  clockWords: [
    (RegExp(r'(\d+)(?:点|てん)(\d+)(?=ミリ|mg|マイクロ|グラム)'), (m) => '${m[1]}.${m[2]}'),
    (RegExp(r'(\d{1,2})時半'), (m) => '${m[1]}:30'),
    (RegExp(r'(\d{1,2})時(\d{1,2})分'), (m) => '${m[1]}:${m[2]!.padLeft(2, '0')}'),
  ],
  glue: 'の時に、',
  strength: const {'mg': 'ミリグラム|ミリ|mg', 'mcg': 'マイクログラム|mcg', 'g': 'グラム|g', 'UI': '単位'},
  forms: const {MedForm.tablet: '錠|粒', MedForm.capsule: 'カプセル', MedForm.drops: '滴', MedForm.sachet: '包|袋', MedForm.ml: 'ミリリットル|ml'},
  one: '1',
  half: '半',
  fillers: 'を に と の は が も へ で 薬 毎 日 回 時 新 し い 追 加 登 録 朝 昼 夕 夜 晩 分 錠 ください して',
  vocabulary: '',
);
