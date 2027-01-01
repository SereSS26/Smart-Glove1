import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';

import '../l10n/messages.dart';

/// Un set complet de culori, în stilul aplicațiilor de sănătate de pe iPhone: fond neutru, cartonașe albe, albastru
/// pentru acțiuni și câte o culoare pentru fiecare fel de măsurătoare. Unul pentru tema deschisă, unul pentru cea întunecată.
class AppPalette {
  const AppPalette({
    required this.background,
    required this.surface,
    required this.surfaceRaised,
    required this.border,
    required this.borderStrong,
    required this.cardBorder,
    required this.divider,
    required this.text,
    required this.textMuted,
    required this.accent,
    required this.accentDark,
    required this.accentSoft,
    required this.accentIcon,
    required this.gradientStart,
    required this.gradientEnd,
    required this.track,
    required this.segment,
    required this.field,
    required this.switchOff,
    required this.connected,
    required this.mutedDot,
    required this.recording,
    required this.recordingSoft,
    required this.recordingText,
    required this.warningBg,
    required this.warningFg,
    required this.ok,
    required this.okBg,
    required this.okFg,
    required this.mod,
    required this.modBg,
    required this.modFg,
    required this.bad,
    required this.badBg,
    required this.badFg,
    required this.healthRed,
    required this.healthRedFg,
    required this.healthRedSoft,
    required this.healthTeal,
    required this.healthTealFg,
    required this.healthTealSoft,
    required this.healthIndigo,
    required this.healthIndigoFg,
    required this.healthIndigoSoft,
    required this.healthPurple,
    required this.healthPurpleFg,
    required this.healthPurpleSoft,
    required this.healthCyan,
    required this.healthCyanFg,
    required this.healthCyanSoft,
    required this.tabBar,
    required this.snackBg,
    required this.snackFg,
    required this.snackAction,
    required this.isDark,
  });

  final Color background, surface, surfaceRaised, border, borderStrong, cardBorder, divider, text, textMuted;
  final Color accent, accentDark, accentSoft, accentIcon, gradientStart, gradientEnd, track, segment, field, switchOff, connected, mutedDot;
  final Color recording, recordingSoft, recordingText, warningBg, warningFg;
  final Color ok, okBg, okFg, mod, modBg, modFg, bad, badBg, badFg;
  final Color healthRed, healthRedFg, healthRedSoft, healthTeal, healthTealFg, healthTealSoft;
  final Color healthIndigo, healthIndigoFg, healthIndigoSoft, healthPurple, healthPurpleFg, healthPurpleSoft;
  final Color healthCyan, healthCyanFg, healthCyanSoft;
  final Color tabBar, snackBg, snackFg, snackAction;
  final bool isDark;

  /// Tema deschisă. Textul are contrast de cel puțin 4,5 : 1 pe fiecare fond pe care stă.
  static const light = AppPalette(
    background: Color(0xFFF2F2F7),
    surface: Color(0xFFFFFFFF),
    surfaceRaised: Color(0xFFF4F4F8),
    border: Color(0xFFE5E5EA),
    borderStrong: Color(0xFFD1D1D6),
    cardBorder: Color(0xFFE9E9EE),
    divider: Color(0xFFDCDCE1),
    text: Color(0xFF000000),
    textMuted: Color(0xFF6C6C70),
    accent: Color(0xFF006CDB),
    accentDark: Color(0xFF0062C9),
    accentSoft: Color(0xFFE2F0FF),
    accentIcon: Color(0xFF0088FF),
    gradientStart: Color(0xFF0073E6),
    gradientEnd: Color(0xFF006FE0),
    track: Color(0xFFE5E5EA),
    segment: Color(0xFFFFFFFF),
    field: Color(0xFFF2F2F7),
    switchOff: Color(0xFFD6D6DB),
    connected: Color(0xFF34C759),
    mutedDot: Color(0xFF8A8A8F),
    recording: Color(0xFFFF383C),
    recordingSoft: Color(0xFFFFEBEB),
    recordingText: Color(0xFFB3181C),
    warningBg: Color(0xFFFFF2E4),
    warningFg: Color(0xFF8A4700),
    ok: Color(0xFF34C759),
    okBg: Color(0xFFE6F8EB),
    okFg: Color(0xFF1B7233),
    mod: Color(0xFFFF8D28),
    modBg: Color(0xFFFFF2E4),
    modFg: Color(0xFF8A4700),
    bad: Color(0xFFFF383C),
    badBg: Color(0xFFFFEBEB),
    badFg: Color(0xFFB3181C),
    healthRed: Color(0xFFFF2D55),
    healthRedFg: Color(0xFFC91E44),
    healthRedSoft: Color(0xFFFFE8ED),
    healthTeal: Color(0xFF00BFCC),
    healthTealFg: Color(0xFF00707A),
    healthTealSoft: Color(0xFFE0F7F9),
    healthIndigo: Color(0xFF6155F5),
    healthIndigoFg: Color(0xFF4F43D9),
    healthIndigoSoft: Color(0xFFEEEDFE),
    healthPurple: Color(0xFFCB30E0),
    healthPurpleFg: Color(0xFFA021B3),
    healthPurpleSoft: Color(0xFFFAEBFC),
    healthCyan: Color(0xFF00B6E0),
    healthCyanFg: Color(0xFF006E87),
    healthCyanSoft: Color(0xFFE1F6FC),
    tabBar: Color(0xFFFFFFFF),
    snackBg: Color(0xFFFFFFFF),
    snackFg: Color(0xFF000000),
    snackAction: Color(0xFF006CDB),
    isDark: false,
  );

