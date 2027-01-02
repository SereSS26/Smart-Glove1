import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' show CheckedState, Tristate;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:manusa_app/app.dart';
import 'package:manusa_app/auth/auth.dart';
import 'package:manusa_app/core/fit_words.dart';
import 'package:manusa_app/core/tests.dart';
import 'package:manusa_app/data/clinic_repository.dart';
import 'package:manusa_app/data/db/app_database.dart';
import 'package:manusa_app/data/db/models.dart';
import 'package:manusa_app/data/sync/remote_store.dart';
import 'package:manusa_app/features/settings/account_widgets.dart';
import 'package:manusa_app/l10n/messages.dart';
import 'package:manusa_app/services/assistant/speech_input.dart';
import 'package:manusa_app/services/phone_settings.dart';
import 'package:manusa_app/services/voice/voice_measures.dart';
import 'package:manusa_app/services/voice/voice_recorder.dart';
import 'package:manusa_app/state/assistant_providers.dart';
import 'package:manusa_app/state/providers.dart';
import 'package:manusa_app/state/voice_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Fonturile aplicației, ca textul să aibă lățimea reală și depășirile să se vadă în teste.
Future<void> loadFonts() async {
  for (final (family, weights) in [
    ('Inter', ['Regular', 'Medium', 'SemiBold', 'Bold']),
    ('InterDisplay', ['SemiBold', 'Bold']),
  ]) {
    final loader = FontLoader(family);
    for (final weight in weights) {
      loader.addFont(rootBundle.load('assets/fonts/$family-$weight.ttf'));
    }
    await loader.load();
  }
  for (final font in UiMessages.scriptFonts.values) {
    final script = FontLoader(font)..addFont(rootBundle.load('assets/fonts/scripts/$font.ttf'));
    if (font == UiMessages.scriptFonts['ar']) script.addFont(rootBundle.load('assets/fonts/scripts/$font-Bold.ttf'));
    await script.load();
  }
}

/// O bază goală. Se închide la finalul testului: altfel testul următor din fișier ar primi aceeași bază din memorie.
Future<AppDatabase> openTestDatabase() async {
  sqfliteFfiInit();
  final db = await AppDatabase.open(inMemoryDatabasePath, factory: databaseFactoryFfi);
  addTearDown(db.close);
  return db;
}

/// Interogările bazei rulează în timp real; le lasă să se termine și redesenează.
Future<void> settle(WidgetTester tester, {int times = 8}) async {
  for (var i = 0; i < times; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Derulează până la text și îl apasă. Pauza lasă derularea către câmpul activ să se oprească: cât timp
/// lista se mișcă, apăsările nu ajung la butoane.
Future<void> tapText(WidgetTester tester, String text, {bool first = false}) async {
  final target = first ? find.text(text).first : find.text(text).last;
  await tester.ensureVisible(target);
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  await tester.tap(target);
  await settle(tester);
}

/// Locul luat de bara telefonului, sus, și de linia de jos; implicit, un telefon fără ele.
FakeViewPadding phoneInsets = FakeViewPadding.zero;

void setPhone(WidgetTester tester, {Size size = const Size(411, 914), double textScale = 1}) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  tester.view.padding = tester.view.viewPadding = phoneInsets;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(() {
    tester.view.reset();
    tester.platformDispatcher.clearAllTestValues();
  });
}

/// Setările pacientului, deschise ca un om: din fila Explorează, din cercul cu inițiale.
Future<void> openSettings(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('fila ${Tabs.browse}')));
  await settle(tester);
  await tester.tap(find.byType(Avatar).first);
  await settle(tester);
}

