import 'dart:async';
import 'dart:math' show max;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../core/fit_words.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../l10n/messages.dart';
import '../../services/feedback.dart';
import '../../ui/ui.dart';

/// Ce se poate cere: pe rând, ce face apăsarea și cum se spune. Fiecare propoziție de aici e înțeleasă de asistent
/// în toate limbile aplicației (vezi `assistant_parser_test.dart`).
enum AssistantExample {
  dose(Symbols.check_circle_rounded, 'Am luat o doză', 'Am luat doza de dimineață'),
  medicine(Symbols.medication_rounded, 'Adaugă un medicament', 'Adaugă Levodopa 250 miligrame, la 8 și la 20'),
  state(Symbols.mood_rounded, 'Notează cum mă simt', 'Mă simt rigid'),
  test(Symbols.ecg_heart_rounded, 'Fă un test', 'Începe testul vocal'),
  today(Symbols.bar_chart_rounded, 'Vezi ziua de azi', 'Arată-mi ziua de azi'),
  report(Symbols.description_rounded, 'Pregătește consultația', 'Fă raportul pentru medic'),
  question(Symbols.help_rounded, 'O întrebare pentru medic', 'Notează o întrebare pentru medic'),
  help(Symbols.emergency_rounded, 'Am nevoie de ajutor', 'Mi-e rău, anunț-o pe fiica mea');

  const AssistantExample(this.icon, this._title, this._phrase);
  final IconData icon;
  final String _title;
  String get title => tr(_title);
  final String _phrase;
  String get phrase => tr(_phrase);

  Color get color => switch (this) {
    dose => AppColors.ok,
    medicine => AppColors.accent,
    state => AppColors.mod,
    test => AppColors.healthRed,
    today => AppColors.healthTeal,
    report => AppColors.healthIndigo,
    question => AppColors.healthPurple,
    help => AppColors.danger,
  };
}

enum AssistantTone { plain, done, warning, danger }

/// Un buton de sub o replică.
class AssistantOption {
  const AssistantOption(this.label, this.icon, this.run, {this.primary = false, this.danger = false, this.keepsVoice = false});

  final String label;
  final IconData icon;
  final FutureOr<void> Function() run;
  final bool primary;
  final bool danger;

  /// Butonul pornește chiar el microfonul.
  final bool keepsVoice;

  Widget button(VoidCallback onPressed) => primary || danger
      ? GradientButton(label: label, icon: icon, danger: danger, onPressed: onPressed)
      : OutlineBigButton(icon: icon, title: label, onPressed: onPressed);
}

/// Replica asistentului, mare cât să se citească de la o întindere de braț.
class AssistantReply extends StatelessWidget {
  const AssistantReply({super.key, required this.message, this.detail = '', this.tone = AssistantTone.plain, this.countdown});

  final String message;
  final String detail;
  final AssistantTone tone;

