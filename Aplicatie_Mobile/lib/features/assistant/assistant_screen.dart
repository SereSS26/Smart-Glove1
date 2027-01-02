import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app.dart';
import '../../core/format.dart';
import '../../core/glove_source.dart';
import '../../core/tests.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/emergency_contact.dart';
import '../../data/medications.dart';
import '../../data/motor_state.dart';
import '../../data/prescription_parser.dart';
import '../../l10n/messages.dart';
import '../../services/assistant/command_parser.dart';
import '../../services/assistant/dose_finder.dart';
import '../../services/assistant/speech_input.dart';
import '../../services/assistant/spoken_text.dart';
import '../../services/feedback.dart';
import '../../services/history_stats.dart';
import '../../services/phone_settings.dart';
import '../../services/share_origin.dart';
import '../../state/assistant_providers.dart';
import '../../state/hold.dart';
import '../../state/motor_state_provider.dart';
import '../../state/providers.dart';
import '../../state/reminder_providers.dart';
import '../../state/visit_providers.dart';
import '../connect/connect_screen.dart';
import '../consultation/consultation_screen.dart';
import '../history/history_screen.dart';
import '../medications/review_medications_screen.dart';
import '../reminders/medication_form.dart';
import '../reminders/reminders_screen.dart';
import '../settings/emergency_contact_screen.dart';
import '../summary/summary_data.dart';
import '../tests/spiral_test_screen.dart';
import '../tests/test_picker_screen.dart';
import '../tests/test_runner_screen.dart';
import '../tests/voice_test_screen.dart';
import 'assistant_widgets.dart';

enum _Phase { rest, listening, speaking }

/// Ce răspuns așteaptă asistentul. Orice altă comandă spusă în loc e ascultată și ea.
enum _Expect { command, yesNo, times, medicine, dose, question, help, countdown }

/// O replică a asistentului: ce spune, ce se poate apăsa și ce face cu răspunsul rostit.
class _Turn {
  const _Turn(
    this.message, {
    this.detail = '',
    this.tone = AssistantTone.plain,
    this.options = const [],
    this.expect = _Expect.command,
    this.yes,
    this.no,
    this.answer,
    this.list = false,
  });

  final String message;
  final String detail;
  final AssistantTone tone;
  final List<AssistantOption> options;
  final _Expect expect;
  final VoidCallback? yes, no;

  /// Întoarce fals dacă răspunsul nu s-a înțeles.
  final bool Function(String heard)? answer;

  /// Arată sub replică și lista cu tot ce se poate cere.
  final bool list;
}

/// Asistentul: o apăsare, o propoziție, un răspuns. Nu salvează niciun medicament singur, nu dă sfaturi despre doză
/// și nu trimite nimic fără o confirmare. Tot ce se poate spune se poate și apăsa sau scrie.
class AssistantScreen extends ConsumerStatefulWidget {
  const AssistantScreen({super.key, this.listen = false});

  /// Deschis din butonul mare: ascultă imediat, fără încă o apăsare.
  final bool listen;

  @override
  ConsumerState<AssistantScreen> createState() => _AssistantScreenState();
}

class _AssistantScreenState extends ConsumerState<AssistantScreen> {
  static const _countdownSeconds = 5;

  late final SpeechInput _speech;
  late final AppLifecycleListener _lifecycle;
  final _typed = TextEditingController();
  final _scroll = ScrollController();
  Timer? _timer;
  int _left = 0;

  _Phase _phase = _Phase.rest;
  _Turn? _turn;

  /// Ce se aude acum și ce s-a auzit la ultima propoziție.
  String _live = '', _heard = '';
  double _level = 0;
  int _misses = 0;
  bool _typing = false;

  /// Cine vorbește primește răspuns cu voce și e ascultat mai departe; cine scrie sau apasă, nu.
  bool _byVoice = false;

  /// Crește la fiecare acțiune: ce a rămas din cea veche nu mai schimbă ecranul.
  int _run = 0;

  String get _language => UiMessages.language;