/// Aplicația întreagă, cu date simulate. La final se închide singură, ca mănușa simulată să-și oprească ceasurile.
Future<AppDatabase> pumpApp(
  WidgetTester tester, {
  Map<String, Object> prefs = const {},
  AuthRepository? auth,
  AppDatabase? database,
  Size size = const Size(411, 914),
  double textScale = 1,
  String language = 'ro',
  List<Override> overrides = const [],
}) async {
  if (UiMessages.language != language) {
    await tester.runAsync(() => UiMessages.load(language));
    addTearDown(() => UiMessages.load('ro'));
  }
  SharedPreferences.setMockInitialValues({'source': 'demo', 'onboardingDone': true, ...prefs});
  final saved = await SharedPreferences.getInstance();
  final db = database ?? (await tester.runAsync(openTestDatabase))!;
  setPhone(tester, size: size, textScale: textScale);
  // O aplicație deschisă mai devreme în același test se închide întâi, cu tot cu stările ei.
  await tester.pumpWidget(const SizedBox());
  await tester.pumpWidget(
    ProviderScope(
      retry: (_, _) => null,
      overrides: [
        prefsProvider.overrideWithValue(saved),
        databaseProvider.overrideWithValue(db),
        if (auth != null) authRepositoryProvider.overrideWithValue(auth),
        ...overrides,
      ],
      child: const ManusaApp(),
    ),
  );
  await tester.pump(const Duration(seconds: 1));
  await settle(tester);
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
  return db;
}

/// Serverul, în memorie: rândurile sunt ținute după cheie, ca un upsert real. Merge cu mai multe telefoane deodată.
class FakeRemoteStore implements RemoteStore {
  final tables = <String, Map<String, Map<String, Object?>>>{};
  final deletes = <(String, Map<String, Object>)>[];
  final fetched = <(String, DateTime? since)>[];
  int threshold = 60;
  int upserts = 0;

  /// Rulează în timpul unui upsert (ex. o schimbare făcută de utilizator chiar atunci).
  Future<void> Function(String table)? during;
  String? failOn;

  @override
  Future<void> upsert(String table, List<Map<String, Object?>> rows, {required String onConflict}) async {
    if (failOn == table) throw const SocketException('fără internet');
    upserts++;
    await during?.call(table);
    final keys = onConflict.split(',');
    final t = tables.putIfAbsent(table, () => {});
    for (final r in rows) {
      t[keys.map((k) => r[k]).join('|')] = r;
    }
  }

  @override
  Future<void> delete(String table, Map<String, Object> match) async {
    deletes.add((table, match));
    tables[table]?.removeWhere((_, row) => match.entries.every((e) => row[e.key] == e.value));
  }

  @override
  Future<List<Map<String, Object?>>> fetch(
    String table, {
    required String userId,
    (String, DateTime)? since,
    (String, List<String>)? among,
  }) async {
    if (failOn == table) throw const SocketException('fără internet');
    fetched.add((table, since?.$2));
    await during?.call('fetch $table');
    return [
      for (final r in rows(table))
        if (r['user_id'] == userId &&
            (since == null || !DateTime.parse(r[since.$1]! as String).isBefore(since.$2)) &&
            (among == null || among.$2.contains(r[among.$1])))
          r,
    ];
  }

  @override
  Future<Map<String, Object?>> profile(String userId) async => {'threshold': threshold};

  @override
  Future<void> updateProfile(String userId, Map<String, Object?> values) async => threshold = values['threshold']! as int;

  List<Map<String, Object?>> rows(String table) => (tables[table] ?? {}).values.toList();
}

/// Un cont de pe server, fără server: ține minte ce i s-a cerut.
class FakeAuth extends AuthRepository {
  FakeAuth({this.current, this.failure});

  static const patient = AppUser(
    id: 'u-ana',
    name: 'Ana Radu',
    email: 'ana@exemplu.ro',
    role: UserRole.patient,
    details: '61 de ani',
    code: 'H4M-8TW',
  );
  static const doctor = AppUser(id: 'u-doc', name: 'Mihai Stan', email: 'mihai@exemplu.ro', role: UserRole.doctor, details: 'Neurologie');
  static const pending = AppUser(
    id: 'u-doc',
    name: 'Mihai Stan',
    email: 'mihai@exemplu.ro',
    role: UserRole.pendingDoctor,
    details: 'Medic',
  );