  /// Secundele rămase până la salvare.
  final ({int left, int total})? countdown;

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    final (background, foreground, icon) = switch (tone) {
      AssistantTone.plain => (AppColors.surface, AppColors.text, null),
      AssistantTone.done => (AppColors.okBg, AppColors.okFg, Symbols.check_circle_rounded),
      AssistantTone.warning => (AppColors.warningBg, AppColors.warningFg, Symbols.info_rounded),
      AssistantTone.danger => (AppColors.badBg, AppColors.badFg, Symbols.emergency_rounded),
    };
    return AppCard(
      color: background,
      child: Semantics(
        liveRegion: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (icon != null) ...[Icon(icon, size: 30, color: foreground), const SizedBox(width: 10)],
                Expanded(
                  child: FitWords.text(
                    message,
                    style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, height: 1.25, color: foreground),
                  ),
                ),
              ],
            ),
            if (detail.isNotEmpty) ...[
              const SizedBox(height: 8),
              FitWords.text(
                detail,
                style: TextStyle(fontSize: 18, height: 1.35, color: tone == AssistantTone.plain ? AppColors.textMuted : foreground),
              ),
            ],
            if (countdown case (:final left, :final total)?) ...[
              const SizedBox(height: 14),
              ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  value: left / total,
                  minHeight: 8,
                  backgroundColor: AppColors.track,
                  color: AppColors.healthIndigo,
                ),
              ),
              const SizedBox(height: 6),
              ExcludeSemantics(
                child: Text(tr('Se salvează singur în {0} s.', [left]), style: TextStyle(fontSize: 16, color: AppColors.textMuted)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Cât se ascultă: cuvintele apar pe măsură ce sunt înțelese. Sub o întrebare ([answering]), pe un singur rând, ca
/// întrebarea și butoanele ei să rămână pe loc.
class AssistantHearing extends StatelessWidget {
  const AssistantHearing({super.key, required this.text, required this.answering});

  final String text;
  final bool answering;

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    final words = FitWords.text(
      text.isEmpty ? tr('Te ascult…') : text,
      style: TextStyle(fontSize: answering ? 20 : 26, fontWeight: FontWeight.w800, height: 1.25, color: AppColors.text),
    );
    return AppCard(
      color: AppColors.healthIndigoSoft,
      padding: answering ? const EdgeInsets.symmetric(horizontal: 16, vertical: 12) : const EdgeInsets.all(16),
      child: answering
          ? Row(
              children: [
                Icon(Symbols.mic_rounded, size: 26, fill: 1, color: AppColors.healthIndigoFg),
                const SizedBox(width: 10),
                Expanded(child: words),
              ],
            )
          : ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 116),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  words,
                  if (text.isEmpty) ...[
                    const SizedBox(height: 10),
                    FitWords.text(
                      tr('De exemplu: „{0}”', [AssistantExample.dose.phrase]),
                      style: TextStyle(fontSize: 18, height: 1.35, color: AppColors.textMuted),
                    ),
                  ],
                ],
              ),
            ),
    );
  }
}

/// Lista cu tot ce se poate cere; fiecare rând se poate și apăsa.
class AssistantExamples extends StatelessWidget {
  const AssistantExamples({super.key, required this.onTap});

  final ValueChanged<AssistantExample> onTap;

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: SectionLabel(tr('Poți spune sau apăsa'))),
        const SizedBox(height: 8),
        SettingsGroup(
          icons: true,
          children: [
            for (final e in AssistantExample.values)
              NavRow(
                icon: e.icon,
                iconColor: e.color,
                title: e.title,
                subtitle: tr('„{0}”', [e.phrase]),
                danger: e == AssistantExample.help,
                onTap: () => onTap(e),
              ),
          ],
        ),
      ],
    );
  }
}

/// Bara de jos: scrisul, microfonul și ajutorul, mereu în același loc.
class AssistantControls extends StatelessWidget {
  const AssistantControls({
    super.key,
    required this.listening,
    required this.speaking,
    required this.level,
    required this.onMic,
    required this.onType,
    required this.onHelp,
    required this.typing,
    required this.onSend,
  });

  final bool listening;
  final bool speaking;
  final double level;
  final VoidCallback onMic, onType, onHelp, onSend;

