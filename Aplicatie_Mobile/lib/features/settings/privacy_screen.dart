import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../core/fit_words.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../l10n/messages.dart';
import '../../state/assistant_providers.dart';
import '../../state/providers.dart';
import '../../state/voice_providers.dart';
import '../../ui/ui.dart';

/// Ce se întâmplă cu datele, pe înțelesul tuturor: ce rămâne pe telefon, ce urcă în cont, cine le vede.
class PrivacyScreen extends ConsumerWidget {
  const PrivacyScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tr = translationsOf(context);
    final sections = [
      (
        Symbols.smartphone_rounded,
        tr('Rămân doar pe telefon'),
        tr(
          'Măsurătorile secundă cu secundă, întrebările pentru medic, pozele rețetelor (textul se citește direct pe telefon) și contactul de urgență, care e criptat.',
        ),
      ),
      (
        Symbols.cloud_done_rounded,
        tr('Se salvează în contul tău'),
        tr(
          'Numele, vârsta, diagnosticul și e-mailul, mediile pe minut ale tremorului, rezultatele testelor, medicamentele, dozele, stările ON / OFF și impacturile. Se păstrează pe serverul Supabase al aplicației, prin legătură criptată.',
        ),
      ),
      (
        Symbols.visibility_rounded,
        tr('Cine le vede'),
        tr(
          'Tu și medicii cărora le-ai dat codul. Poți opri oricând accesul unui medic, iar codul vechi nu mai merge. Modul demonstrativ nu trimite nimic.',
        ),
      ),
      (
        Symbols.mic_rounded,
        tr('Vocea ta'),
        tr(
          'Înregistrarea nu se salvează. Dacă ești de acord, merge criptat la serverul de analiză, care o prelucrează în memorie și o șterge imediat. Dacă nu, o analizează telefonul.',
        ),
      ),
      (
        Symbols.record_voice_over_rounded,
        tr('Ce îi spui asistentului'),
        tr(
          'Vocea devine text cu dictarea telefonului sau a browserului, de obicei pe serverele Apple sau Google. Aplicația primește doar textul, înțelege comanda pe telefon și nu păstrează înregistrarea.',
        ),
      ),
      (
        Symbols.gavel_rounded,
        tr('Drepturile tale'),
        tr('Poți descărca datele ca PDF sau CSV din Istoric și poți șterge definitiv contul, cu toate datele lui, din Setări.'),
      ),
      (
        Symbols.health_and_safety_rounded,
        tr('Nu este dispozitiv medical'),
        tr('Aplicația ajută la urmărirea simptomelor. Nu pune diagnostice și nu înlocuiește consultația la medic.'),
      ),
    ];
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(AppSizes.pagePadding, 16, AppSizes.pagePadding, 24),
              children: [
                BackHeader(title: tr('Datele mele')),
                const SizedBox(height: 16),
                if (ref.watch(authProvider)?.isPatient ?? false) ...[
                  SettingsGroup(
                    children: [
                      if (ref.watch(voiceApiProvider) != null)
                        SwitchRow(
                          title: tr('Analiza vocii pe server'),
                          subtitle: tr('Oprită: telefonul analizează singur vocea.'),
                          value: ref.watch(voiceUploadConsentProvider) ?? false,
                          onChanged: (v) => ref.read(voiceUploadConsentProvider.notifier).set(v),
                        ),
                      SwitchRow(
                        title: tr('Dictarea pentru asistent'),
                        subtitle: tr('Vocea devine text prin serviciul telefonului. Oprită: scrii sau apeși.'),
                        value: ref.watch(dictationConsentProvider) ?? false,
                        onChanged: (v) => ref.read(dictationConsentProvider.notifier).set(v),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                ],
                for (final (icon, title, body) in sections) ...[
                  AppCard(
                    padding: const EdgeInsets.all(18),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(icon, size: 28, color: AppColors.accentDark),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              FitWords.text(title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, height: 1.25)),
                              const SizedBox(height: 6),
                              FitWords.text(body, style: const TextStyle(fontSize: 17, height: 1.4)),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