  /// Contul deschis acum.
  AppUser? current;

  /// Eroarea cu care răspunde la autentificare, înregistrare și ștergere.
  AuthException? failure;
  final calls = <String>[];

  AppUser _open(AppUser user) {
    if (failure case final e?) throw e;
    return current = user;
  }

  @override
  bool get canRegister => true;

  @override
  AppUser? restore() => current;

  @override
  Future<AppUser> signIn(String email, String password, {bool remember = true}) async {
    calls.add('signIn $email remember=$remember');
    return _open(patient);
  }

  @override
  Future<AppUser> signUp({
    required String name,
    int? age,
    String diagnosis = '',
    required String email,
    required String password,
    bool medicalStaff = false,
  }) async {
    calls.add('signUp $email staff=$medicalStaff');
    return _open(medicalStaff ? pending : patient);
  }

  @override
  Future<void> signOut() async {
    calls.add('signOut');
    current = null;
  }

  @override
  Future<AppUser> refresh() async => current ?? (throw const AuthException('fără sesiune'));

  @override
  Future<void> resendConfirmation(String email) async => calls.add('resend $email');

  @override
  Future<void> deleteAccount(String password) async {
    calls.add('delete $password');
    if (failure case final e?) throw e;
    current = null;
  }
}

/// Permisiunile telefonului, alese de test.
class FakePhone extends PhoneSettings {
  const FakePhone(this.access);
  final Access access;

  @override
  Future<bool> get bluetoothNeedsLocation async => false;

  @override
  Future<Access> bluetoothAccess({bool ask = false}) async => access;
}

/// O dictare care „aude” ce îi dă testul: pe rând ce e în [answers], apoi ce primește prin [hear].
class FakeSpeech implements SpeechInput {
  FakeSpeech([Iterable<Object> answers = const []]) : answers = [...answers];

  /// Texte, liste de variante sau [SpeechIssue].
  final List<Object> answers;
  int listens = 0;
  bool dictation = false;
  String language = '';
  Completer<Speech>? _turn;
  ValueChanged<String>? _onText;

  bool get listening => _turn != null;

  Override get provider => speechInputProvider.overrideWithValue(this);

  @override
  Future<Speech> listen({
    required String language,
    required ValueChanged<String> onText,
    required ValueChanged<double> onLevel,
    bool dictation = false,
  }) {
    listens++;
    this.dictation = dictation;
    this.language = language;
    final turn = _turn = Completer<Speech>();
    _onText = onText;
    if (answers.isNotEmpty) hear(answers.removeAt(0));
    return turn.future;
  }

  void partial(String text) => _onText?.call(text);

  void hear(Object answer) {
    final turn = _turn;
    _turn = null;
    turn?.complete(switch (answer) {
      final SpeechIssue issue => (heard: const <String>[], issue: issue),
      final List<String> heard => (heard: heard, issue: null),
      _ => (heard: ['$answer'], issue: null),
    });
  }

  @override
  Future<void> finish() async => hear(SpeechIssue.silence);

  @override
  Future<void> cancel() async => _turn = null;
}

/// Un microfon care aude o voce la nivelul potrivit sau care nu poate fi folosit. Închis, nu mai merge, ca cel adevărat.
class FakeRecorder implements VoiceRecorder {
  FakeRecorder({this.permission = true, this.broken = false});

  bool permission;
  final bool broken;
  int stops = 0;
  Timer? _timer;
  bool _closed = false;

  bool get listening => _timer?.isActive ?? false;

  Override get provider => voiceRecorderProvider.overrideWith((ref) {
    ref.onDispose(dispose);
    return this;
  });

  void _check() {
    if (_closed) throw StateError('microfonul a fost închis');
  }

  @override
  Future<bool> allowed() async {
    _check();
    return permission;
  }

  @override
  Future<void> start(void Function(double db, double peak) onLevel) async {
    _check();
    if (broken) throw StateError('microfon ocupat');
    _timer = Timer.periodic(const Duration(milliseconds: 100), (_) => onLevel(-18, 0.4));
  }

