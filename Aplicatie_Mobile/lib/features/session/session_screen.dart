import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../l10n/messages.dart';
import '../../app.dart';
import '../../core/contract.dart';
import '../../core/fit_words.dart';
import '../../core/format.dart';
import '../../core/leave_guard.dart';
import '../../core/strings.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../state/providers.dart';
import '../../ui/ui.dart';
import '../history/session_detail_screen.dart';
import '../summary/tremor_page.dart' show LastSeconds;

/// Sesiunea în curs: cronometru, tremorul pe scurt, activitatea, note și oprire.
class SessionScreen extends ConsumerStatefulWidget {
  const SessionScreen({super.key});

  @override
  ConsumerState<SessionScreen> createState() => _SessionScreenState();
}

class _SessionScreenState extends ConsumerState<SessionScreen> {
  late final Timer _clock;

  @override
  void initState() {
    super.initState();
    _clock = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _clock.cancel();
    super.dispose();
  }

  Future<void> _stop() async {
    final ok = await confirmDialog(
      context,
      title: tr(S.stopConfirmTitle),
      body: tr(S.stopConfirmBody),
      confirmLabel: tr(S.stopSession),
      cancelLabel: tr(S.keepRecording),
      danger: true,
    );
    if (!ok) return;
    final record = await ref.read(sessionProvider.notifier).stop();
    if (!mounted) return;
    if (record == null) {
      Navigator.of(context).pop();
      return;
    }
    Navigator.of(context).pushReplacement(MaterialPageRoute<void>(builder: (_) => SessionDetailScreen(sessionId: record.id)));
  }

  Future<void> _addNote() async {
    final session = ref.read(sessionProvider.notifier);
    final text = await showDialog<String>(context: context, builder: (_) => const _NoteDialog());
    if (text == null || text.trim().isEmpty) return;
    await session.addNote(text);
    showMessage(tr(S.noteSaved));
  }

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    final session = ref.watch(sessionProvider);
    final live = ref.watch(liveProvider);
    final simulated = ref.watch(gloveSourceProvider.select((s) => s.isSimulated));
    final threshold = ref.watch(settingsProvider.select((s) => s.alertThreshold));
    if (session == null) {
      return Scaffold(
        body: AppPage(title: tr(S.session), children: [const SkeletonCard()]),
      );
    }
    final p = live.stale ? null : live.packet;
    return Scaffold(
      extendBody: true,
      bottomNavigationBar: BottomAction(
        child: GradientButton(label: tr(S.stopSession), icon: Symbols.stop_rounded, danger: true, height: 64, onPressed: _stop),
      ),
      body: AppPage(
        title: tr(S.recording),
        // Ieșirea din ecran nu oprește sesiunea; butonul din pagina Tremor duce înapoi aici.
        subtitle: tr('Poți ieși de aici: sesiunea continuă.'),
        trailing: _RecordingTime(Fmt.clock(DateTime.now().difference(session.startedAt))),
        children: [
          if (simulated) SimulatedBanner(tr(S.simulatedBanner)),
          const SizedBox(height: 12),
          Center(
            child: HeroHand(index: p?.tremorIndex, threshold: threshold, fingers: p?.fingers ?? const [null, null], height: 186),
          ),
          const SizedBox(height: 10),
          Headline(
            p == null ? tr(S.noData) : Severity.fromIndex(p.tremorIndex).headline,
            detail: p != null && p.hasTremor ? '${Fmt.hz(p.frequencyHz)} Hz' : null,
          ),
          const SizedBox(height: 12),
          LastSeconds(values: live.history, threshold: threshold),
          const SizedBox(height: 16),
          SectionLabel(tr(S.whatAreYouDoing)),
          const SizedBox(height: 8),
          AppSegmented<HandState>(
            options: [for (final a in HandState.values) Choice(a, a.label[0].toUpperCase() + a.label.substring(1))],
            selected: session.activity,
            onChanged: (a) => ref.read(sessionProvider.notifier).setActivity(a),
          ),
          const SizedBox(height: 6),
          Text(tr(S.activityHints[session.activity.code]), style: TextStyle(fontSize: 16, color: AppColors.textMuted)),
          const SizedBox(height: 18),
          OutlineBigButton(
            icon: Symbols.edit_note_rounded,
            title: session.notes.isEmpty ? tr(S.addNote) : '${tr(S.addNote)} (${session.notes.length})',
            subtitle: tr(S.addNoteHint),
            onPressed: _addNote,
          ),
          const SizedBox(height: 10),
          OutlineBigButton(
            icon: Symbols.flag_rounded,
            title: session.marks == 0 ? tr(S.markMoment) : '${tr(S.markMoment)} (${session.marks})',
            subtitle: tr(S.markMomentHint),
            onPressed: () async {
              await ref.read(sessionProvider.notifier).mark();
              showMessage(tr(S.momentMarked));
            },
          ),
        ],
      ),
    );
  }
}

/// Cât a trecut de la pornire, lângă punctul roșu.
class _RecordingTime extends StatelessWidget {
  const _RecordingTime(this.time);

  final String time;

  @override
  Widget build(BuildContext context) => Container(
    height: 46,
    padding: const EdgeInsets.symmetric(horizontal: 16),
    decoration: ShapeDecoration(color: AppColors.recordingSoft, shape: const StadiumBorder()),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 12,
          height: 12,
          decoration: BoxDecoration(color: AppColors.recording, shape: BoxShape.circle),
        ),
        const SizedBox(width: 9),
        MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.4,
          child: Text(
            time,
            style: TextStyle(fontSize: 21, fontWeight: FontWeight.w600, fontFeatures: tabular, color: AppColors.recordingText),
          ),
        ),
      ],
    ),
  );
}

/// Nota scrisă în timpul sesiunii; se închide cu textul ei sau cu `null`.
class _NoteDialog extends StatefulWidget {
  const _NoteDialog();

  @override
  State<_NoteDialog> createState() => _NoteDialogState();
}

class _NoteDialogState extends State<_NoteDialog> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    return AlertDialog(
      scrollable: true,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
      title: ExcludeSemantics(child: FitWords.text(tr(S.addNote))),
      content: Semantics(
        container: true,
        label: tr(S.addNote),
        child: TextField(
          controller: _text,
          autofocus: true,
          maxLines: 3,
          style: const TextStyle(fontSize: 19),
          decoration: InputDecoration(
            hint: ExcludeSemantics(
              child: FitWords.text(tr(S.notePlaceholder), style: TextStyle(fontSize: 19, color: AppColors.textMuted)),
            ),
          ),
        ),
      ),
      actionsPadding: DialogButtons.padding,
      actions: [
        DialogButtons(
          cancelLabel: tr(S.cancel),
          onCancel: () => Navigator.pop(context),
          confirmLabel: tr(S.save),
          onConfirm: () => Navigator.pop(context, _text.text),
        ),
      ],
    );
  }
}
