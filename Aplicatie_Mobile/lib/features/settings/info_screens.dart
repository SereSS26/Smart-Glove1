import 'package:flutter/material.dart';

import '../../l10n/messages.dart';
import '../../core/fit_words.dart';
import '../../core/strings.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';

/// Pagină simplă de text: antet + secțiuni cu titlu și paragrafe.
class _TextPage extends StatelessWidget {
  const _TextPage({required this.title, required this.sections});

  final String title;
  final List<(String, String)> sections;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(AppSizes.pagePadding, 16, AppSizes.pagePadding, 24),
          children: [
            BackHeader(title: title),
            const SizedBox(height: 16),
            for (final (heading, body) in sections) ...[
              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FitWords.text(heading, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 6),
                    FitWords.text(body, style: const TextStyle(fontSize: 18, height: 1.4)),
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],
          ],
        ),
      ),
    );
  }
}

class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    return _TextPage(
      title: tr(S.about),
      sections: [
        (tr(S.disclaimerTitle), tr(S.disclaimerBody)),
        (tr('Datele tale'), tr(S.dataPolicy)),
        (
          tr('Ce măsoară'),
          tr('Frecvența tremorului (în Hz), intensitatea lui pe o scară de la 0 la 100 și îndoirea degetului mare și a arătătorului.'),
        ),
        (tr('Echipa Smart Glove'), tr('Proiect realizat de Artur, Solo și Alina.')),
      ],
    );
  }
}

class InstructionsScreen extends StatelessWidget {
  const InstructionsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    return _TextPage(
      title: tr(S.instructions),
      sections: [
        (
          tr('1. Pune mănușa'),
          tr('Cei doi senzori flex urmăresc degetul mare și arătătorul. Giroscopul este la baza palmei. Pornește mănușa.'),
        ),
        (
          tr('2. Conectează'),
          tr(
            'Pornește Bluetooth-ul telefonului, apoi deschide Setări › Mănușă și apasă „Caută mănușa”. De data viitoare se leagă singură. În browser poți încerca aplicația cu date simulate.',
          ),
        ),
        (tr('3. Calibrează'), tr('O dată pe zi sau când pui mănușa: mână deschisă, pumn strâns, apoi mâna nemișcată 2 secunde.')),
        (
          tr('4. Înregistrează'),
          tr(
            'În Live apasă Pornește o sesiune. Alege ce faci (repaus, postură, acțiune), adaugă o notă dacă vrei și oprește sesiunea la final.',
          ),
        ),
        (tr('5. Arată medicului'), tr('În Istoric deschide o sesiune și apasă Trimite raport PDF. Alegi tu cui îl trimiți.')),
        (tr('Alerte'), tr('Când tremorul stă peste prag 5 secunde, telefonul îți arată o notificare. Pragul îl schimbi din Setări.')),
      ],
    );
  }
}