  /// Tema întunecată: negru adevărat (ecranele OLED sting pixelii), aceleași roluri.
  static const dark = AppPalette(
    background: Color(0xFF000000),
    surface: Color(0xFF1C1C1E),
    surfaceRaised: Color(0xFF2C2C2E),
    border: Color(0xFF38383A),
    borderStrong: Color(0xFF48484A),
    cardBorder: Color(0xFF2C2C2E),
    divider: Color(0xFF38383A),
    text: Color(0xFFFFFFFF),
    textMuted: Color(0xFFA8A8AE),
    accent: Color(0xFF0091FF),
    accentDark: Color(0xFF5CB8FF),
    accentSoft: Color(0xFF0C2C49),
    accentIcon: Color(0xFF0091FF),
    gradientStart: Color(0xFF0073E6),
    gradientEnd: Color(0xFF006FE0),
    track: Color(0xFF2F2F32),
    segment: Color(0xFF636366),
    field: Color(0xFF2C2C2E),
    switchOff: Color(0xFF48484A),
    connected: Color(0xFF30D158),
    mutedDot: Color(0xFF8E8E93),
    recording: Color(0xFFFF4245),
    recordingSoft: Color(0xFF3F1516),
    recordingText: Color(0xFFFF9B9D),
    warningBg: Color(0xFF3A2510),
    warningFg: Color(0xFFFFC996),
    ok: Color(0xFF30D158),
    okBg: Color(0xFF13351C),
    okFg: Color(0xFF7BE397),
    mod: Color(0xFFFF9230),
    modBg: Color(0xFF3A2510),
    modFg: Color(0xFFFFC996),
    bad: Color(0xFFFF4245),
    badBg: Color(0xFF3F1516),
    badFg: Color(0xFFFF9B9D),
    healthRed: Color(0xFFFF375F),
    healthRedFg: Color(0xFFFF7A95),
    healthRedSoft: Color(0xFF3D1420),
    healthTeal: Color(0xFF00D2E0),
    healthTealFg: Color(0xFF6FE3EC),
    healthTealSoft: Color(0xFF0A3338),
    healthIndigo: Color(0xFF6D7CFF),
    healthIndigoFg: Color(0xFFA3ACFF),
    healthIndigoSoft: Color(0xFF1E2247),
    healthPurple: Color(0xFFDB34F2),
    healthPurpleFg: Color(0xFFEE9BF9),
    healthPurpleSoft: Color(0xFF3A1640),
    healthCyan: Color(0xFF3CD3FE),
    healthCyanFg: Color(0xFF8BE4FF),
    healthCyanSoft: Color(0xFF0D303B),
    tabBar: Color(0xFF1C1C1E),
    snackBg: Color(0xFF2C2C2E),
    snackFg: Color(0xFFFFFFFF),
    snackAction: Color(0xFF5CB8FF),
    isDark: true,
  );
}

/// Culorile curente. Se schimbă odată cu tema (vezi `ManusaApp`), apoi tot ecranul se redesenează.
abstract final class AppColors {
  static AppPalette _p = AppPalette.light;

