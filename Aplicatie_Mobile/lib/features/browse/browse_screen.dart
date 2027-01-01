import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../app.dart';
import '../../core/fit_words.dart';
import '../../core/format.dart';
import '../../core/responsive.dart';
import '../../core/strings.dart';
import '../../core/tests.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/medications.dart';
import '../../l10n/messages.dart';
import '../../services/history_stats.dart';
import '../../state/motor_state_provider.dart';
import '../../state/providers.dart';
import '../../state/reminder_providers.dart';
import '../../ui/ui.dart';
import '../assistant/assistant_screen.dart';
import '../calibrate/calibrate_screen.dart';
import '../connect/connect_screen.dart';
import '../consultation/consultation_screen.dart';
import '../history/history_screen.dart';
import '../reminders/reminders_screen.dart';
import '../reminders/today_plan.dart';
import '../settings/account_widgets.dart';
import '../settings/care_code_screen.dart';
import '../settings/emergency_contact_screen.dart';
import '../settings/info_screens.dart';
import '../settings/privacy_screen.dart';
import '../settings/settings_screen.dart';
import '../summary/summary_data.dart';
import '../tests/spiral_test_screen.dart';
import '../tests/test_picker_screen.dart';
import '../tests/test_runner_screen.dart';
import '../tests/voice_test_screen.dart';

/// Un loc din aplicație: unde e și ce scrie pe placa lui.
typedef _Place = ({String title, IconData icon, Color color, VoidCallback open});

/// Fila Explorează: tot ce are aplicația, cu căutare. Sus, ce se notează des; apoi cifrele fixate și toate categoriile.
class BrowseScreen extends ConsumerStatefulWidget {
  const BrowseScreen({super.key});

  @override
  ConsumerState<BrowseScreen> createState() => _BrowseScreenState();
}

class _BrowseScreenState extends ConsumerState<BrowseScreen> {
  String _query = '';