  @override
  Future<VoiceClip> stop() async {
    _check();
    stops++;
    _timer?.cancel();
    return VoiceClip(Int16List(6 * 16000));
  }

  @override
  Future<void> dispose() async {
    _closed = true;
    _timer?.cancel();
  }
}

class FakePlayer implements VoicePlayer {
  int plays = 0;
  bool _closed = false;

  Override get provider => voicePlayerProvider.overrideWith((ref) {
    ref.onDispose(dispose);
    return this;
  });

  void _check() {
    if (_closed) throw StateError('redarea a fost închisă');
  }

  @override
  Stream<bool> get playing => const Stream.empty();

  @override
  Future<void> play(VoiceClip clip) async {
    _check();
    plays++;
  }

  @override
  Future<void> stop() async => _check();

  @override
  Future<void> dispose() async => _closed = true;
}

/// Ce vede medicul despre un pacient de pe server care nu are mănușă, ci doar teste făcute cu telefonul.
class FakePhoneOnlyClinic extends ClinicRepository {
  static const patient = ClinicPatient(id: 'p-ana', name: 'Ana Radu', age: 61, diagnosis: 'tremor esențial');

  /// Cât timp e `true`, rezultatele unei sesiuni nu se pot citi.
  bool offline = false;

  @override
  Future<List<ClinicPatient>> patients() async => const [patient];

  @override
  Future<PatientRecord> record(String patientId, {required DateTime from, required DateTime to}) async {
    final today = DateTime.now();
    DateTime at(int daysAgo) => DateTime(today.year, today.month, today.day - daysAgo, 0, 5);
    SessionRecord session(int id, TestKind test, int daysAgo, int index) => SessionRecord(
      id: id,
      remoteId: test.id,
      startedAt: at(daysAgo),
      endedAt: at(daysAgo).add(Duration(seconds: test.seconds)),
      activity: test.state,
      note: '',
      avgFrequency: null,
      avgIndex: index,
      maxIndex: index,
      alertCount: 0,
      simulated: false,
      kind: SessionKind.test,
      test: test,
    );
    return PatientRecord(
      patient: patient,
      samples: const [],
      sessions: [session(1, TestKind.voice, 0, 40), session(2, TestKind.spiral, 1, 28), session(3, TestKind.voice, 2, 24)],
      tapping: const [],
      spirals: [(at: at(1), value: 28)],
      voices: [(at: at(2), value: 24), (at: at(0), value: 40)],
      meds: const [],
      intakes: const [],
    );
  }

  @override
  Future<List<TestResultRecord>> sessionResults(String sessionId) async {
    if (offline) throw const SocketException('fără internet');
    final at = DateTime.now();
    return [
      TestResultRecord(
        test: sessionId,
        startedAt: at,
        endedAt: at,
        value: 40,
        metrics: const {'index_version': voiceIndexVersion, 'tremor_hz': 5.1, 'f0_hz': 192, 'f0_tremor_pct': 1.2, 'hnr_db': 19.4},
      ),
    ];
  }
}

/// Biblioteca de Bluetooth, condusă din test: mănușa răspunde, tace sau dispare la comandă.
class FakeBle implements FlutterReactiveBle {
  final radio = StreamController<BleStatus>.broadcast();
  final scan = StreamController<DiscoveredDevice>.broadcast();
  final writes = <List<int>>[];
  int connects = 0;
  int cacheCleared = 0;
  int running = 0;
  int mostAtOnce = 0;

  /// Ce fac următoarele scrieri: `false` = eroare.
  final writeResults = <bool>[];
  StreamController<ConnectionStateUpdate>? _connection;
  StreamController<List<int>>? _live;

  /// Fără el, `cancel()` s-ar termina în timpul real, iar timpul simulat al testului ar rămâne blocat.
  static Future<void> _nothing() async {}

  bool get isOpen => _connection != null && !_connection!.isClosed && _connection!.hasListener;