  static void use(Brightness b) => _p = b == Brightness.dark ? AppPalette.dark : AppPalette.light;

  static bool get isDark => _p.isDark;
  static Color get background => _p.background;
  static Color get surface => _p.surface;
  static Color get surfaceRaised => _p.surfaceRaised;

  /// Piesele care plutesc și cartonașele din foile de jos: albe; pe tema întunecată, cu o treaptă mai deschise decât cele din pagină.
  static Color get floating => isDark ? _p.surfaceRaised : _p.surface;
  static Color get border => _p.border;
  static Color get borderStrong => _p.borderStrong;
  static Color get cardBorder => _p.cardBorder;
  static Color get divider => _p.divider;
  static Color get text => _p.text;
  static Color get textMuted => _p.textMuted;
  static Color get accent => _p.accent;
  static Color get accentDark => _p.accentDark;
  static Color get accentSoft => _p.accentSoft;

  /// Albastrul aprins al iconițelor și al formelor; pentru text e prea deschis.
  static Color get accentIcon => _p.accentIcon;
  static Color get track => _p.track;

  /// Varianta aleasă dintr-un selector.
  static Color get segment => _p.segment;
  static Color get field => _p.field;
  static Color get switchOff => _p.switchOff;
  static Color get connected => _p.connected;
  static Color get mutedDot => _p.mutedDot;
  static Color get recording => _p.recording;
  static Color get recordingSoft => _p.recordingSoft;
  static Color get recordingText => _p.recordingText;
  static Color get warningBg => _p.warningBg;
  static Color get warningFg => _p.warningFg;
  static Color get ok => _p.ok;
  static Color get okBg => _p.okBg;
  static Color get okFg => _p.okFg;
  static Color get mod => _p.mod;
  static Color get modBg => _p.modBg;
  static Color get modFg => _p.modFg;
  static Color get bad => _p.bad;
  static Color get badBg => _p.badBg;
  static Color get badFg => _p.badFg;

  /// Tremorul (și marca aplicației).
  static Color get healthRed => _p.healthRed;
  static Color get healthRedFg => _p.healthRedFg;
  static Color get healthRedSoft => _p.healthRedSoft;

  /// Degetele: cât sunt îndoite, tapping-ul.
  static Color get healthTeal => _p.healthTeal;
  static Color get healthTealFg => _p.healthTealFg;
  static Color get healthTealSoft => _p.healthTealSoft;

  /// Vocea, asistentul și raportul automat.
  static Color get healthIndigo => _p.healthIndigo;
  static Color get healthIndigoFg => _p.healthIndigoFg;
  static Color get healthIndigoSoft => _p.healthIndigoSoft;

  /// Mișcările involuntare și spirala.
  static Color get healthPurple => _p.healthPurple;
  static Color get healthPurpleFg => _p.healthPurpleFg;
  static Color get healthPurpleSoft => _p.healthPurpleSoft;

  /// Medicamentele și orele lor.
  static Color get healthCyan => _p.healthCyan;
  static Color get healthCyanFg => _p.healthCyanFg;
  static Color get healthCyanSoft => _p.healthCyanSoft;

  /// Fondul butoanelor secundare: un gri străveziu, care se vede și pe pagină, și pe cartonaș.
  static Color get fill => isDark ? const Color(0x52787880) : const Color(0x1F787880);

  static Color get tabBar => _p.tabBar;
  static Color get snackBg => _p.snackBg;
  static Color get snackFg => _p.snackFg;
  static Color get snackAction => _p.snackAction;

  /// Fondul albastru plin pe care stă text alb, pe ambele teme.
  static Color get accentFill => _p.gradientEnd;

  /// Fondul roșu pe care stă text alb (alerta, butonul de ștergere), pe ambele teme.
  static const danger = Color(0xFFD9282C);
  static const onDanger = Colors.white;

  /// Degradeurile pe care stă text alb, pe ambele teme: contrast de cel puțin 4,5 : 1 pe toată suprafața.
  static LinearGradient get gradient => _down(_p.gradientStart, _p.gradientEnd);
  static final dangerGradient = _down(const Color(0xFFDB2B2F), const Color(0xFFD0262A));
  static final voiceGradient = _down(const Color(0xFF6A5FF6), const Color(0xFF5448EA));

