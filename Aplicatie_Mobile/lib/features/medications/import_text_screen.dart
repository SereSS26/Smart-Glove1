import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../l10n/messages.dart';
import '../../core/fit_words.dart';
import '../../core/leave_guard.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../ui/ui.dart';
import 'review_medications_screen.dart';

/// „Importă din notițe”: lipești textul rețetei (din Notițe, WhatsApp, Keep) și aplicația găsește medicamentele.
class ImportTextScreen extends StatefulWidget {
  const ImportTextScreen({super.key, this.initial = '', this.fromScan = false});

  final String initial;

  /// Textul vine din scanare și nu s-a găsit nimic: îl poți corecta aici.
  final bool fromScan;

  @override
  State<ImportTextScreen> createState() => _ImportTextScreenState();
}

class _ImportTextScreenState extends State<ImportTextScreen> {
  late final _text = TextEditingController(text: widget.initial);
  bool _nothing = false;

  @override
  void initState() {
    super.initState();
    _nothing = widget.fromScan;
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      if (!mounted) return;
      final t = data?.text?.trim();
      if (t == null || t.isEmpty) return;
      setState(() {
        _text.text = _text.text.trim().isEmpty ? t : '${_text.text.trim()}\n$t';
        _nothing = false;
      });
    } catch (_) {}
  }

  Future<void> _find() async {
    FocusScope.of(context).unfocus();
    await openReview(context, _text.text, onNothing: () => setState(() => _nothing = true));
  }

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    return UnsavedGuard(
      changed: _text.text.trim() != widget.initial.trim(),
      child: Scaffold(
        body: AppPage(
          title: widget.fromScan ? tr('Corectează textul') : tr('Importă din notițe'),
          subtitle: widget.fromScan
              ? tr('Asta am citit din poză. Corectează ce e greșit.')
              : tr('Lipește textul rețetei: câte un medicament pe rând.'),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          children: [
            OutlineBigButton(
              icon: Symbols.content_paste_rounded,
              title: tr('Lipește'),
              subtitle: tr('textul copiat din altă aplicație'),
              onPressed: _paste,
            ),
            const SizedBox(height: 12),
            Semantics(
              container: true,
              label: tr('Lipește textul rețetei: câte un medicament pe rând.'),
              child: TextField(
                controller: _text,
                minLines: 6,
                maxLines: 14,
                style: const TextStyle(fontSize: 18, height: 1.4),
                decoration: InputDecoration(
                  hint: ExcludeSemantics(
                    child: FitWords.text(
                      tr('ex.\nMadopar 250 mg 1 cp de 3 ori pe zi\nRivotril 0,5 mg ½ cp la culcare'),
                      style: TextStyle(fontSize: 18, height: 1.4, color: AppColors.textMuted),
                    ),
                  ),
                ),
                onChanged: (_) => setState(() => _nothing = false),
              ),
            ),
            if (_nothing) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: ShapeDecoration(color: AppColors.warningBg, shape: smooth(16)),
                child: Text(
                  tr('Nu am găsit niciun medicament. Scrie fiecare medicament pe un rând, cu concentrația (ex. 250 mg) și doza.'),
                  style: TextStyle(fontSize: 16, color: AppColors.warningFg, fontWeight: FontWeight.w600),
                ),
              ),
            ],
            const SizedBox(height: 20),
            GradientButton(
              label: tr('Caută medicamentele'),
              icon: Symbols.search_rounded,
              onPressed: _text.text.trim().isEmpty ? null : _find,
            ),
            const SizedBox(height: 16),
            Text(
              tr('Merge și direct din altă aplicație: alegi textul, apeși „Trimite” și alegi Smart Glove.'),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 15, color: AppColors.textMuted),
            ),
          ],
        ),
      ),
    );
  }
}
