import '../l10n/messages.dart';

import 'dart:async';

import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../services/feedback.dart';

/// Acțiunea principală, cu țintă mare, focus de tastatură și confirmare pe telefon.
/// Ignoră apăsările repetate într-un interval scurt, ca tremurul să nu deschidă două ecrane.
class GradientButton extends StatefulWidget {
  const GradientButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.height = AppSizes.buttonHeight,
    this.danger = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final double height;
  final bool danger;

  @override
  State<GradientButton> createState() => _GradientButtonState();
}

class _GradientButtonState extends State<GradientButton> {
  Timer? _repeatGuard;

  @override
  void dispose() {
    _repeatGuard?.cancel();
    super.dispose();
  }

  void _activate() {
    if (_repeatGuard?.isActive ?? false) return;
    _repeatGuard = Timer(const Duration(milliseconds: 650), () {});
    Haptics.light();
    widget.onPressed?.call();
  }

  @override
  Widget build(BuildContext context) {
    final style = FilledButton.styleFrom(
      minimumSize: Size.fromHeight(widget.height),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      backgroundColor: widget.danger ? AppColors.recording : AppColors.accent,
      foregroundColor: widget.danger && !AppColors.isDark ? Colors.white : AppColors.onAccent,
      textStyle: TextStyle(fontFamily: UiMessages.fontFamily, fontSize: 20, fontWeight: FontWeight.w800),
    );
    final label = Text(widget.label, textAlign: TextAlign.center);
    if (widget.icon != null) {
      return FilledButton.icon(
        onPressed: widget.onPressed == null ? null : _activate,
        style: style,
        icon: Icon(widget.icon, size: 28),
        label: label,
      );
    }
    return FilledButton(onPressed: widget.onPressed == null ? null : _activate, style: style, child: label);
  }
}