  /// Pătratul mărcii: roșu, sub sigla albă.
  static const markGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFFFF3B65), Color(0xFFE01E4A)],
  );

  static LinearGradient _down(Color top, Color bottom) =>
      LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [top, bottom]);
}

/// Cele trei tonuri ale unei categorii: culoarea plină, textul și fondul pal.
class Tint {
  const Tint._(this.color, this.fg, this.soft);

  final Color color, fg, soft;

  static Tint get tremor => Tint._(AppColors.healthRed, AppColors.healthRedFg, AppColors.healthRedSoft);
  static Tint get fingers => Tint._(AppColors.healthTeal, AppColors.healthTealFg, AppColors.healthTealSoft);
  static Tint get voice => Tint._(AppColors.healthIndigo, AppColors.healthIndigoFg, AppColors.healthIndigoSoft);
  static Tint get spiral => Tint._(AppColors.healthPurple, AppColors.healthPurpleFg, AppColors.healthPurpleSoft);
  static Tint get doses => Tint._(AppColors.healthCyan, AppColors.healthCyanFg, AppColors.healthCyanSoft);
  static Tint get activity => Tint._(AppColors.mod, AppColors.modFg, AppColors.modBg);
}

/// Cartonașele stau plate pe fond; umbră au doar piesele care plutesc peste conținut.
abstract final class AppShadows {
  /// Un cartonaș mic ales dintr-un rând.
  static List<BoxShadow> get card => _one(const Color(0x12000000), 12, 3);

  static List<BoxShadow> get segment => _one(const Color(0x1F000000), 8, 2);

  /// Umbra unei piese care plutește peste conținut (bara de file, butonul înapoi, eticheta de pe grafic).
  static List<BoxShadow> get floating => _one(const Color(0x1F000000), 26, 8);

  /// Lumina colorată din jurul unui cartonaș, în culoarea categoriei lui. Se vede și pe tema întunecată.
  static List<BoxShadow> glow(Color color) => [BoxShadow(color: color.withValues(alpha: AppColors.isDark ? 0.2 : 0.16), blurRadius: 44)];

  /// Pe tema întunecată nu se văd umbre. Una de piesă ajunge: sunt cel mai greu lucru de desenat de pe pagină.
  static List<BoxShadow> _one(Color color, double blur, double down) =>
      AppColors.isDark ? const [] : [BoxShadow(color: color, blurRadius: blur, offset: Offset(0, down))];
}

/// Cât de puternic e tremorul. Se arată mereu cu culoare ȘI cuvânt, niciodată doar cu culoare.
enum Severity {
  mild('ușor'),
  moderate('moderat'),
  strong('puternic');

  const Severity(this._label);

  final String _label;
  String get label => tr(_label);

  /// Aceeași treaptă, ca titlu.
  String get headline => switch (this) {
    mild => tr('Tremor ușor'),
    moderate => tr('Tremor moderat'),
    strong => tr('Tremor puternic'),
  };

  Color get background => switch (this) {
    mild => AppColors.okBg,
    moderate => AppColors.modBg,
    strong => AppColors.badBg,
  };

  Color get foreground => switch (this) {
    mild => AppColors.okFg,
    moderate => AppColors.modFg,
    strong => AppColors.badFg,
  };

  Color get dot => switch (this) {
    mild => AppColors.ok,
    moderate => AppColors.mod,
    strong => AppColors.bad,
  };

  /// Praguri provizorii pe indicele 0–100; se reglează după testele cu voluntari (Etapa 5).
  static const moderateFrom = 30;
  static const strongFrom = 61;

  static Severity fromIndex(int index) => index < moderateFrom ? mild : (index < strongFrom ? moderate : strong);
}

/// Dimensiuni minime gândite pentru o mână care tremură.
abstract final class AppSizes {
  static const buttonHeight = 56.0;
  static const touchTarget = 56.0;
  static const radius = 24.0;

  /// Peste jumătate din înălțimea butoanelor: capsule. Când textul trece pe mai multe rânduri, colțurile rămân la fel.
  static const buttonRadius = 34.0;
  static const tileRadius = 16.0;
  static const gap = 12.0;
  static const pagePadding = 16.0;
}

/// Textele mari, la fel pe toate paginile. Mărimile sunt cele ale aplicațiilor de sănătate de pe iPhone.
abstract final class AppText {
  /// Titluri și cifre mari.
  static TextStyle display(double size, {FontWeight weight = FontWeight.w600, double height = 1.17, Color? color}) =>
      TextStyle(fontFamily: UiMessages.displayFont, fontSize: size, height: height, fontWeight: weight, color: color ?? AppColors.text);

