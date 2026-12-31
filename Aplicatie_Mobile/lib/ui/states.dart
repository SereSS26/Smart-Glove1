import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../core/theme.dart';
import '../core/widgets.dart';
import '../l10n/messages.dart';

/// Cartonaș care se încarcă: bare șterse care pulsează lin, sau stau pe loc dacă animațiile sunt oprite.
class SkeletonCard extends StatefulWidget {
  const SkeletonCard({super.key, this.lines = 3});

  final int lines;

  @override
  State<SkeletonCard> createState() => _SkeletonCardState();
}

class _SkeletonCardState extends State<SkeletonCard> with SingleTickerProviderStateMixin {
  late final _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 900), lowerBound: 0.45);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    MediaQuery.disableAnimationsOf(context) ? _pulse.value = 0.8 : _pulse.repeat(reverse: true);
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    return Semantics(
      label: tr('Se încarcă…'),
      child: AppCard(
        child: FadeTransition(
          opacity: _pulse,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < widget.lines; i++) ...[
                if (i > 0) const SizedBox(height: 14),
                FractionallySizedBox(
                  alignment: AlignmentDirectional.centerStart,
                  widthFactor: i == 0 ? 0.5 : (i.isOdd ? 0.95 : 0.75),
                  child: Container(
                    height: i == 0 ? 20 : 14,
                    decoration: BoxDecoration(color: AppColors.track, borderRadius: BorderRadius.circular(7)),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Ceva n-a mers, cu butonul care încearcă din nou.
class ErrorCard extends StatelessWidget {
  const ErrorCard({super.key, required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    return AppCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            liveRegion: true,
            child: Row(
              children: [
                Icon(Symbols.cloud_off_rounded, size: 30, color: AppColors.warningFg),
                const SizedBox(width: 12),
                Expanded(child: Text(message, style: const TextStyle(fontSize: 17, height: 1.35))),
              ],
            ),
          ),
          const SizedBox(height: 14),
          OutlineBigButton(icon: Symbols.refresh_rounded, title: tr('Încearcă din nou'), centered: true, onPressed: onRetry),
        ],
      ),
    );
  }
}