  void linkUp() => _state(DeviceConnectionState.connected);
  void linkDown() => _state(DeviceConnectionState.disconnected);
  void _state(DeviceConnectionState state) =>
      _connection!.add(ConnectionStateUpdate(deviceId: 'G1', connectionState: state, failure: null));
  void data(List<int> bytes) => _live!.add(bytes);

  @override
  Stream<BleStatus> get statusStream => radio.stream;

  @override
  Stream<ConnectionStateUpdate> connectToDevice({
    required String id,
    Map<Uuid, List<Uuid>>? servicesWithCharacteristicsToDiscover,
    Duration? connectionTimeout,
  }) {
    connects++;
    return (_connection = StreamController<ConnectionStateUpdate>(onCancel: _nothing)).stream;
  }

  @override
  Stream<List<int>> subscribeToCharacteristic(QualifiedCharacteristic characteristic) =>
      (_live = StreamController<List<int>>(onCancel: _nothing)).stream;

  @override
  Future<void> writeCharacteristicWithResponse(QualifiedCharacteristic characteristic, {required List<int> value}) async {
    running++;
    mostAtOnce = max(mostAtOnce, running);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    running--;
    if (writeResults.isNotEmpty && !writeResults.removeAt(0)) throw Exception('GATT 133');
    writes.add(value);
  }

  @override
  Future<int> readRssi(String deviceId) async => -58;

  @override
  Future<void> clearGattCache(String deviceId) async => cacheCleared++;

  @override
  Stream<DiscoveredDevice> scanForDevices({
    required List<Uuid> withServices,
    ScanMode scanMode = ScanMode.balanced,
    bool requireLocationServicesEnabled = true,
  }) => scan.stream;

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError('${invocation.memberName}');
}

/// Listele de pe ecran care se pot derula pe verticală.
List<ScrollPosition> scrollPositions() => [
  for (final e in find.byType(Scrollable).evaluate())
    if (((e as StatefulElement).state as ScrollableState).position case final position
        when position.hasContentDimensions && position.axis == Axis.vertical && position.maxScrollExtent > 0)
      position,
];

/// Texte scrise de oameni, nu de aplicație: numele din exemple și datele contului de medic.
const _typed = {'Ion Popescu', 'Andreea Pavel', 'Codul de parafă nu e complet.'};
final _translations = <String, Set<String>>{};

bool _untranslated(String text) {
  final language = UiMessages.language;
  if (language == 'ro' || _typed.contains(text) || text.contains('Spitalul Clinic')) return false;
  final known = _translations[language] ??= {...(jsonDecode(File('assets/l10n/$language.json').readAsStringSync()) as Map).values.cast()};
  return !known.contains(text) && tr(text) != text || text.contains(RegExp('[ășțĂȘȚ]'));
}

bool _isInside(SemanticsNode node, SemanticsNode outer) {
  for (var n = node.parent; n != null; n = n.parent) {
    if (n == outer) return true;
  }
  return false;
}