  /// Titlul unei file sau al unui ecran.
  static TextStyle get title => display(34, weight: FontWeight.w700);

  /// Concluzia unei pagini: „Tremor ușor”.
  static TextStyle get headline => display(30);

  /// Explicația de sub concluzie.
  static TextStyle get lead => TextStyle(fontSize: 18.5, height: 1.36, color: AppColors.textMuted);

  /// Titlul unei secțiuni.
  static TextStyle get section => display(22, weight: FontWeight.w700, height: 1.25);
}

/// Cifrele care se schimbă des au aceeași lățime, ca să nu „sară” pe ecran.
const tabular = [FontFeature.tabularFigures()];

/// Colțuri cu curbură continuă, nu un arc de cerc lipit de o linie dreaptă.
OutlinedBorder smooth(double radius, {BorderSide side = BorderSide.none}) =>
    _SmoothBorder(borderRadius: BorderRadius.circular(radius), side: side);

/// Umbra se desenează ca a unui dreptunghi rotunjit obișnuit: estompată, arată la fel, dar telefonul are pentru ea o cale
/// scurtă. Altfel, pe web, paginile cu cartonașe s-ar desena de două-trei ori mai greu.
class _SmoothBorder extends RoundedSuperellipseBorder {
  const _SmoothBorder({super.side, super.borderRadius});

  @override
  void paintInterior(Canvas canvas, Rect rect, Paint paint, {TextDirection? textDirection}) {
    if (paint.maskFilter == null) return super.paintInterior(canvas, rect, paint, textDirection: textDirection);
    canvas.drawRRect(borderRadius.resolve(textDirection).toRRect(rect), paint);
  }
}

/// Linia cea mai subțire care se vede clar: marginea cartonașelor, liniile dintre rânduri.
BorderSide hairline([Color? color]) => BorderSide(color: color ?? AppColors.cardBorder, width: 0.6);

