import '../l10n/messages.dart';

import 'dart:async';

import 'package:flutter/material.dart';

import '../core/fit_words.dart';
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
    final enabled = widget.onPressed != null;
    final style = FilledButton.styleFrom(
      minimumSize: Size.fromHeight(widget.height),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      backgroundColor: enabled ? Colors.transparent : AppColors.track,
      disabledBackgroundColor: AppColors.track,
      shadowColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      foregroundColor: Colors.white,
      textStyle: TextStyle(fontFamily: UiMessages.fontFamily, fontSize: 20, fontWeight: FontWeight.w800),
    );
    // Pe două rânduri, textul e cât rândul cel mai lung: iconița rămâne lângă el.
    final label = FitWords(
      child: Text(widget.label, textAlign: TextAlign.center, textWidthBasis: TextWidthBasis.longestLine),
    );
    final button = widget.icon != null
        ? FilledButton.icon(onPressed: enabled ? _activate : null, style: style, icon: Icon(widget.icon, size: 26), label: label)
        : FilledButton(onPressed: enabled ? _activate : null, style: style, child: label);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppSizes.buttonRadius),
        gradient: enabled ? (widget.danger ? AppColors.dangerGradient : AppColors.gradient) : null,
        boxShadow: enabled
            ? (widget.danger && !AppColors.isDark
                  ? const [BoxShadow(color: Color(0x2EA81B26), blurRadius: 14, offset: Offset(0, 5))]
                  : AppShadows.button)
            : const [],
      ),
      child: button,
    );
  }
}
