import 'package:flutter/material.dart';

import '../core/adaptive_row.dart';
import '../core/theme.dart';

/// Plăci una lângă alta, toate la fel de înalte pe un rând; cu text mare, una sub alta.
class TileGrid extends StatelessWidget {
  const TileGrid({super.key, required this.children, this.tileWidth = 145, this.maxColumns = 4});

  final List<Widget> children;

  /// Cea mai mică lățime a unei plăci, la text normal.
  final double tileWidth;
  final int maxColumns;

  static const _gap = 10.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final columns = AdaptiveRow.columns(context, constraints.maxWidth, tileWidth).clamp(1, maxColumns);
      return Column(
        spacing: _gap,
        children: [
          for (var start = 0; start < children.length; start += columns)
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: _gap,
                children: [
                  for (var i = start; i < start + columns; i++)
                    Expanded(child: i < children.length ? children[i] : const SizedBox.shrink()),
                ],
              ),
            ),
        ],
      );
    },
  );
}

/// O placă albă, plată, pe care se apasă.
class AppTile extends StatelessWidget {
  const AppTile({super.key, required this.onTap, required this.child, this.minHeight = 86, this.semanticsLabel});

  final VoidCallback onTap;
  final Widget child;
  final double minHeight;

  /// Implicit, textele de pe ea.
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    button: true,
    label: semanticsLabel,
    excludeSemantics: semanticsLabel != null,
    onTap: semanticsLabel == null ? null : onTap,
    child: Material(
      color: AppColors.surface,
      shape: smooth(18),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: minHeight),
          child: Padding(padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 12), child: child),
        ),
      ),
    ),
  );
}