ThemeData buildTheme(Brightness brightness) {
  final p = brightness == Brightness.dark ? AppPalette.dark : AppPalette.light;
  final scheme = ColorScheme(
    brightness: brightness,
    // Pe tema întunecată, albastrul deschis cu text negru: ziua aleasă în calendar se citește bine.
    primary: p.isDark ? p.accentDark : p.accent,
    onPrimary: p.isDark ? Colors.black : Colors.white,
    primaryContainer: p.accentSoft,
    onPrimaryContainer: p.accentDark,
    secondary: p.healthRed,
    onSecondary: Colors.white,
    error: p.recordingText,
    onError: p.isDark ? p.background : Colors.white,
    surface: p.surface,
    onSurface: p.text,
    onSurfaceVariant: p.textMuted,
    surfaceContainerHighest: p.surfaceRaised,
    outline: p.border,
    outlineVariant: p.track,
  );
  final font = UiMessages.fontFamily, display = UiMessages.displayFont;
  const fallback = ['Inter', 'NotoSansSC', 'NotoSansJP', 'NotoSansArabic'];
  TextStyle text(double size, FontWeight weight, {double? height, Color? color, String? family}) =>
      TextStyle(fontFamily: family ?? font, fontFamilyFallback: fallback, fontSize: size, fontWeight: weight, height: height, color: color);
  final buttonShape = smooth(AppSizes.buttonRadius);
  // Ce rămâne în spatele unei ferestre sau al unei foi se întunecă puțin.
  final behind = Colors.black.withValues(alpha: p.isDark ? 0.55 : 0.28);
  OutlineInputBorder fieldShape(BorderSide side) =>
      OutlineInputBorder(borderRadius: BorderRadius.circular(AppSizes.tileRadius), borderSide: side);
  // Ca pe iPhone: la apăsare, butonul se închide puțin la culoare; fără unde.
  final pressed = WidgetStateProperty.resolveWith<Color?>(
    (states) => states.contains(WidgetState.pressed)
        ? p.text.withValues(alpha: 0.1)
        : states.contains(WidgetState.hovered) || states.contains(WidgetState.focused)
        ? p.text.withValues(alpha: 0.05)
        : null,
  );

  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    fontFamily: font,
    fontFamilyFallback: fallback,
    scaffoldBackgroundColor: p.background,
    splashFactory: NoSplash.splashFactory,
    highlightColor: p.text.withValues(alpha: 0.07),
    // Ecranele vin din dreapta și se pot trage înapoi cu degetul, pe orice telefon.
    pageTransitionsTheme: PageTransitionsTheme(
      builders: {for (final platform in TargetPlatform.values) platform: const CupertinoPageTransitionsBuilder()},
    ),
    textTheme: TextTheme(
      headlineMedium: text(34, FontWeight.w700, height: 1.17, family: display),
      titleLarge: text(22, FontWeight.w700, height: 1.25, family: display),
      titleMedium: text(18, FontWeight.w600),
      bodyLarge: text(18, FontWeight.w400, height: 1.35),
      bodyMedium: text(17, FontWeight.w400, height: 1.35),
      labelLarge: text(22, FontWeight.w700, height: 1.25, family: display),
    ).apply(bodyColor: p.text, displayColor: p.text),
    iconButtonTheme: IconButtonThemeData(style: IconButton.styleFrom(minimumSize: const Size.square(AppSizes.touchTarget))),
    // Linii subțiri și egale la toate iconițele; pline sunt doar cele alese sau colorate.
    iconTheme: IconThemeData(color: p.text, size: 24, weight: 500),
    checkboxTheme: CheckboxThemeData(
      shape: const CircleBorder(),
      side: BorderSide(color: p.mutedDot, width: 1.8),
    ),
    dividerTheme: DividerThemeData(color: p.divider, thickness: 0.6, space: 1),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: p.accent),
    dialogTheme: DialogThemeData(
      backgroundColor: p.surface,
      barrierColor: behind,
      surfaceTintColor: Colors.transparent,
      shape: smooth(32),
      titleTextStyle: text(21, FontWeight.w700, height: 1.25, color: p.text, family: display),
      contentTextStyle: text(17, FontWeight.w400, height: 1.35, color: p.text),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: p.isDark ? p.surface : p.background,
      modalBarrierColor: behind,
      surfaceTintColor: Colors.transparent,
      shape: const RoundedSuperellipseBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(36))),
      // Pe tabletă foaia stă la mijloc, cât un telefon lat.
      constraints: const BoxConstraints(maxWidth: 640),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      elevation: 3,
      backgroundColor: p.snackBg,
      actionTextColor: p.snackAction,
      contentTextStyle: text(16.5, FontWeight.w500, height: 1.3, color: p.snackFg),
      shape: smooth(26, side: BorderSide(color: p.border, width: 0.6)),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: p.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 10,
      shadowColor: const Color(0x66000000),
      shape: smooth(26, side: BorderSide(color: p.cardBorder, width: 0.6)),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: p.surface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 17),
      hintStyle: TextStyle(color: p.textMuted),
      hintMaxLines: 3,
      border: fieldShape(BorderSide(color: p.border)),
      enabledBorder: fieldShape(BorderSide(color: p.border)),
      focusedBorder: fieldShape(BorderSide(color: p.accentIcon, width: 2)),
      errorBorder: fieldShape(BorderSide(color: p.recording, width: 1.4)),
      focusedErrorBorder: fieldShape(BorderSide(color: p.recording, width: 2)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(AppSizes.buttonHeight),
        elevation: 0,
        shape: buttonShape,
        backgroundColor: p.gradientStart,
        foregroundColor: Colors.white,
        disabledBackgroundColor: p.track,
        disabledForegroundColor: p.textMuted,
        textStyle: text(18, FontWeight.w600),
      ).copyWith(overlayColor: pressed),
    ),
    // Butoanele secundare: o capsulă gri, străvezie, cu text albastru; fără contur.
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(AppSizes.touchTarget),
        shape: buttonShape,
        side: BorderSide.none,
        backgroundColor: p.isDark ? const Color(0x52787880) : const Color(0x1F787880),
        foregroundColor: p.accentDark,
        disabledForegroundColor: p.textMuted,
        textStyle: text(17, FontWeight.w600),
      ).copyWith(overlayColor: pressed),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: const Size(AppSizes.touchTarget, AppSizes.touchTarget),
        foregroundColor: p.accentDark,
        textStyle: text(17, FontWeight.w500),
      ).copyWith(overlayColor: pressed),
    ),
  );
}
