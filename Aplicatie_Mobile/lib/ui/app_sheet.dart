import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../core/fit_words.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import '../l10n/messages.dart';
import 'gradient_button.dart';

/// Deschide o foaie de jos. Se închide din butonul ei rotund, trasă în jos sau atingând în afara ei.
Future<T?> showAppSheet<T>(BuildContext context, WidgetBuilder builder) =>
    showModalBottomSheet<T>(context: context, useSafeArea: true, isScrollControlled: true, barrierLabel: tr('Închide'), builder: builder);

/// Conținutul unei foi de jos: titlul și butonul de închidere rămân pe loc, iar restul se derulează până la marginea ecranului.
class AppSheet extends StatelessWidget {
  const AppSheet({super.key, required this.title, this.subtitle, required this.children});

  final String title;
  final String? subtitle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    // Jos: linia telefonului sau tastatura.
    final bottom = math.max(MediaQuery.paddingOf(context).bottom, MediaQuery.viewInsetsOf(context).bottom);
    return CardTone(
      color: AppColors.floating,
      child: InputDecorationTheme(
        data: Theme.of(context).inputDecorationTheme.copyWith(fillColor: AppColors.floating),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Liniuța de sus arată că foaia se poate trage.
            Align(
              heightFactor: 1,
              child: Container(
                width: 36,
                height: 5,
                margin: const EdgeInsets.only(top: 6),
                decoration: ShapeDecoration(color: AppColors.mutedDot.withValues(alpha: 0.45), shape: const StadiumBorder()),
              ),
            ),
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(20, 5, 12, 5),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Container(
                      constraints: const BoxConstraints(minHeight: AppSizes.touchTarget),
                      alignment: AlignmentDirectional.centerStart,
                      // Titlul stă pe loc, deci crește mai puțin decât restul: la text foarte mare, lista are și ea loc.
                      child: MediaQuery.withClampedTextScaling(
                        maxScaleFactor: 1.5,
                        child: Semantics(header: true, child: FitWords.text(title, style: Theme.of(context).textTheme.titleLarge)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  RoundIconButton(
                    icon: Symbols.close_rounded,
                    label: tr('Închide'),
                    size: 42,
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(AppSizes.pagePadding, 2, AppSizes.pagePadding, 18 + bottom),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (subtitle != null)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(4, 0, 4, 14),
                        child: FitWords.text(subtitle!, style: TextStyle(fontSize: 16, height: 1.35, color: AppColors.textMuted)),
                      ),
                    ...children,
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// O alegere despre datele omului: ce se întâmplă, apoi cele două răspunsuri. `true` = [yes].
class ConsentSheet extends StatelessWidget {
  const ConsentSheet({super.key, required this.title, required this.text, required this.yes, required this.no});

  final String title, text;
  final ({String label, IconData icon}) yes, no;

  @override
  Widget build(BuildContext context) => AppSheet(
    title: title,
    children: [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Text(text, style: const TextStyle(fontSize: 18, height: 1.4)),
      ),
      const SizedBox(height: 20),
      GradientButton(label: yes.label, icon: yes.icon, onPressed: () => Navigator.pop(context, true)),
      const SizedBox(height: 10),
      OutlineBigButton(icon: no.icon, title: no.label, centered: true, onPressed: () => Navigator.pop(context, false)),
      const SizedBox(height: 14),
      Text(
        tr('Poți schimba oricând din Setări › Datele mele.'),
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 15, color: AppColors.textMuted),
      ),
    ],
  );
}