  @override
  void initState() {
    super.initState();
    _speech = ref.hold(speechInputProvider);
    ref
      ..hold(assistantVoiceProvider)
      ..hold(remindersDataProvider);
    _lifecycle = AppLifecycleListener(onHide: _rest);
    if (widget.listen) WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? _listen() : null);
  }

  @override
  void dispose() {
    _run++;
    _timer?.cancel();
    // Numai ascultarea lui: un ecran nou, deschis repede după acesta, poate asculta deja.
    if (_phase == _Phase.listening) unawaited(_speech.cancel());
    _lifecycle.dispose();
    _typed.dispose();
    _scroll.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------ Ascultă și răspunde

  /// Se oprește tot ce era în curs: vocea, microfonul, numărătoarea.
  int _interrupt() {
    _timer?.cancel();
    _left = 0;
    unawaited(ref.read(assistantVoiceProvider).stop());
    unawaited(_speech.cancel());
    return ++_run;
  }

  void _rest() {
    if (!mounted) return;
    _interrupt();
    setState(() => _phase = _Phase.rest);
  }

  Future<void> _micPressed() async {
    if (_phase == _Phase.listening) return _speech.finish();
    final shown = _turn;
    // O replică la care nu se așteaptă răspuns nu mai are rost pe ecran când omul cere altceva.
    if (shown?.expect == _Expect.command) setState(() => _turn = null);
    await _listen(shown);
  }

  /// [shown]: replica de pe ecran când s-a apăsat microfonul.
  Future<void> _listen([_Turn? shown]) async {
    final waiting = shown ?? _turn;
    final run = _interrupt();
    if (!await _allowedToListen() || !mounted || run != _run) return;
    Haptics.medium();
    setState(() {
      _phase = _Phase.listening;
      _live = '';
      _level = 0;
      _typing = false;
    });
    final speech = await _speech.listen(
      language: _language,
      dictation: waiting?.expect == _Expect.question,
      onText: (text) {
        if (mounted && run == _run) setState(() => _live = text);
      },
      onLevel: (level) {
        if (mounted && run == _run) setState(() => _level = level);
      },
    );
    if (!mounted || run != _run) return;
    setState(() => _phase = _Phase.rest);
    if (speech.issue case final issue?) return _onIssue(issue, waiting);
    _byVoice = true;
    await _understand(speech.heard, waiting);
  }

  void _onIssue(SpeechIssue issue, _Turn? waiting) {
    // La „Ești bine?” butoanele de ajutor rămân pe ecran, orice s-ar întâmpla cu microfonul.
    if (waiting?.expect == _Expect.help) {
      setState(() => _turn = waiting);
      return;
    }
    final type = AssistantOption(tr('Scriu'), Symbols.keyboard_rounded, _startTyping);
    switch (issue) {
      case SpeechIssue.silence:
        _misses++;
        _show(
          _Turn(
            tr('Nu am auzit nimic.'),
            detail: _misses > 1 ? tr('Alege de mai jos ce vrei să fac.') : tr('Apasă microfonul și vorbește mai aproape de telefon.'),
            list: true,
          ),
        );
      case SpeechIssue.blocked:
        _show(
          _Turn(
            tr('Nu am acces la microfon.'),
            detail: tr('Permite microfonul și recunoașterea vorbirii, apoi apasă din nou.'),
            tone: AssistantTone.warning,
            options: [
              if (!kIsWeb) AssistantOption(tr('Deschide Setările'), Symbols.settings_rounded, ref.read(phoneSettingsProvider).openApp),
              type,
            ],
            list: true,
          ),
        );
      case SpeechIssue.unavailable:
        _show(
          _Turn(
            tr('Pe acest dispozitiv nu există dictare în limba aplicației.'),
            detail: tr('Scrie ce ai nevoie sau alege de mai jos.'),
            options: [type],
            list: true,
          ),
        );
      case SpeechIssue.offline:
        _show(
          _Turn(
            tr('Dictarea are nevoie de internet.'),
            detail: tr('Scrie ce ai nevoie sau alege de mai jos.'),
            options: [type],
            list: true,
          ),
        );
      case SpeechIssue.failed:
        _show(
          _Turn(tr('Microfonul nu a pornit.'), detail: tr('Mai încearcă o dată, scrie sau alege de mai jos.'), options: [type], list: true),
        );
    }
  }

  void _startTyping() {
    _interrupt();
    setState(() {
      _phase = _Phase.rest;
      _typing = true;
    });
  }

  void _sendTyped() {
    final text = _typed.text.trim();
    if (text.isEmpty) return;
    _typed.clear();
    _interrupt();
    FocusManager.instance.primaryFocus?.unfocus();
    _byVoice = false;
    unawaited(_understand([text], _turn));
  }

  /// O apăsare pe ecran: răspunsul vine în scris, fără voce și fără microfon.
  void _tapped(VoidCallback action) {
    Haptics.light();
    _interrupt();
    setState(() => _phase = _Phase.rest);
    _byVoice = false;
    action();
  }

  /// [heard] are întâi varianta preferată a dictării; se ia prima care înseamnă ceva.
  Future<void> _understand(List<String> heard, _Turn? waiting) async {
    final run = _run;
    setState(() => _heard = heard.first);
    final names = await _medicineNames();
    if (!mounted || run != _run) return;
    final commands = [for (final h in heard) parseCommand(h, language: _language, medicines: names)];
    // O întrebare pentru medic poate conține orice cuvinte; „am nevoie de ajutor” sau „anulează”, spuse singure, rămân
    // comenzi. În chineză și japoneză, un semn ține loc de vreo trei litere.
    final length = heard.first.trim().length * (_language == 'zh' || _language == 'ja' ? 3 : 1);
    final question = waiting?.expect == _Expect.question && length > 22;
    // Cererea de ajutor trece înaintea oricărei întrebări.
    if (!question && commands.any((c) => c is CallForHelp) && waiting?.expect != _Expect.help) return _help();
    final press = question ? null : heard.map((h) => _onScreen(h, waiting)).nonNulls.firstOrNull;
    if (press != null) {
      _misses = 0;
      return press();
    }
    if (length <= 14 && waiting != null && waiting.expect != _Expect.help && commands.any((c) => c is CancelCommand)) return _cancelled();
    switch (waiting?.expect) {
      case _Expect.yesNo || _Expect.countdown:
        for (final h in heard) {
          if (parseYesNo(h, language: _language) case final agreed?) return (agreed ? waiting!.yes : waiting!.no)?.call();
        }
      case _Expect.times || _Expect.medicine || _Expect.dose || _Expect.question || _Expect.help:
        if (heard.any(waiting!.answer!)) return;
      case _Expect.command || null:
    }
    final command = commands.firstWhere((c) => c is! NotUnderstood, orElse: () => const NotUnderstood());
    if (command is NotUnderstood) return _notUnderstood(waiting);
    _misses = 0;
    _do(command);
  }

  /// Ce scrie pe un buton sau pe un rând din listă se poate și spune.
  VoidCallback? _onScreen(String heard, _Turn? turn) {
    bool said(String label) => similarity(foldSpeech(heard).trim(), foldSpeech(label).trim()) > 0.85;
    return turn?.options.where((o) => said(o.label)).firstOrNull?.run ??
        switch (AssistantExample.values.where((e) => said(e.title)).firstOrNull) {
          final example? when turn == null || turn.list => () => _example(example),
          _ => null,
        };
  }

  void _notUnderstood(_Turn? waiting) {
    _misses++;
    final heard = tr('Am auzit: „{0}”', [_heard]);
    // O întrebare la care nu s-a înțeles răspunsul rămâne pe ecran, cu butoanele ei.
    if (waiting != null && waiting.expect != _Expect.command) {
      final again = waiting.expect == _Expect.yesNo ? tr('Spune „da” sau „nu”, ori apasă.') : tr('Mai spune o dată, te rog.');
      setState(() => _turn = waiting);
      if (_misses < 3) unawaited(_speakThenListen(again, _run));
      return;
    }
    if (_misses < 2) {
      _show(_Turn(tr('Nu am înțeles. Mai spune o dată, te rog.'), detail: heard, list: true), listenAgain: true);
    } else {
      _show(_Turn(tr('Alege de mai jos ce vrei să fac.'), detail: heard, list: true));
    }
  }

  /// Arată replica, o spune și, dacă așteaptă un răspuns de la cineva care vorbește, ascultă din nou.
  void _show(_Turn turn, {bool listenAgain = false}) {
    if (!mounted) return;
    final run = ++_run;
    setState(() {
      _turn = turn;
      _phase = _Phase.rest;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
    final speech = [turn.message, turn.detail].where((s) => s.isNotEmpty).join(' ');
    final listens = listenAgain || turn.expect != _Expect.command && turn.expect != _Expect.countdown;
    unawaited(listens ? _speakThenListen(speech, run) : _speak(speech));
  }

  Future<void> _speak(String text) async {
    // Cititorul de ecran spune el replica; două voci deodată nu se înțeleg.
    if (!_byVoice || MediaQuery.accessibleNavigationOf(context)) return;
    final run = _run;
    setState(() => _phase = _Phase.speaking);
    await ref.read(assistantVoiceProvider).say(text, wait: true);
    if (mounted && run == _run) setState(() => _phase = _Phase.rest);
  }

  Future<void> _speakThenListen(String text, int run) async {
    await _speak(text);
    if (mounted && run == _run && _byVoice && !MediaQuery.accessibleNavigationOf(context)) await _listen();
  }

  Future<bool> _allowedToListen() async {
    final consent = ref.read(dictationConsentProvider.notifier);
    if (ref.read(dictationConsentProvider) ?? false) return true;
    final allowed = await askDictationConsent(context);
    if (allowed == null || !mounted) return false;
    await consent.set(allowed);
    if (!allowed && mounted) setState(() => _typing = true);
    return allowed;
  }

  /// Numele din lista omului; fără ele (baza nu se poate citi), comenzile tot se înțeleg.
  Future<List<String>> _medicineNames() async {
    try {
      return [for (final m in (await ref.read(remindersDataProvider.future)).meds) m.name];
    } catch (_) {
      return const [];
    }
  }

  // ------------------------------------------------------------ Comenzile

  void _do(SpokenCommand command) {
    switch (command) {
      case TakeDose():
        unawaited(_guarded(() => _takeDose(command)));
      case DoseNotTaken():
        _show(_Turn(tr('Bine, nu bifez nimic.'), options: [_seeDoses]));
      case AddMedicine():
        unawaited(_guarded(() => _addMedicine(command)));
      case ChangeMedicine():
        _show(
          _Turn(
            tr('Un medicament se schimbă și se șterge numai de pe ecran, ca să nu greșim.'),
            options: [AssistantOption(tr('Deschide medicamentele'), Symbols.medication_rounded, _openMedicines, primary: true)],
          ),
        );
      case NoteState(:final kind):
        kind == null ? _askState() : _noteState(kind);
      case Shaking():
        _show(
          _Turn(
            tr('Vrei să notez starea sau să măsurăm tremorul?'),
            options: [
              AssistantOption(MotorStateKind.off.label, Symbols.pause_circle_rounded, () => _noteState(MotorStateKind.off)),
              AssistantOption(tr('Începe testul de tremor'), Symbols.ecg_heart_rounded, () => _openTest(SpokenTest.tremor)),
            ],
          ),
          listenAgain: true,
        );
      case OpenTest(:final test):
        _openTest(test);
      case OpenPage(page: SpokenPage.today):
        ref.read(historyViewProvider.notifier).show(Period.day);
        _goTab(Tabs.history);
      case OpenPage(page: SpokenPage.medicines):
        _openMedicines();
      case OpenPage(page: SpokenPage.visit):
        _open(const ConsultationScreen());
      case OpenPage(page: SpokenPage.report):
        unawaited(_report());
      case NextDose():
        unawaited(_guarded(_nextDose));
      case DoseAdvice(:final tooMuch):
        unawaited(_guarded(() => _noAdvice(tooMuch: tooMuch)));
      case CallForHelp():
        _help();
      case NoteQuestion(:final text):
        unawaited(_guarded(() => _question(text)));
      case ListCommands():
        _show(_Turn(tr('Poți spune oricare dintre propozițiile de mai jos.'), list: true));
      case CancelCommand():
        _cancelled();
      case NotUnderstood():
        break;
    }
  }

  void _cancelled() => _show(_Turn(tr('Bine, am renunțat.'), list: true));

  /// O eroare la citire sau la scriere se spune, nu lasă ecranul fără răspuns.
  Future<void> _guarded(Future<void> Function() action) async {
    try {
      await action();
    } catch (_) {
      _show(_Turn(tr('Nu am putut salva. Încearcă din nou.'), tone: AssistantTone.warning));
    }
  }

  void _open(Widget screen) => Navigator.of(context).pushReplacement(MaterialPageRoute<void>(builder: (_) => screen));

  /// Un ecran din care omul se întoarce la asistent.
  Future<void> _visit(Widget screen) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));
    if (mounted) setState(() => _turn = null);
  }

  void _goTab(int tab) {
    ref.read(patientTabProvider.notifier).go(tab);
    Navigator.of(context).popUntil((r) => r.isFirst);
  }

  void _openMedicines() => _open(const RemindersScreen());

  AssistantOption get _seeDoses => AssistantOption(tr('Vezi dozele de azi'), Symbols.medication_rounded, () {
    ref.read(summaryTopicProvider.notifier).open(SummaryTopic.doses);
    _goTab(Tabs.summary);
  });

  // Dozele

  Future<List<PlanEntry>> _plan(DateTime now) async => (await ref.read(remindersDataProvider.future)).plan(now);

  String _title(PlanEntry e) => latin(e.med!.title);
  String _titles(List<PlanEntry> doses) => doses.map(_title).join(', ');

  Future<void> _takeDose(TakeDose said) async {
    final now = DateTime.now();
    switch (findDose(said, await _plan(now), now)) {
      case NoDoseToday():
        _show(_Turn(tr('Azi nu ai nicio doză în program.'), options: [_seeDoses]));
      case DoseDone(:final doses):
        final done = doses.map((d) => '${_title(d)} · ${d.time}').join(', ');
        _show(_Turn(tr('E deja bifat: {0}.', [done]), tone: AssistantTone.done, options: [_seeDoses]));
      case DoseChoice(:final slots, :final unknown):
        _chooseDose(slots, unknown: unknown);
      case DoseFound(:final doses, :final early):
        await _askDose(doses, early: early != null);
    }
  }

  Future<void> _askDose(List<PlanEntry> doses, {bool early = false}) async {
    final time = doses.first.time;
    final others = doseSlots([
      for (final e in await _plan(DateTime.now()))
        if (e.isDose && e.status != PlanStatus.done && !doses.any((d) => d.med!.id == e.med!.id && d.at == e.at)) e,
    ]);
    void yes() => unawaited(_guarded(() => _tick(doses)));
    void no() => others.isEmpty ? _show(_Turn(tr('Bine, nu bifez nimic.'), options: [_seeDoses])) : _chooseDose(others);
    _show(
      _Turn(
        early ? tr('{0} e abia la ora {1}. Bifez totuși?', [_titles(doses), time]) : tr('{0}, ora {1}. Bifez?', [_titles(doses), time]),
        tone: early ? AssistantTone.warning : AssistantTone.plain,
        expect: _Expect.yesNo,
        yes: yes,
        no: no,
        options: [
          AssistantOption(doses.length > 1 ? tr('Da, pe toate') : tr('Da'), Symbols.check_rounded, yes, primary: true),
          if (doses.length > 1)
            for (final d in doses)
              AssistantOption(tr('Numai {0}', [_title(d)]), Symbols.medication_rounded, () => _guarded(() => _tick([d]))),
          AssistantOption(tr('Nu'), Symbols.close_rounded, no),
        ],
      ),
    );
  }

  void _chooseDose(List<List<PlanEntry>> slots, {String unknown = ''}) {
    void none() => _show(_Turn(tr('Bine, nu bifez nimic.')));
    _show(
      _Turn(
        unknown.isEmpty ? tr('Ce doză ai luat?') : tr('Nu găsesc „{0}” printre dozele de azi. Ce ai luat?', [unknown]),
        expect: _Expect.dose,
        answer: (heard) {
          final said = parseDose(heard, language: _language);
          final now = DateTime.now();
          final match = findDose(said, [for (final s in slots) ...s], now);
          if (match is DoseFound && (said.part != null || said.time != null || said.name.isNotEmpty)) {
            unawaited(_guarded(() => _askDose(match.doses, early: match.early != null)));
            return true;
          }
          if (parseYesNo(heard, language: _language) != false) return false;
          none();
          return true;
        },
        options: [
          for (final slot in slots)
            AssistantOption('${slot.first.time} · ${_titles(slot)}', Symbols.medication_rounded, () => _guarded(() => _askDose(slot))),
          AssistantOption(tr('Niciuna'), Symbols.close_rounded, none),
        ],
      ),
    );
  }

  Future<void> _tick(List<PlanEntry> doses) async {
    final actions = ref.read(remindersActionsProvider);
    for (final d in doses) {
      await actions.markTaken(d.med!, d.at);
    }
    _misses = 0;
    _show(
      _Turn(
        tr('Am bifat {0}, ora {1}.', [_titles(doses), doses.first.time]),
        tone: AssistantTone.done,
        options: [
          AssistantOption(
            tr('Anulează bifa'),
            Symbols.undo_rounded,
            () => _guarded(() async {
              for (final d in doses) {
                await actions.undo(d.med!, d.at);
              }
              _show(_Turn(tr('Am scos bifa.')));
            }),
          ),
          _seeDoses,
        ],
      ),
    );
  }

  Future<void> _nextDose() async {
    final (:now, :next) = nextDoses(await _plan(DateTime.now()));
    if (now.isNotEmpty) {
      final slot = doseSlots(now).last;
      _show(
        _Turn(
          tr('De luat: {0}, ora {1}.', [_titles(slot), slot.first.time]),
          detail: slot.map((e) => e.med!.doseLong).toSet().join(', '),
          options: [AssistantOption(tr('Am luat'), Symbols.check_rounded, () => _guarded(() => _askDose(slot)), primary: true), _seeDoses],
        ),
      );
    } else if (next.isNotEmpty) {
      _show(
        _Turn(
          tr('Urmează {0}, la ora {1}.', [_titles(next), next.first.time]),
          detail: next.map((e) => e.med!.doseLong).toSet().join(', '),
          options: [_seeDoses],
        ),
      );
    } else {
      _show(_Turn(tr('Azi nu mai ai nicio doză de luat.'), tone: AssistantTone.done, options: [_seeDoses]));
    }
  }

  /// „Pot să mai iau una?” Se răspunde doar cu ce scrie în program, niciodată cu un sfat.
  Future<void> _noAdvice({required bool tooMuch}) async {
    final asked = _heard;
    final note = AssistantOption(tr('Notează întrebarea pentru medic'), Symbols.help_rounded, () => _guarded(() => _question(asked)));
    if (tooMuch) {
      return _show(
        _Turn(
          tr('Dacă ai luat mai mult decât scrie pe rețetă, sună acum medicul, farmacistul sau 112.'),
          tone: AssistantTone.danger,
          options: [
            AssistantOption(tr('Sună la 112'), Symbols.call_rounded, () => _dial('112'), danger: true),
            AssistantOption(tr('Am nevoie de ajutor'), Symbols.emergency_rounded, _help),
          ],
        ),
      );
    }
    final next = nextDoses(await _plan(DateTime.now())).next;
    _show(
      _Turn(
        tr('Despre doză nu pot da sfaturi. Întreabă medicul sau farmacistul.'),
        detail: next.isEmpty ? '' : tr('În program urmează {0}, la ora {1}.', [_titles(next), next.first.time]),
        tone: AssistantTone.warning,
        options: [note, _seeDoses],
      ),
    );
  }

  // Un medicament nou

  /// [partial]: ce s-a spus deja, înainte de numele sau de orele cerute acum.
  Future<void> _addMedicine(AddMedicine? said, {bool known = false}) async {
    final med = said?.med;
    final onScreen = AssistantOption(tr('Completez pe ecran'), Symbols.edit_rounded, () => _visit(const MedicationEditScreen()));
    if (med == null || med.name.isEmpty) {
      return _show(
        _Turn(
          tr('Spune numele, miligramele și orele.'),
          detail: tr('De exemplu: „Levodopa 250 miligrame, la 8 și la 20”.'),
          expect: _Expect.medicine,
          answer: (heard) {
            final names = ref.read(remindersDataProvider).value?.meds.map((m) => m.name) ?? const <String>[];
            final more = parseMedicine(heard, language: _language, medicines: names);
            if (more.med.name.isEmpty) return false;
            // „Arată-mi ziua de azi” nu e un medicament: omul a trecut la altceva.
            final other = parseCommand(heard, language: _language, medicines: names);
            final named = other is AddMedicine || other is NotUnderstood || more.med.strength.isNotEmpty || more.med.times.isNotEmpty;
            if (!named) return false;
            if (med != null) _fill(more.med, med);
            unawaited(_guarded(() => _addMedicine(more)));
            return true;
          },
          options: [if (!_byVoice) AssistantOption(tr('Vorbesc'), Symbols.mic_rounded, _listen, primary: true, keepsVoice: true), onScreen],
        ),
      );
    }
    final data = await ref.read(remindersDataProvider.future);
    final listed = known ? null : data.meds.where((m) => m.name == said!.alike.firstOrNull).firstOrNull;
    if (listed != null) {
      void change() => _visit(MedicationEditScreen(medication: listed));
      void add() => unawaited(_guarded(() => _addMedicine(said, known: true)));
      return _show(
        _Turn(
          tr('În listă ai deja {0}, la {1}. Îl deschid pe acesta?', [latin(listed.title), listed.times.join(', ')]),
          expect: _Expect.yesNo,
          yes: change,
          no: add,
          options: [
            AssistantOption(tr('Da, deschide-l'), Symbols.edit_rounded, change, primary: true),
            AssistantOption(tr('Nu, adaug unul nou'), Symbols.add_rounded, add),
          ],
        ),
      );
    }
    if (med.times.isEmpty && med.uncertain.contains('times')) {
      return _show(
        _Turn(
          tr('{0}: la ce oră îl iei?', [
            latin([med.name, med.strength].where((s) => s.isNotEmpty).join(' ')),
          ]),
          detail: tr('De exemplu: „la 8 și la 20”.'),
          expect: _Expect.times,
          answer: (heard) {
            final (:times, :clear) = parseTimes(heard, language: _language);
            if (times.isEmpty) return false;
            med
              ..times = times
              ..source = '${med.source} · $heard';
            // „La două”, spus singur, poate fi noaptea sau după-amiaza: ora se alege pe ecran.
            if (clear) med.uncertain.remove('times');
            unawaited(_review(med));
            return true;
          },
          options: [AssistantOption(tr('Aleg ora pe ecran'), Symbols.schedule_rounded, () => _review(med), primary: true)],
        ),
      );
    }
    await _review(med);
  }

  /// Ce s-a spus prima dată completează răspunsul de acum.
  void _fill(ParsedMed med, ParsedMed before) {
    if (med.strength.isEmpty) med.strength = before.strength;
    if (med.times.isEmpty && before.times.isNotEmpty) {
      med
        ..times = before.times
        ..uncertain.remove('times');
    }
    med.source = '${before.source} · ${med.source}';
  }

  /// Tot ce s-a înțeles se citește cu voce tare și se pune pe ecran. De acolo se salvează, numai cu mâna.
  Future<void> _review(ParsedMed med) async {
    // „2 5 0 mg”: cifrele rostite pe rând se confundă mai greu decât „două sute cincizeci”.
    final strength = med.strength.replaceAllMapped(RegExp(r'\d{3,}'), (m) => m[0]!.split('').join(' '));
    final heard = [med.name, strength, if (!med.uncertain.contains('times')) med.times.join(', ')].where((s) => s.isNotEmpty).join(', ');
    unawaited(_speak(tr('Am înțeles: {0}. Verifică pe ecran cu rețeta și apasă Salvează.', [heard])));
    await _visit(ReviewMedicationsScreen(found: [med], dictated: true));
  }

  // Starea

  void _askState() => _show(
    _Turn(
      tr('Cum te simți acum?'),
      options: [
        for (final (kind, icon) in const [
          (MotorStateKind.on, Symbols.check_circle_rounded),
          (MotorStateKind.off, Symbols.pause_circle_rounded),
          (MotorStateKind.dyskinesia, Symbols.waves_rounded),
        ])
          AssistantOption(kind.label, icon, () => _noteState(kind)),
      ],
    ),
    listenAgain: true,
  );

  void _noteState(MotorStateKind kind) {
    void save() => unawaited(
      _guarded(() async {
        _timer?.cancel();
        await ref.read(motorStateProvider.notifier).log(kind);
        _misses = 0;
        _show(_Turn(tr('Am notat: {0}.', [kind.label]), tone: AssistantTone.done, list: true));
      }),
    );
    _show(
      _Turn(
        tr('Notez: {0}.', [kind.label]),
        expect: _Expect.countdown,
        yes: save,
        no: _cancelled,
        options: [
          AssistantOption(tr('Anulează'), Symbols.close_rounded, _cancelled, primary: true),
          AssistantOption(tr('Salvează acum'), Symbols.check_rounded, save),
        ],
      ),
    );
    final run = _run;
    setState(() => _left = _countdownSeconds);
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      // Cât se citește starea, numărătoarea stă pe loc.
      if (_phase == _Phase.speaking) return;
      if (!mounted || run != _run) return timer.cancel();
      setState(() => _left--);
      if (_left == 0) save();
    });
  }

  // Testele și paginile

  void _openTest(SpokenTest? test) {
    final connected = ref.read(connectionProvider) == GloveConnection.connected && !ref.read(liveProvider).stale;
    final screen = switch (test) {
      null => const TestPickerScreen(),
      SpokenTest.voice => const VoiceTestScreen(),
      SpokenTest.spiral => const SpiralTestScreen(),
      SpokenTest.tapping => TestRunnerScreen(tests: [ref.read(tappingTestProvider)]),
      SpokenTest.tremor => connected ? const TestRunnerScreen(tests: TestKind.assessment) : null,
    };
    if (screen != null) return _open(screen);
    _show(
      _Turn(
        tr('Pentru testul de tremor ai nevoie de mănușă.'),
        detail: tr('Doar cu telefonul poți face unul dintre acestea:'),
        options: [
          AssistantOption(tr('Test vocal'), Symbols.mic_rounded, () => _openTest(SpokenTest.voice)),
          AssistantOption(TestKind.spiral.title, Symbols.gesture_rounded, () => _openTest(SpokenTest.spiral)),
          AssistantOption(TestKind.tappingScreen.title, Symbols.touch_app_rounded, () => _openTest(SpokenTest.tapping)),
          AssistantOption(tr('Conectează mănușa'), Symbols.bluetooth_rounded, () => _open(const ConnectScreen())),
        ],
      ),
    );
  }

  Future<void> _report() async {
    _show(_Turn(tr('Pregătesc pagina pentru medic…')));
    await openVisitReport(context, ref);
    if (mounted) setState(() => _turn = null);
  }

  // Întrebările pentru medic

  Future<void> _question(String text) async {
    if (text.isEmpty) {
      return _show(
        _Turn(
          tr('Spune întrebarea.'),
          expect: _Expect.question,
          answer: (heard) {
            // „Notează o întrebare: …”, spus din nou, nu intră în text.
            final again = parseCommand(heard, language: _language);
            final text = again is NoteQuestion ? again.text : heard;
            if (text.trim().isEmpty) return false;
            unawaited(_guarded(() => _question(text)));
            return true;
          },
          options: [
            if (!_byVoice) AssistantOption(tr('Vorbesc'), Symbols.mic_rounded, _listen, primary: true, keepsVoice: true),
            AssistantOption(tr('O scriu'), Symbols.edit_rounded, () => editQuestion(context, ref)),
          ],
        ),
      );
    }
    final asked = _asQuestion(text);
    final notifier = ref.read(doctorQuestionsProvider.notifier);
    final saved = await notifier.add(asked);
    _misses = 0;
    _show(
      _Turn(
        tr('Am notat întrebarea.'),
        detail: tr('„{0}”', [asked]),
        tone: AssistantTone.done,
        options: [
          AssistantOption(tr('Corectează'), Symbols.edit_rounded, () async {
            await editQuestion(context, ref, saved);
            if (mounted) setState(() => _turn = null);
          }),
          AssistantOption(
            tr('Șterge întrebarea'),
            Symbols.delete_rounded,
            () => _guarded(() async {
              await notifier.remove(saved);
              _show(_Turn(tr('Am șters întrebarea.')));
            }),
          ),
          AssistantOption(tr('Vezi pagina consultației'), Symbols.description_rounded, () => _open(const ConsultationScreen())),
        ],
      ),
    );
  }

  /// Dictarea nu pune mereu majusculă și semnul întrebării.
  String _asQuestion(String text) {
    final said = text.trim(), t = '${said[0].toUpperCase()}${said.substring(1)}';
    if (RegExp(r'[.?!…؟？。！]$').hasMatch(t)) return t;
    return '$t${switch (_language) {
      'ar' => '؟',
      'zh' || 'ja' => '？',
      'fr' => ' ?',
      _ => '?',
    }}';
  }

  // Ajutor

  void _help() {
    final contact = ref.read(emergencyContactProvider);
    final who = contact == null ? '' : (contact.name.isEmpty ? contact.phone : contact.name);
    final reachable = contact?.hasPhone ?? false;
    _misses = 0;
    void fine() => _show(_Turn(tr('Mă bucur. Sunt aici dacă ai nevoie.'), tone: AssistantTone.done, list: true));
    _show(
      _Turn(
        tr('Ești bine?'),
        detail: reachable
            ? tr('Spune „sună la 112”, „trimite mesajul” sau „sunt bine”. Nimic nu pleacă fără tine.')
            : tr('Spune „sună la 112” sau „sunt bine”. Nimic nu pleacă fără tine.'),
        tone: AssistantTone.danger,
        expect: _Expect.help,
        answer: (heard) {
          switch (parseHelpAnswer(heard, language: _language)) {
            case HelpAnswer.ambulance:
              _dial('112');
            case HelpAnswer.call:
              _dial(reachable ? contact!.phone : '112');
            case HelpAnswer.message:
              unawaited(_message(contact));
            case HelpAnswer.fine:
              fine();
            case null:
              return false;
          }
          return true;
        },
        options: [
          AssistantOption(tr('Sună la 112'), Symbols.call_rounded, () => _dial('112'), danger: true),
          if (reachable) AssistantOption(tr('Sună: {0}', [who]), Symbols.contact_phone_rounded, () => _dial(contact!.phone)),
          AssistantOption(
            reachable ? tr('Trimite mesaj: {0}', [who]) : tr('Trimite un mesaj'),
            Symbols.sms_rounded,
            () => _message(contact),
          ),
          if (!reachable)
            AssistantOption(tr('Adaugă un contact de urgență'), Symbols.person_add_rounded, () => _visit(const EmergencyContactScreen())),
          AssistantOption(tr('Sunt bine'), Symbols.check_circle_rounded, fine),
        ],
      ),
    );
  }

  /// Se deschide telefonul cu numărul scris; apelul îl pornește omul.
  Future<void> _dial(String number) async {
    if (!await _launch(Uri(scheme: 'tel', path: number.replaceAll(RegExp(r'[^\d+]'), '')))) {
      showMessage(tr('De pe acest dispozitiv nu se poate suna. Formează {0}.', [number]));
    }
  }

  /// Mesajul gata scris către contact; pleacă numai când omul apasă Trimite în aplicația de mesaje.
  Future<void> _message(EmergencyContact? contact) async {
    final name = ref.read(authProvider)?.name ?? '';
    final text = tr('Nu mă simt bine și am nevoie de ajutor. Te rog sună-mă. {0}, ora {1}', [name, Fmt.time(DateTime.now())]);
    if (contact != null && contact.hasPhone) {
      final sms = Uri(scheme: 'sms', path: contact.phone.replaceAll(RegExp(r'[^\d+]'), ''), query: 'body=${Uri.encodeComponent(text)}');
      if (await _launch(sms)) return;
    }
    try {
      await SharePlus.instance.share(ShareParams(text: text, sharePositionOrigin: shareOrigin()));
    } catch (_) {
      showMessage(tr('Nu am putut deschide mesajul. Sună la 112 dacă e urgent.'));
    }
  }

  Future<bool> _launch(Uri uri) async {
    try {
      return await launchUrl(uri);
    } catch (_) {
      return false;
    }
  }

  // ------------------------------------------------------------ Ecranul

  /// Ce face fiecare rând din listă; ordinea e a exemplelor din [assistantExamples].
  void _example(AssistantExample example) {
    _turn = null;
    _heard = '';
    _misses = 0;
    switch (example) {
      case AssistantExample.dose:
        unawaited(_guarded(() => _takeDose(const TakeDose())));
      case AssistantExample.medicine:
        unawaited(_guarded(() => _addMedicine(null)));
      case AssistantExample.state:
        _askState();
      case AssistantExample.test:
        _openTest(null);
      case AssistantExample.today:
        _do(const OpenPage(SpokenPage.today));
      case AssistantExample.report:
        _do(const OpenPage(SpokenPage.visit));
      case AssistantExample.question:
        unawaited(_guarded(() => _question('')));
      case AssistantExample.help:
        _help();
    }
  }

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    final speaks = ref.watch(assistantSpeaksProvider);
    final turn = _turn;
    final listening = _phase == _Phase.listening;
    final largeText = MediaQuery.textScalerOf(context).scale(10) > 15;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    final header = Padding(
      padding: const EdgeInsets.fromLTRB(AppSizes.pagePadding - 4, 8, AppSizes.pagePadding - 4, 8),
      child: BackHeader(
        title: tr('Asistent'),
        trailing: RoundIconButton(
          icon: speaks ? Symbols.volume_up_rounded : Symbols.volume_off_rounded,
          label: speaks ? tr('Oprește vocea asistentului') : tr('Pornește vocea asistentului'),
          onPressed: () => ref.read(assistantSpeaksProvider.notifier).set(!speaks),
        ),
      ),
    );
    final talk = [
      if (turn != null)
        AssistantReply(
          message: turn.message,
          // La „Ești bine?”, 112 se vede fără derulare și cu text foarte mare: indicația rămâne doar rostită.
          detail: turn.expect == _Expect.help && largeText ? '' : turn.detail,
          tone: turn.tone,
          countdown: _left > 0 ? (left: _left, total: _countdownSeconds) : null,
        )
      else if (!listening)
        AssistantReply(message: tr('Cu ce te ajut?'), detail: tr('Apasă microfonul și spune, sau alege de mai jos.')),
      if (listening) ...[if (turn != null) const SizedBox(height: 10), AssistantHearing(text: _live, answering: turn != null)],
      // Cât se ascultă răspunsul, butoanele lui rămân la îndemână.
      if (turn != null && (!listening || turn.expect != _Expect.command))
        for (final option in turn.options) ...[
          const SizedBox(height: 10),
          option.button(() => option.keepsVoice ? option.run() : _tapped(option.run)),
        ],
      if (turn == null || turn.list) ...[
        const SizedBox(height: 16),
        AssistantExamples(onTap: (example) => _tapped(() => _example(example))),
      ],
    ];
    final page = Scaffold(
      body: SafeArea(
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: LayoutBuilder(
              builder: (context, room) {
                // Loc puțin (tastatura, telefonul culcat, text foarte mare): titlul se derulează odată cu răspunsul, iar
                // cât se scrie rămâne jos doar câmpul.
                final tight = room.maxHeight < MediaQuery.textScalerOf(context).scale(16) * 26;
                return Column(
                  children: [
                    if (!tight) header,
                    Expanded(
                      child: CustomScrollView(
                        controller: _scroll,
                        slivers: [
                          if (tight) SliverToBoxAdapter(child: header),
                          SliverPadding(
                            padding: const EdgeInsets.fromLTRB(AppSizes.pagePadding, 4, AppSizes.pagePadding, 20),
                            sliver: SliverList.list(children: talk),
                          ),
                        ],
                      ),
                    ),
                    ConstrainedBox(
                      constraints: BoxConstraints(maxHeight: room.maxHeight),
                      child: SingleChildScrollView(
                        clipBehavior: Clip.none,
                        child: AssistantControls(
                          listening: listening,
                          // „Apasă ca să răspunzi” numai unde se așteaptă un răspuns.
                          speaking: _phase == _Phase.speaking && turn?.expect != _Expect.command,
                          level: _level,
                          onMic: _micPressed,
                          onType: _startTyping,
                          onHelp: () => _tapped(_help),
                          typing: _typing && !listening ? _typed : null,
                          onSend: _sendTyped,
                          buttons: !(tight && keyboard && _typing),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
    // La ieșire, microfonul și vocea se opresc pe loc, nu după animație.
    return PopScope<Object?>(onPopInvokedWithResult: (popped, _) => popped ? _rest() : null, child: page);
  }
}