  void _open(Widget screen) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));

  void _topic(SummaryTopic topic) {
    ref.read(summaryTopicProvider.notifier).open(topic);
    ref.read(patientTabProvider.notifier).go(Tabs.summary);
  }

  /// Categoriile, în ordinea în care se văd.
  List<_Place> _categories(MessageLookup tr) => [
    (title: tr(S.tremor), icon: Symbols.back_hand_rounded, color: AppColors.healthRed, open: () => _topic(SummaryTopic.tremor)),
    (title: tr(S.medications), icon: Symbols.pill_rounded, color: AppColors.healthCyan, open: () => _open(const RemindersScreen())),
    (title: tr('Voce'), icon: Symbols.mic_rounded, color: AppColors.healthIndigo, open: () => _topic(SummaryTopic.voice)),
    (title: tr('Tapping'), icon: Symbols.touch_app_rounded, color: AppColors.healthTeal, open: () => _topic(SummaryTopic.tapping)),
    (title: tr('Spirală'), icon: Symbols.draw_rounded, color: AppColors.healthPurple, open: () => _open(const SpiralTestScreen())),
    (title: tr('Teste'), icon: Symbols.ecg_heart_rounded, color: AppColors.healthRed, open: () => _open(const TestPickerScreen())),
    (
      title: tr('Consultația'),
      icon: Symbols.stethoscope_rounded,
      color: AppColors.accentIcon,
      open: () => _open(const ConsultationScreen()),
    ),
    if (ref.watch(authProvider.select((user) => user?.code != null)))
      (
        title: tr('Codul pentru medic'),
        icon: Symbols.qr_code_2_rounded,
        color: AppColors.healthTeal,
        open: () => _open(const CareCodeScreen()),
      ),
    (title: tr('Mănușa'), icon: Symbols.sensors_rounded, color: AppColors.ok, open: () => _open(const ConnectScreen())),
    (title: tr('Contact SOS'), icon: Symbols.emergency_rounded, color: AppColors.bad, open: () => _open(const EmergencyContactScreen())),
    (title: tr(S.instructions), icon: Symbols.menu_book_rounded, color: AppColors.mod, open: () => _open(const InstructionsScreen())),
    (title: tr(S.settingsTitle), icon: Symbols.settings_rounded, color: AppColors.mutedDot, open: () => _open(const SettingsScreen())),
  ];

  /// Ce se găsește doar prin căutare: e deja în altă parte a paginii sau în Setări.
  List<_Place> _others(MessageLookup tr) => [
    (title: tr('Cum te simți acum?'), icon: Symbols.mood_rounded, color: AppColors.ok, open: _logState),
    (title: tr('Toate sesiunile'), icon: Symbols.list_rounded, color: AppColors.healthRed, open: _sessions),
    (title: tr('Asistentul'), icon: Symbols.mic_rounded, color: AppColors.healthIndigo, open: () => _open(const AssistantScreen())),
    (title: tr(S.calibration), icon: Symbols.tune_rounded, color: AppColors.accentIcon, open: () => _open(const CalibrateScreen())),
    for (final title in [tr(S.theme), tr('Limbă'), tr(S.alertThreshold), tr('Notificări'), tr('Ghidare vocală')])
      (title: title, icon: Symbols.settings_rounded, color: AppColors.mutedDot, open: () => _open(const SettingsScreen())),
    (title: tr('Datele mele'), icon: Symbols.shield_person_rounded, color: AppColors.accentIcon, open: () => _open(const PrivacyScreen())),
    (title: tr(S.about), icon: Symbols.info_rounded, color: AppColors.mutedDot, open: () => _open(const AboutScreen())),
  ];

  void _sessions() => _open(const SessionsScreen(period: Period.month, offset: 0));

  Future<void> _logState() => showAppSheet<void>(context, (_) => AppSheet(title: tr('Starea ta'), children: const [MotorStateCard()]));

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    final safe = MediaQuery.paddingOf(context);
    final page = AppColors.background;
    final user = ref.watch(authProvider);
    return LayoutBuilder(
      builder: (context, constraints) {
        final side = AppBreakpoints.page(constraints.maxWidth, maxWidth: 860).left;
        final margin = math.max(side, math.max(safe.left, safe.right) + 12);
        final inset = EdgeInsets.symmetric(horizontal: margin);
        final words = _plain(_query);
        return PageMargin(
          value: margin,
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            slivers: [
              // Sub bara telefonului nu trece nimic: câmpul de căutare se oprește imediat sub ea.
              PinnedHeaderSliver(
                child: ColoredBox(
                  color: page,
                  child: SizedBox(height: safe.top, width: double.infinity),
                ),
              ),
              SliverPadding(
                padding: inset,
                sliver: SliverList.list(
                  children: [
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: Semantics(
                        button: true,
                        label: tr(S.settingsTitle),
                        excludeSemantics: true,
                        child: GlassCircleButton(
                          size: 42,
                          onTap: () => _open(const SettingsScreen()),
                          child: Avatar(initials: user?.initials ?? '', size: 42),
                        ),
                      ),
                    ),
                    PageTitle(tr(S.tabBrowse)),
                    const SizedBox(height: 6),
                  ],
                ),
              ),
              PinnedHeaderSliver(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [page, page, page.withValues(alpha: 0)],
                      stops: const [0, 0.55, 1],
                    ),
                  ),
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(margin, 6, margin, 14),
                    child: SearchField(
                      hint: tr('Caută în aplicație'),
                      onChanged: (text) => setState(() => _query = text),
                      onMicrophone: () => _open(const AssistantScreen(listen: true)),
                    ),
                  ),
                ),
              ),
              SliverPadding(
                padding: EdgeInsets.fromLTRB(margin, 4, margin, safe.bottom + 28),
                sliver: SliverList.list(children: words.isEmpty ? _sections(tr) : _found(tr, words, _query.trim())),
              ),
            ],
          ),
        );
      },
    );
  }

  List<Widget> _found(MessageLookup tr, String words, String typed) {
    final found = [..._categories(tr), ..._others(tr)].where((place) => words.split(' ').every(_plain(place.title).contains)).toList();
    if (found.isEmpty) {
      return [
        EmptyState(icon: Symbols.search_off_rounded, text: tr('Nu am găsit „{0}”.', [typed])),
      ];
    }
    return [
      SettingsGroup(
        icons: true,
        children: [for (final p in found) NavRow(icon: p.icon, iconColor: p.color, title: p.title, onTap: p.open)],
      ),
    ];
  }

  List<Widget> _sections(MessageLookup tr) {
    Widget label(String text) => Padding(padding: const EdgeInsets.fromLTRB(4, 28, 4, 12), child: SectionLabel(text));
    return [
      Padding(padding: const EdgeInsets.fromLTRB(4, 6, 4, 12), child: SectionLabel(tr('Notează rapid'))),
      _QuickLog(onState: _logState, onDoses: () => _topic(SummaryTopic.doses), onOpen: _open),
      label(tr('Fixate')),
      const _Pinned(),
      const SizedBox(height: 12),
      CapsuleRow(icon: Symbols.list_rounded, color: AppColors.healthRed, title: tr('Toate sesiunile'), onTap: _sessions),
      label(tr('Categorii')),
      TileGrid(
        children: [
          for (final p in _categories(tr))
            AppTile(
              onTap: p.open,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(p.icon, size: 28, fill: 1, color: p.color),
                  const SizedBox(height: 8),
                  FitWords.text(p.title, style: const TextStyle(fontSize: 17, height: 1.2, fontWeight: FontWeight.w600)),
                ],
              ),
            ),
        ],
      ),
    ];
  }
}

