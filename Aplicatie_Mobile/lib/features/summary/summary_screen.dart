import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/responsive.dart';
import '../../core/tap_pause.dart';
import 'doses_page.dart';
import 'overview_page.dart';
import 'summary_data.dart';
import 'test_pages.dart';
import 'topic_bar.dart';
import 'tremor_page.dart';

/// Fila Rezumat: sus, rândul de cartonașe mici; dedesubt, pagina celui ales.
class SummaryScreen extends ConsumerStatefulWidget {
  const SummaryScreen({super.key, this.active = true});

  /// Fila se vede. Ascunsă, nu se redesenează la fiecare pachet al mănușii.
  final bool active;

  @override
  ConsumerState<SummaryScreen> createState() => _SummaryScreenState();
}

class _SummaryScreenState extends ConsumerState<SummaryScreen> {
  final _scroll = ScrollController();

  /// Înălțimea rândului de sus, cu marginile lui; crește odată cu textul din telefon.
  static const _barHeight = 82.0;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final topic = ref.watch(summaryTopicProvider);
    // O pagină nouă începe de sus.
    ref.listen(summaryTopicProvider, (_, _) {
      pauseTaps(context);
      if (_scroll.hasClients) _scroll.jumpTo(0);
    });
    final safe = MediaQuery.paddingOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        double edge(double maxWidth) =>
            math.max(AppBreakpoints.page(constraints.maxWidth, maxWidth: maxWidth).left, math.max(safe.left, safe.right) + 12);
        final margin = edge(topic == SummaryTopic.overview ? 960 : 720);
        final room = constraints.maxHeight - safe.vertical - _barHeight;
        return PageMargin(
          value: margin,
          child: CustomScrollView(
            controller: _scroll,
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              // Rândul de sus stă în același loc pe toate paginile, și pe tabletă.
              PinnedHeaderSliver(child: TopicBar(margin: edge(960))),
              SliverPadding(
                // Paginile fără cartonașe stau mai retrase, ca textul lor să respire.
                padding: EdgeInsets.fromLTRB(margin, 0, margin, safe.bottom + 28),
                sliver: SliverToBoxAdapter(
                  child: _Arriving(
                    key: ValueKey(topic),
                    child: switch (topic) {
                      SummaryTopic.overview => OverviewPage(active: widget.active),
                      SummaryTopic.tremor => TremorPage(active: widget.active, room: room),
                      SummaryTopic.doses => const DosesPage(),
                      SummaryTopic.voice => const VoicePage(),
                      SummaryTopic.tapping => const TappingPage(),
                    },
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Pagina aleasă apare lin, urcând puțin.
class _Arriving extends StatelessWidget {
  const _Arriving({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: MediaQuery.disableAnimationsOf(context) ? 1 : 0, end: 1),
    duration: const Duration(milliseconds: 260),
    curve: Curves.easeOutCubic,
    builder: (context, at, child) => Opacity(
      opacity: at,
      child: Transform.translate(offset: Offset(0, 14 * (1 - at)), child: child),
    ),
    child: child,
  );
}