  /// Câmpul de scris, când e deschis.
  final TextEditingController? typing;

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.tabBar,
        border: Border(top: hairline(AppColors.borderStrong)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (typing case final text?) ...[
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: text,
                      autofocus: true,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => onSend(),
                      style: const TextStyle(fontSize: 18),
                      decoration: InputDecoration(hintText: tr('Scrie ce ai nevoie'), hintMaxLines: 3),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    tooltip: tr('Trimite'),
                    style: IconButton.styleFrom(
                      minimumSize: const Size(AppSizes.touchTarget, AppSizes.touchTarget),
                      backgroundColor: AppColors.accentFill,
                      foregroundColor: Colors.white,
                    ),
                    onPressed: onSend,
                    icon: const Icon(Symbols.send_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 10),
            ],
            // Ca la bara de file: textul mare rămâne pentru răspuns, nu pentru etichetele butoanelor de jos.
            MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.35,
              child: Row(
                children: [
                  Expanded(
                    child: _SideButton(icon: Symbols.keyboard_rounded, label: tr('Scriu'), onTap: onType),
                  ),
                  Expanded(
                    flex: 2,
                    child: _MicButton(listening: listening, speaking: speaking, level: level, onTap: onMic),
                  ),
                  Expanded(
                    child: _SideButton(icon: Symbols.sos_rounded, label: tr('Ajutor'), color: AppColors.badFg, onTap: onHelp),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SideButton extends StatelessWidget {
  const _SideButton({required this.icon, required this.label, required this.onTap, this.color});

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) => InkWell(
    borderRadius: BorderRadius.circular(18),
    onTap: onTap,
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 72),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 30, color: color ?? AppColors.accentDark),
          const SizedBox(height: 4),
          FitWords.text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: color ?? AppColors.text),
          ),
        ],
      ),
    ),
  );
}

/// Microfonul: un cerc mare, cu un inel care crește cu vocea. Unde nu se știe cât de tare se vorbește, inelul bate rar.
class _MicButton extends StatefulWidget {
  const _MicButton({required this.listening, required this.speaking, required this.level, required this.onTap});

  final bool listening;
  final bool speaking;
  final double level;
  final VoidCallback onTap;

  @override
  State<_MicButton> createState() => _MicButtonState();
}

class _MicButtonState extends State<_MicButton> with SingleTickerProviderStateMixin {
  late final _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100));

  void _sync() {
    final moving = widget.listening && !MediaQuery.disableAnimationsOf(context);
    if (moving && !_pulse.isAnimating) _pulse.repeat(reverse: true);
    if (!moving && _pulse.isAnimating) _pulse.stop();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(_MicButton old) {
    super.didUpdateWidget(old);
    _sync();
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    final small = MediaQuery.sizeOf(context).height < 700;
    final size = small ? 72.0 : 84.0, room = small ? 88.0 : 108.0;
    final label = widget.listening
        ? tr('Apasă când ai terminat')
        : widget.speaking
        ? tr('Apasă ca să răspunzi')
        : tr('Apasă și vorbește');
    return Semantics(
      button: true,
      label: label,
      onTap: widget.onTap,
      excludeSemantics: true,
      // Și textul de sub cerc se poate apăsa: o mână care tremură nu nimerește mereu mijlocul.
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          Haptics.light();
          widget.onTap();
        },
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox.square(
              dimension: room,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  if (widget.listening)
                    AnimatedBuilder(
                      animation: _pulse,
                      builder: (_, _) {
                        final grow = max(widget.level, 0.25 + 0.35 * _pulse.value);
                        return Container(
                          width: size + (room - size) * grow,
                          height: size + (room - size) * grow,
                          decoration: BoxDecoration(color: AppColors.healthIndigo.withValues(alpha: 0.25), shape: BoxShape.circle),
                        );
                      },
                    ),
                  Container(
                    width: size,
                    height: size,
                    decoration: BoxDecoration(gradient: AppColors.voiceGradient, shape: BoxShape.circle),
                    child: Icon(widget.listening ? Symbols.stop_rounded : Symbols.mic_rounded, size: 42, fill: 1, color: Colors.white),
                  ),
                ],
              ),
            ),
            FitWords.text(
              label,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
            ),
          ],
        ),
      ),
    );
  }
}