/// Textul fără majuscule și fără semnele literelor: „mănușă” se găsește și scrisă „manusa”.
String _plain(String text) {
  const from = 'ăâîșşțţáàäçéèêëíïóôöőúùûüűñœæ', to = 'aaissttaaaceeeeiioooouuuuunoa';
  final out = StringBuffer();
  for (final c in text.toLowerCase().trim().replaceAll(RegExp(r'\s+'), ' ').characters) {
    final at = from.indexOf(c);
    out.write(at < 0 ? c : to[at]);
  }
  return out.toString();
}

/// Ce se notează cel mai des, dintr-o atingere, cu data ultimei notări.
class _QuickLog extends ConsumerWidget {
  const _QuickLog({required this.onState, required this.onDoses, required this.onOpen});

  final VoidCallback onState, onDoses;
  final ValueChanged<Widget> onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tr = translationsOf(context);
    final recent = ref.watch(recentTestsProvider).value;
    final plan = ref.watch(todayPlanProvider) ?? const <PlanEntry>[];
    final state = ref.watch(motorStateProvider).firstOrNull;
    final dose = plan.where((e) => e.isDose && e.status == PlanStatus.done).lastOrNull;
    String when(DateTime? at) => at == null ? tr('încă nimic') : Fmt.dayAndTime(at);
    return TileGrid(
      children: [
        for (final (icon, color, title, at, tap) in [
          (Symbols.pill_rounded, AppColors.healthCyan, tr('Doză'), dose?.doneAt ?? dose?.at, onDoses),
          (Symbols.mood_rounded, AppColors.ok, tr('Starea ta'), state?.at, onState),
          (
            Symbols.mic_rounded,
            AppColors.healthIndigo,
            tr('Voce'),
            recent?.voice.firstOrNull?.startedAt,
            () => onOpen(const VoiceTestScreen()),
          ),
          (
            Symbols.touch_app_rounded,
            AppColors.healthTeal,
            tr('Tapping'),
            recent?.tapping.firstOrNull?.startedAt,
            () => onOpen(const TestRunnerScreen(tests: [TestKind.tappingScreen])),
          ),
        ])
          AppTile(
            onTap: tap,
            minHeight: 68,
            child: Row(
              children: [
                Icon(icon, size: 28, fill: 1, color: color),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      FitWords.text(title, style: const TextStyle(fontSize: 17, height: 1.2, fontWeight: FontWeight.w600)),
                      FitWords.text(when(at), style: TextStyle(fontSize: 14, height: 1.3, color: AppColors.textMuted)),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Cifrele urmărite cel mai des: tremorul săptămânii, pe zile, și dozele de azi.
class _Pinned extends ConsumerWidget {
  const _Pinned();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tr = translationsOf(context);
    final week = ref.watch(historyDataProvider((Period.week, 0))).value?.stats;
    final doses = (ref.watch(todayPlanProvider) ?? const <PlanEntry>[]).where((e) => e.isDose).toList();
    final next = doses.where((e) => e.status == PlanStatus.due || e.status == PlanStatus.upcoming).firstOrNull;
    final mean = week?.mean?.round();
    return CardColumns(
      spacing: 10,
      children: [
        PinnedCard(
          icon: Symbols.back_hand_rounded,
          name: tr(S.tremor),
          tint: Tint.tremor,
          when: tr('Săptămâna asta'),
          value: mean == null ? '—' : '$mean',
          unit: mean == null ? tr(S.noData) : tr('din 100'),
          drawing: MiniBars(values: [for (final bar in week?.bars ?? const <StatBar>[]) bar.value], color: AppColors.healthRed, height: 46),
          onTap: () {
            ref.read(historyViewProvider.notifier).show(Period.week);
            ref.read(patientTabProvider.notifier).go(Tabs.history);
          },
        ),
        PinnedCard(
          icon: Symbols.pill_rounded,
          name: tr(S.medications),
          tint: Tint.doses,
          when: next == null ? tr('Azi') : next.time,
          value: doses.isEmpty ? '—' : tr('{0} din {1}', [doses.where((e) => e.status == PlanStatus.done).length, doses.length]),
          unit: doses.isEmpty ? tr('Niciun medicament încă.') : tr('luate azi'),
          drawing: doses.isEmpty ? null : DayRing(size: 54, parts: planColors(doses)),
          onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const RemindersScreen())),
        ),
      ],
    );
  }
}
