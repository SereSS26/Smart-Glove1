import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../core/fit_words.dart';
import '../core/tap_pause.dart';
import '../core/theme.dart';
import '../l10n/messages.dart';

/// Câmpul de căutare: o capsulă albă cu lupă. Cât scrii, în dreapta stă butonul care șterge; altfel, microfonul, dacă are.
class SearchField extends StatefulWidget {
  const SearchField({super.key, required this.hint, required this.onChanged, this.onMicrophone});

  final String hint;
  final ValueChanged<String> onChanged;

  /// Deschide asistentul, care ascultă.
  final VoidCallback? onMicrophone;

  @override
  State<SearchField> createState() => _SearchFieldState();
}

class _SearchFieldState extends State<SearchField> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _changed() {
    setState(() {});
    widget.onChanged(_text.text);
  }

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    final shape = OutlineInputBorder(borderRadius: BorderRadius.circular(28), borderSide: BorderSide.none);
    Widget button(IconData icon, String label, VoidCallback onPressed) => IconButton(
      tooltip: label,
      onPressed: onPressed,
      icon: Icon(icon, size: 24, fill: 1, color: AppColors.textMuted),
    );
    return Semantics(
      container: true,
      label: widget.hint,
      child: DecoratedBox(
        decoration: ShapeDecoration(shape: const StadiumBorder(), shadows: AppShadows.card),
        child: TextField(
          controller: _text,
          onChanged: (_) => _changed(),
          textInputAction: TextInputAction.search,
          style: const TextStyle(fontSize: 17.5),
          decoration: InputDecoration(
            hint: ExcludeSemantics(
              child: FitWords.text(widget.hint, style: TextStyle(fontSize: 17.5, color: AppColors.textMuted)),
            ),
            fillColor: AppColors.floating,
            contentPadding: const EdgeInsets.symmetric(vertical: 16),
            prefixIcon: Padding(
              padding: const EdgeInsetsDirectional.only(start: 18, end: 10),
              child: Icon(Symbols.search_rounded, size: 24, color: AppColors.text),
            ),
            suffixIcon: _text.text.isNotEmpty
                // În locul lui apare microfonul: a doua atingere a unei mâini care tremură nu-l pornește.
                ? button(
                    Symbols.cancel_rounded,
                    tr('Șterge textul'),
                    steady(context, () {
                      _text.clear();
                      _changed();
                    })!,
                  )
                : widget.onMicrophone == null
                ? null
                : button(Symbols.mic_rounded, tr('Vorbește cu asistentul'), widget.onMicrophone!),
            enabledBorder: shape,
            border: shape,
            focusedBorder: shape.copyWith(borderSide: BorderSide(color: AppColors.accentIcon, width: 2)),
          ),
        ),
      ),
    );
  }
}