/// Dictarea e a telefonului, nu a aplicației: omul află unde ajunge vocea înainte de prima ascultare.
/// Null = a închis foaia fără să aleagă.
Future<bool?> askDictationConsent(BuildContext context) => showModalBottomSheet<bool>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  builder: (c) => SafeArea(
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(tr('Cum vorbim?'), style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
          const SizedBox(height: 10),
          Text(
            tr(
              'Vocea devine text cu dictarea telefonului sau a browserului. De obicei, sunetul trece pe la Apple sau Google. Aplicația primește doar textul și nu păstrează înregistrarea.',
            ),
            style: const TextStyle(fontSize: 18, height: 1.4),
          ),
          const SizedBox(height: 18),
          GradientButton(label: tr('Sunt de acord, vorbesc'), icon: Symbols.mic_rounded, onPressed: () => Navigator.pop(c, true)),
          const SizedBox(height: 10),
          OutlineBigButton(
            icon: Symbols.keyboard_rounded,
            title: tr('Scriu sau apăs pe butoane'),
            centered: true,
            onPressed: () => Navigator.pop(c, false),
          ),
          const SizedBox(height: 12),
          Text(tr('Poți schimba oricând din Setări › Datele mele.'), style: TextStyle(fontSize: 16, color: AppColors.textMuted)),
        ],
      ),
    ),
  ),
);

/// Cum arată butonul asistentului: rotund lângă file, lung deasupra lor, scurt în meniul lateral lat, îngust în cel îngust.
enum AssistantButtonShape { round, long, short, narrow }

/// Butonul asistentului, pe toate ecranele pacientului: o apăsare și asistentul ascultă.
class AssistantButton extends StatelessWidget {
  const AssistantButton({super.key, required this.onTap, this.shape = AssistantButtonShape.long});

  final VoidCallback onTap;
  final AssistantButtonShape shape;

  static const _maxTextScale = 1.6;

  @override
  Widget build(BuildContext context) {
    final tr = translationsOf(context);
    const mic = Icon(Symbols.mic_rounded, size: 30, fill: 1, color: Colors.white);
    TextStyle style(double size, Color color) => TextStyle(fontSize: size, fontWeight: FontWeight.w800, color: color);
    Widget label(String text, double size, Color color) => MediaQuery.withClampedTextScaling(
      maxScaleFactor: shape == AssistantButtonShape.narrow ? 1.3 : _maxTextScale,
      child: FitWords.text(text, textAlign: TextAlign.center, style: style(size, color)),
    );
    void open() {
      Haptics.light();
      onTap();
    }

    if (shape == AssistantButtonShape.narrow) {
      return Semantics(
        button: true,
        child: InkWell(
          borderRadius: BorderRadius.circular(AppSizes.tileRadius),
          onTap: open,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(gradient: AppColors.voiceGradient, shape: BoxShape.circle),
                  child: const SizedBox.square(dimension: 52, child: mic),
                ),
                const SizedBox(height: 4),
                label(tr('Asistent'), 13, AppColors.healthIndigoFg),
              ],
            ),
          ),
        ),
      );
    }
    final round = shape == AssistantButtonShape.round;
    final border = round ? const CircleBorder() : const StadiumBorder();
    return Semantics(
      button: true,
      label: round ? tr('Spune ce ai nevoie') : null,
      child: DecoratedBox(
        decoration: ShapeDecoration(
          shape: border,
          gradient: AppColors.voiceGradient,
          shadows: [...AppShadows.floating, ...AppShadows.glow(AppColors.healthIndigo)],
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            customBorder: border,
            onTap: open,
            child: round
                ? const Center(child: mic)
                : ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 60),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          mic,
                          const SizedBox(width: 10),
                          Flexible(
                            child: LayoutBuilder(
                              builder: (context, c) {
                                // Textul lung doar pe un rând întreg: pe două, butonul ar acoperi prea mult din pagină.
                                final long = tr('Spune ce ai nevoie');
                                final fits =
                                    shape == AssistantButtonShape.long &&
                                    widestOf(context, [long], style(18, Colors.white), maxScale: _maxTextScale).line <= c.maxWidth;
                                return label(fits ? long : tr('Asistent'), 18, Colors.white);
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}
