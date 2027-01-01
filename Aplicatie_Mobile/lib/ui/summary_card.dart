import 'package:flutter/material.dart';

import '../core/adaptive_row.dart';
import '../core/fit_words.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import '../l10n/messages.dart';
import 'metrics.dart';
import 'settings_rows.dart';

/// Un cartonaș al rezumatului: numele și cifra în stânga, desenul în dreapta; sub linii, alte cifre și o propoziție.
/// Lumina din jurul lui are culoarea categoriei. Apăsat, deschide pagina ei.
class SummaryCard extends StatelessWidget {
  const SummaryCard({
    super.key,
    required this.name,
    required this.tint,
    required this.drawing,
    required this.onTap,
    this.value,
    this.note,
    this.second,
    this.lines = const [],
    this.facts = const [],
    this.sentence,
    this.action,
  });

  final String name;
  final String? value;

  /// Mic, lângă cifră: când a fost măsurată.
  final String? note;

  /// A doua cifră, sub prima: numele și valoarea ei.
  final (String, String)? second;

  /// În loc de cifre: câte un rând pentru fiecare culoare din desen, cu ce înseamnă ea.
  final List<(Color, String)> lines;
  final Color tint;
  final Widget drawing;
  final List<CardFact> facts;
  final String? sentence;

  /// Un buton care rezolvă ceva pe loc, fără să deschidă pagina.
  final Widget? action;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => AppCard(
    glow: tint,
    padding: EdgeInsets.zero,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          container: true,
          button: true,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: EdgeInsets.fromLTRB(18, 16, 18, action == null ? 18 : 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AdaptiveRow(
                    minChildWidth: 150,
                    side: ExcludeSemantics(child: drawing),
                    child: _text(),
                  ),
                  if (facts.isNotEmpty) ...[_line, MetricGrid(spacing: 12, children: facts)],
                  if (sentence != null) ...[_line, FitWords.text(sentence!, style: const TextStyle(fontSize: 15.5, height: 1.35))],
                ],
              ),
            ),
          ),
        ),
        if (action != null) Padding(padding: const EdgeInsets.fromLTRB(18, 0, 18, 18), child: action),
      ],
    ),
  );

  static const _line = Divider(height: 27);
  static const _strong = TextStyle(fontSize: 19, height: 1.3, fontWeight: FontWeight.w600);

  Widget _text() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          Flexible(child: FitWords.text(name, style: CardFact.label)),
          RowChevron(size: 18, color: AppColors.textMuted),
        ],
      ),
      const SizedBox(height: 1),
      if (value != null)
        FitWords(
          child: Text.rich(
            TextSpan(
              text: together(value!),
              children: [
                if (note != null)
                  TextSpan(
                    text: '  $note',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w400, color: AppColors.textMuted),
                  ),
              ],
            ),
            style: _strong,
          ),
        ),
      if (second case (final name, final value)?) ...[
        const SizedBox(height: 7),
        FitWords.text(name, style: CardFact.label),
        FitWords.text(value, style: CardFact.strong),
      ],
      for (final (color, text) in lines)
        Row(
          children: [
            Container(
              width: 13,
              height: 13,
              margin: const EdgeInsetsDirectional.only(end: 7),
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            Flexible(child: FitWords.text(text, style: _strong.copyWith(fontSize: 18))),
          ],
        ),
    ],
  );
}

/// Un rând din „Pentru tine”: o linie subțire, eticheta mică și roșie, apoi conținutul.
class ForYouRow extends StatelessWidget {
  const ForYouRow({super.key, required this.eyebrow, required this.child});

  /// Ceva de făcut: titlul, cât durează și un desen în dreapta. Apăsat, deschide locul lui.
  ForYouRow.link({
    super.key,
    required this.eyebrow,
    required String title,
    required String detail,
    required IconData icon,
    required Tint tint,
    required VoidCallback onTap,
  }) : child = _ForYouLink(title: title, detail: detail, icon: icon, tint: tint, onTap: onTap);

  final String eyebrow;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Divider(height: 29),
      Text(
        eyebrow.toUpperCase(),
        style: TextStyle(fontSize: 13.5, height: 1.3, fontWeight: FontWeight.w600, color: AppColors.healthRedFg),
      ),
      const SizedBox(height: 6),
      child,
    ],
  );
}

class _ForYouLink extends StatelessWidget {
  const _ForYouLink({required this.title, required this.detail, required this.icon, required this.tint, required this.onTap});

