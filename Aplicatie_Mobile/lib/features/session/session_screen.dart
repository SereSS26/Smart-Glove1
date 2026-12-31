import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../l10n/messages.dart';
import '../../app.dart';
import '../../core/contract.dart';
import '../../core/format.dart';
import '../../core/leave_guard.dart';
import '../../core/strings.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../state/providers.dart';
import '../../ui/ui.dart';
import '../history/session_detail_screen.dart';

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
    final controller = TextEditingController();
    final String? text;
    try {
      text = await showDialog<String>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(tr(S.addNote)),
          content: TextField(
            controller: controller,
            autofocus: true,
            maxLines: 3,
            style: const TextStyle(fontSize: 19),
            decoration: InputDecoration(hintText: tr(S.notePlaceholder)),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: Text(tr(S.cancel), style: TextStyle(fontSize: 18)),
            ),
            FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size(120, 56)),
              onPressed: () => Navigator.pop(c, controller.text),
              child: Text(tr(S.save), style: TextStyle(fontSize: 18)),
            ),
          ],
        ),
      );
    } finally {
      controller.dispose();
    }
    if (text == null || text.trim().isEmpty) return;
    await ref.read(sessionProvider.notifier).addNote(text);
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
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(AppSizes.pagePadding, 16, AppSizes.pagePadding, 20),
            children: [
              BackHeader(title: tr(S.session)),
              const SizedBox(height: 16),
              const SkeletonCard(),
            ],
          ),
        ),
      );
    }
    final p = live.stale ? null : live.packet;
    final muted = TextStyle(fontSize: 17, color: AppColors.textMuted);

    // Ieșirea din ecran nu oprește sesiunea; butonul de jos din Live duce înapoi aici.
    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(AppSizes.pagePadding, 16, AppSizes.pagePadding, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (simulated) ...[SimulatedBanner(tr(S.simulatedBanner)), const SizedBox(height: 10)],
              // Antet roșu: înregistrare + cronometru. Săgeata duce înapoi la Live, sesiunea continuă.
              Container(
                constraints: const BoxConstraints(minHeight: 64),
                padding: const EdgeInsetsDirectional.only(start: 6, end: 16),
                decoration: BoxDecoration(
                  color: AppColors.recordingSoft,
                  borderRadius: BorderRadius.circular(AppSizes.radius),
                  border: Border.all(color: AppColors.recordingBorder),
                ),
                child: Row(
                  children: [
                    IconButton(
                      iconSize: 26,
                      tooltip: tr('Înapoi la Live, sesiunea continuă'),
                      constraints: const BoxConstraints(minWidth: AppSizes.touchTarget, minHeight: AppSizes.touchTarget),
                      onPressed: () => Navigator.of(context).pop(),
                      icon: Icon(Icons.arrow_back_rounded, color: AppColors.recordingText),
                    ),
                    Container(
                      width: 14,
                      height: 14,
                      decoration: BoxDecoration(color: AppColors.recording, shape: BoxShape.circle),
                    ),
                    const SizedBox(width: 10),
                    // Cu text mărit, eticheta și cronometrul se micșorează proporțional ca să încapă pe rând.
                    Expanded(
                      flex: 5,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: AlignmentDirectional.centerStart,
                        child: Text(
                          tr(S.recording).toUpperCase(),
                          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, letterSpacing: 1.2, color: AppColors.recordingText),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      flex: 4,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: AlignmentDirectional.centerEnd,
                        child: Text(
                          Fmt.clock(DateTime.now().difference(session.startedAt)),
                          style: TextStyle(
                            fontSize: 34,
                            fontWeight: FontWeight.w800,
                            fontFeatures: tabular,
                            color: AppColors.recordingText,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 12,
                      runSpacing: 8,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            if (p != null && p.hasTremor)
                              Text(
                                Fmt.hz(p.frequencyHz),
                                style: const TextStyle(fontSize: 48, fontWeight: FontWeight.w800, height: 1, fontFeatures: tabular),
                              )
                            else
                              // Fără tremor sau fără date: o liniuță discretă, nu o cifră mare.
                              Text(
                                '–',
                                style: TextStyle(fontSize: 44, fontWeight: FontWeight.w700, height: 1.18, color: AppColors.textMuted),
                              ),
                            const SizedBox(width: 6),
                            if (p != null && p.hasTremor)
                              Text(
                                'Hz',
                                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: AppColors.textMuted),
                              ),
                          ],
                        ),
                        Column(
                          crossAxisAlignment: MediaQuery.textScalerOf(context).scale(16) > 20
                              ? CrossAxisAlignment.start
                              : CrossAxisAlignment.end,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (p != null) SeverityChip(Severity.fromIndex(p.tremorIndex)) else Text(tr(S.noData), style: muted),
                            const SizedBox(height: 6),
                            Text.rich(
                              TextSpan(
                                text: '${tr(S.index)} ',
                                style: muted,
                                children: [
                                  TextSpan(
                                    text: p == null ? '—' : '${p.tremorIndex}',
                                    style: TextStyle(color: AppColors.text, fontWeight: FontWeight.w700),
                                  ),
                                  const TextSpan(text: '/100'),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TrendChart(values: live.history, threshold: threshold, height: 64),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              SectionLabel(tr(S.whatAreYouDoing)),
              const SizedBox(height: 10),
              ChoiceTiles<HandState>(
                height: 64,
                options: [for (final a in HandState.values) Choice(a, a.label[0].toUpperCase() + a.label.substring(1))],
                selected: session.activity,
                onChanged: (a) => ref.read(sessionProvider.notifier).setActivity(a),
              ),
              const SizedBox(height: 8),
              Text(tr(S.activityHints[session.activity.code]), style: TextStyle(fontSize: 16, color: AppColors.textMuted)),
              const SizedBox(height: 14),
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
              const SizedBox(height: 20),
              GradientButton(label: tr(S.stopSession), icon: Symbols.stop_rounded, danger: true, height: 68, onPressed: _stop),
            ],
          ),
        ),
      ),
    );
  }
}
