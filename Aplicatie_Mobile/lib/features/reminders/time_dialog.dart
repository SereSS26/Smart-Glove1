import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/fit_words.dart';
import '../../core/leave_guard.dart';
import '../../core/theme.dart';
import '../../data/medications.dart';
import '../../l10n/messages.dart';

/// Cere o oră, „HH:mm”; null = omul a renunțat. Ora se scrie cu cifre, nu cere rotirea precisă a unui cadran.
Future<String?> pickTime(BuildContext context, String initial) => showDialog<String>(
  context: context,
  builder: (_) => _TimeDialog(initial: initial),
);

/// Fereastra din Flutter are înălțime fixă: cu text mare, butonul ei de salvare rămâne în afara ecranului. Asta crește
/// odată cu textul.
class _TimeDialog extends StatefulWidget {
  const _TimeDialog({required this.initial});

  final String initial;

  @override
  State<_TimeDialog> createState() => _TimeDialogState();
}

class _TimeDialogState extends State<_TimeDialog> {
  late final _hour = TextEditingController(text: widget.initial.split(':').first);
  late final _minute = TextEditingController(text: widget.initial.split(':').last);
  late final _hourFocus = _selecting(_hour), _minuteFocus = _selecting(_minute);
  bool _wrong = false;

  /// Cifrele arabe devin 0–9; orice altceva nu se scrie.
  static final _digits = [
    TextInputFormatter.withFunction(
      (_, typed) => typed.copyWith(
        text: typed.text.replaceAllMapped(RegExp('[\u0660-\u0669\u06F0-\u06F9]'), (digit) => '${digit[0]!.codeUnitAt(0) & 15}'),
      ),
    ),
    FilteringTextInputFormatter.digitsOnly,
    LengthLimitingTextInputFormatter(2),
  ];

  /// Câmpul atins își alege singur cifrele: se scrie direct peste ele.
  FocusNode _selecting(TextEditingController text) {
    final node = FocusNode();
    return node..addListener(() => node.hasFocus ? _selectAll(text) : null);
  }

  void _selectAll(TextEditingController text) => text.selection = TextSelection(baseOffset: 0, extentOffset: text.text.length);

  @override
  void dispose() {
    for (final controller in [_hour, _minute]) {
      controller.dispose();
    }
    for (final node in [_hourFocus, _minuteFocus]) {
      node.dispose();
    }
    super.dispose();
  }

  void _done() {
    final h = int.tryParse(_hour.text), m = int.tryParse(_minute.text);
    if (h == null || h > 23 || m == null || m > 59) return setState(() => _wrong = true);
    Navigator.pop(context, hm(h, m));
  }

  Widget _field(TextEditingController text, FocusNode focus, {required String label, required bool last}) => Expanded(
    child: Column(
      children: [
        // Cifrele sunt deja mari; restul ferestrei crește odată cu textul.
        MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.35,
          child: Semantics(
            container: true,
            label: label,
            child: TextField(
              controller: text,
              focusNode: focus,
              autofocus: !last,
              keyboardType: TextInputType.number,
              textInputAction: last ? TextInputAction.done : TextInputAction.next,
              inputFormatters: _digits,
              textAlign: TextAlign.center,
              style: AppText.display(36).copyWith(fontFeatures: tabular),
              decoration: const InputDecoration(contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 14)),
              onTap: () => _selectAll(text),
              onChanged: (typed) {
                if (_wrong) setState(() => _wrong = false);
                if (!last && typed.length == 2) _minuteFocus.requestFocus();
              },
              onSubmitted: (_) => last ? _done() : _minuteFocus.requestFocus(),
            ),
          ),
        ),
        const SizedBox(height: 6),
        ExcludeSemantics(
          child: FitWords.text(label, style: TextStyle(fontSize: 15, color: AppColors.textMuted)),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    final words = MaterialLocalizations.of(context);
    return AlertDialog(
      scrollable: true,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
      title: FitWords.text(tr('Ora din programul tău')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            // Și în arabă, ora stă înaintea minutelor.
            textDirection: TextDirection.ltr,
            children: [
              _field(_hour, _hourFocus, label: words.timePickerHourLabel, last: false),
              ExcludeSemantics(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(8, 12, 8, 0),
                  child: Text(':', textScaler: TextScaler.noScaling, style: AppText.display(36)),
                ),
              ),
              _field(_minute, _minuteFocus, label: words.timePickerMinuteLabel, last: true),
            ],
          ),
          if (_wrong)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Semantics(
                liveRegion: true,
                child: FitWords.text(
                  tr('Scrie o oră între 00:00 și 23:59.'),
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500, color: AppColors.badFg),
                ),
              ),
            ),
        ],
      ),
      actionsPadding: DialogButtons.padding,
      actions: [
        DialogButtons(cancelLabel: tr('Renunță'), onCancel: () => Navigator.pop(context), confirmLabel: tr('Gata'), onConfirm: _done),
      ],
    );
  }
}
