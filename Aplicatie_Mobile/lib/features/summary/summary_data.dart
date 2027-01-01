import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/tests.dart';
import '../../data/db/models.dart';
import '../../data/medications.dart';
import '../../l10n/messages.dart';
import '../../services/voice/voice_analysis.dart';
import '../../state/providers.dart';

/// Despre ce e pagina deschisă în fila Rezumat.
enum SummaryTopic { overview, tremor, doses, voice, tapping }

class SummaryTopicNotifier extends Notifier<SummaryTopic> {
  @override
  SummaryTopic build() {
    ref.watch(authProvider.select((user) => user?.id));
    return SummaryTopic.overview;
  }

  void open(SummaryTopic topic) => state = topic;
}

final summaryTopicProvider = NotifierProvider<SummaryTopicNotifier, SummaryTopic>(SummaryTopicNotifier.new);

/// Ultimele teste vocale și ultimele teste de tapping, cele mai noi primele.
typedef RecentTests = ({List<TestResultRecord> voice, List<TestResultRecord> tapping});

final recentTestsProvider = FutureProvider.autoDispose<RecentTests>((ref) async {
  // Se refac după fiecare sesiune încheiată.
  await ref.watch(historyProvider.future);
  final db = ref.watch(databaseProvider);
  final demo = ref.watch(settingsProvider.select((s) => s.demoMode));
  final voice = await db.resultsOf(TestKind.voice.id, simulated: demo, limit: 12);
  // Cu mănușa și pe ecran se atinge altfel, deci nu se amestecă: rămâne felul de test făcut ultima dată.
  final taps = [
    for (final kind in [TestKind.tappingGlove, TestKind.tappingScreen]) await db.resultsOf(kind.id, simulated: demo, limit: 8),
  ].where((results) => results.isNotEmpty).toList()..sort((a, b) => b.first.startedAt.compareTo(a.first.startedAt));
  return (
    // Testele vocale vechi foloseau altă scară.
    voice: voice.where((r) => VoiceAnalysis.isComparable(r.metrics)).take(8).toList(),
    tapping: taps.firstOrNull ?? const [],
  );
});

/// Media testelor dinaintea ultimului; null = ultimul e și primul.
double? earlierAverage(List<TestResultRecord> newestFirst) {
  final earlier = newestFirst.skip(1).map((r) => r.value);
  return earlier.isEmpty ? null : earlier.reduce((a, b) => a + b) / earlier.length;
}

/// O concluzie și explicația ei.
typedef Finding = ({String title, String text});

/// Ce e de făcut cu dozele de azi: întâi cea de acum, apoi cele nebifate; null = nimic.
Finding? dosesToDo(List<PlanEntry> plan) {
  final due = plan.where((e) => e.isDose && e.status == PlanStatus.due).firstOrNull;
  if (due != null) {
    return (title: tr('E ora dozei'), text: tr('{0}, la {1}. Bifează doza după ce o iei.', [latin(due.med!.title), due.time]));
  }
  final missed = plan.where((e) => e.isDose && e.status == PlanStatus.missed).toList();
  return switch (missed) {
    [] => null,
    [final e] => (
      title: tr('O doză nebifată'),
      text: tr('{0}, la {1}. Dacă ai luat-o deja, bifeaz-o mai jos.', [latin(e.med!.title), e.time]),
    ),
    _ => (
      title: tr('{0} doze nebifate', [missed.length]),
      text: tr('La {0}. Pe cele luate deja le poți bifa mai jos.', [missed.map((e) => e.time).toSet().join(', ')]),
    ),
  };
}

/// Cum e săptămâna asta față de cea trecută. Sub 5 % nu e o schimbare: atât poate diferi de la o zi la alta.
Finding weekFinding({required int? week, required int? delta}) => switch ((week, delta)) {
  (null, _) => (title: tr('Începe cu un test'), text: tr('După primul test vezi aici cum îți merge și ce s-a schimbat.')),
  (final week?, null) => (title: tr('Prima ta săptămână'), text: tr('Media tremorului e {0} din 100.', [week])),
  (final week?, final delta?) when delta <= -5 => (
    title: tr('O săptămână mai bună'),
    text: tr('Tremorul e cu {0} % mai mic decât săptămâna trecută. Media e {1} din 100.', [-delta, week]),
  ),
  (_, final delta?) when delta >= 5 => (
    title: tr('O săptămână mai grea'),
    text: tr('Tremorul e cu {0} % mai mare decât săptămâna trecută. Pot fi multe cauze, de exemplu oboseala sau stresul.', [delta]),
  ),
  (final week?, _) => (title: tr('Totul e ca de obicei'), text: tr('Tremorul e la fel ca săptămâna trecută. Media e {0} din 100.', [week])),
};