/// Ce se poate apăsa cu degetul trebuie să se poată apăsa și din cititorul de ecran, și să fie anunțat ca buton.
Iterable<String> _readerProblems(WidgetTester tester) sync* {
  final nodes = <SemanticsNode>[];
  void visit(SemanticsNode node) {
    if (node.isInvisible) return;
    if (!node.isMergedIntoParent) nodes.add(node);
    node.visitChildren((child) {
      visit(child);
      return true;
    });
  }

  visit(tester.binding.renderViews.first.owner!.semanticsOwner!.rootSemanticsNode!);
  for (final node in nodes) {
    final data = node.getSemanticsData(), flags = data.flagsCollection;
    final name = [data.label, data.tooltip, data.value].firstWhere((s) => s.isNotEmpty, orElse: () => '?').replaceAll('\n', ' ');
    if (data.hasAction(SemanticsAction.tap)) {
      final choice = flags.isChecked != CheckedState.none || flags.isToggled != Tristate.none;
      // Secțiunile care se desfac spun singure că se desfac, iar locul din jurul unei foi, că o închide.
      final known = choice || data.hasAction(SemanticsAction.dismiss) || node.hintOverrides != null;
      if (!flags.isButton && !flags.isLink && !flags.isTextField && !flags.isSlider && !known) {
        yield 'se apasă, dar cititorul de ecran nu-l anunță ca buton: „$name”';
      }
      // Textul unui rând care nu stă singur se amestecă la citire cu tot ce e în jur.
      if (flags.isButton &&
          nodes.any((other) => other != node && _isInside(other, node) && other.getSemanticsData().hasAction(SemanticsAction.tap))) {
        yield 'pentru cititorul de ecran, butonul cuprinde alte butoane: „$name”';
      }
      continue;
    }
    if (!flags.isButton || flags.isEnabled == Tristate.isFalse) continue;
    var rect = node.rect;
    for (SemanticsNode? n = node; n != null; n = n.parent) {
      if (n.transform case final t?) rect = MatrixUtils.transformRect(t, rect);
    }
    // Acoperit de bara de sus ori ieșit de pe ecran: nu se apasă în niciun fel.
    final reached = tester
        .hitTestOnBinding(rect.center)
        .path
        .map((e) => e.target)
        .any((t) => t is RenderSemanticsAnnotations && t.properties.onTap != null || t is RenderSemanticsGestureHandler && t.onTap != null);
    if (!reached) continue;
    yield 'buton care nu se poate apăsa cu cititorul de ecran: „$name”';
  }
}

/// Derulează ecranul de sus până jos și întoarce problemele întâlnite: depășiri, cuvinte rupte la mijloc pentru
/// că nu încap pe rând, texte tăiate cu „…” și, în altă limbă decât româna, texte rămase netraduse.
Future<List<String>> layoutProblems(WidgetTester tester, {bool reader = false}) async {
  final problems = <String>{};
  void collect(String where) {
    if (reader) problems.addAll(_readerProblems(tester));
    for (var error = tester.takeException(); error != null; error = tester.takeException()) {
      problems.add('$where: ${'$error'.split('\n').first}');
    }
    for (final element in find.byType(RichText).evaluate()) {
      final paragraph = element.renderObject;
      if (paragraph is! RenderParagraph || !paragraph.hasSize || paragraph.size.isEmpty) continue;
      final text = paragraph.text.toPlainText();
      if (text.runes.every((r) => r >= 0xE000 && r < 0xF900 || r >= 0xF0000)) continue; // iconițe
      if (_untranslated(text)) {
        problems.add('text netradus: „$text”');
      }
      if (paragraph.didExceedMaxLines) {
        problems.add('text tăiat: „$text”');
      } else if (!text.contains(RegExp('[\u3040-\u30FF\u3400-\u9FFF]')) &&
          paragraph.getMinIntrinsicWidth(double.infinity) > paragraph.size.width + 0.5) {
        problems.add('cuvânt rupt: „$text”');
      }
    }
    // Un text micșorat ca să încapă nu are voie să ajungă sub mărimea lui obișnuită.
    for (final box in tester.renderObjectList<RenderFitWords>(find.byType(FitWords))) {
      if (box.hasSize && box.scale * tester.platformDispatcher.textScaleFactor < 0.85) {
        problems.add('text prea mic (${box.scale.toStringAsFixed(2)}): „${(box.child! as RenderParagraph).text.toPlainText()}”');
      }
    }
  }

  collect('sus');
  for (final position in scrollPositions()) {
    final start = position.pixels;
    while (position.hasContentDimensions && position.pixels < position.maxScrollExtent) {
      position.jumpTo(min(position.pixels + position.viewportDimension * 0.8, position.maxScrollExtent));
      await tester.pump(const Duration(milliseconds: 50));
      collect('la ${position.pixels.round()} px');
    }
    if (position.hasContentDimensions) position.jumpTo(start);
    await tester.pump(const Duration(milliseconds: 50));
  }
  return problems.toList();
}