  final String title, detail;
  final IconData icon;
  final Tint tint;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    button: true,
    child: InkWell(
      borderRadius: BorderRadius.circular(AppSizes.tileRadius),
      onTap: onTap,
      child: AdaptiveRow(
        minChildWidth: 170,
        side: ExcludeSemantics(child: _picture()),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            FitWords.text(title, style: const TextStyle(fontSize: 18, height: 1.28, fontWeight: FontWeight.w600)),
            const SizedBox(height: 2),
            FitWords.text(detail, style: TextStyle(fontSize: 15, height: 1.3, color: AppColors.textMuted)),
          ],
        ),
      ),
    ),
  );

  Widget _picture() => Container(
    width: 104,
    height: 76,
    alignment: Alignment.center,
    decoration: ShapeDecoration(
      shape: smooth(AppSizes.tileRadius),
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color.lerp(tint.color, Colors.white, 0.34)!, tint.color],
      ),
    ),
    child: Icon(icon, size: 44, fill: 1, color: Colors.white),
  );
}

/// O cifră cu numele ei gri deasupra și o explicație gri dedesubt, pentru cartonașele rezumatului.
class CardFact extends StatelessWidget {
  const CardFact(this.name, this.value, {super.key, this.detail});

  final String name;
  final String value;
  final String? detail;

  static TextStyle get label => TextStyle(fontSize: 14.5, height: 1.3, fontWeight: FontWeight.w500, color: AppColors.textMuted);
  static const strong = TextStyle(fontSize: 16.5, height: 1.3, fontWeight: FontWeight.w600);

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      FitWords.text(name, style: label),
      FitWords.text(value, style: strong),
      if (detail != null) FitWords.text(detail!, style: TextStyle(fontSize: 14.5, height: 1.3, color: AppColors.textMuted)),
    ],
  );
}

/// Un cartonaș fixat: sus, numele colorat și ora; jos, cifra mare și un desen mic.
class PinnedCard extends StatelessWidget {
  const PinnedCard({
    super.key,
    required this.icon,
    required this.name,
    required this.tint,
    required this.when,
    required this.value,
    required this.unit,
    required this.onTap,
    this.drawing,
  });

  final IconData icon;
  final String name, when, value, unit;
  final Tint tint;
  final Widget? drawing;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    button: true,
    child: AppCard(
      padding: const EdgeInsetsDirectional.fromSTEB(18, 14, 14, 16),
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AdaptiveRow(
            side: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: FitWords.text(when, style: TextStyle(fontSize: 15, color: AppColors.textMuted)),
                ),
                const RowChevron(size: 20),
              ],
            ),
            child: Row(
              children: [
                Icon(icon, size: 21, fill: 1, color: tint.color),
                const SizedBox(width: 7),
                Flexible(
                  child: FitWords.text(
                    name,
                    style: TextStyle(fontSize: 17, height: 1.25, fontWeight: FontWeight.w600, color: tint.fg),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          AdaptiveRow(
            minChildWidth: 130,
            side: ExcludeSemantics(child: drawing ?? const SizedBox.shrink()),
            child: FitWords(
              child: Text.rich(
                TextSpan(
                  text: value,
                  children: [
                    TextSpan(
                      text: ' $unit',
                      style: TextStyle(
                        fontFamily: UiMessages.fontFamily,
                        fontSize: 16,
                        letterSpacing: 0,
                        fontWeight: FontWeight.w500,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ],
                ),
                style: AppText.display(30).copyWith(fontFeatures: tabular),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// Un rând singur, ca o capsulă albă: iconița colorată, numele și săgeata (ex. „Toate sesiunile”).
class CapsuleRow extends StatelessWidget {
  const CapsuleRow({super.key, required this.icon, required this.title, required this.onTap, this.color, this.detail});

  final IconData icon;
  final String title;
  final String? detail;
  final Color? color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    button: true,
    child: Material(
      color: AppColors.surface,
      shape: smooth(AppSizes.touchTarget / 2),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: AppSizes.touchTarget),
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(20, 8, 14, 8),
            child: Row(
              children: [
                Icon(icon, size: 24, fill: 1, color: color ?? AppColors.accentIcon),
                const SizedBox(width: 14),
                Expanded(child: FitWords.text(title, style: const TextStyle(fontSize: 17, height: 1.25))),
                if (detail != null) ...[
                  const SizedBox(width: 8),
                  Text(detail!, style: TextStyle(fontSize: 16, color: AppColors.textMuted)),
                ],
                const SizedBox(width: 4),
                const RowChevron(),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
