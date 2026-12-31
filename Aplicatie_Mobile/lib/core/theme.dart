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
    required this.recordingBorder,
    required this.recordingText,
    required this.warningBg,
    required this.warningFg,
    required this.warningBorder,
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
    required this.tabBar,
    required this.snackBg,
    required this.snackFg,
    required this.snackAction,
    required this.isDark,
  });

  final Color background, surface, surfaceRaised, border, borderStrong, cardBorder, divider, text, textMuted;
  final Color accent, accentDark, accentSoft, gradientStart, gradientEnd, track, segment, field, switchOff, connected, mutedDot;
  final Color recording, recordingSoft, recordingBorder, recordingText, warningBg, warningFg, warningBorder;
  final Color ok, okBg, okFg, mod, modBg, modFg, bad, badBg, badFg;
  final Color healthRed, healthRedFg, healthRedSoft, healthTeal, healthTealFg, healthTealSoft;
  final Color healthIndigo, healthIndigoFg, healthIndigoSoft, healthPurple, healthPurpleFg, healthPurpleSoft;
  final Color tabBar, snackBg, snackFg, snackAction;
  final bool isDark;

  /// Tema deschisă. Textul are contrast de cel puțin 4,5 : 1 pe fiecare fond pe care stă.
  static const light = AppPalette(
    background: Color(0xFFF2F2F7),
    surface: Color(0xFFFFFFFF),
    surfaceRaised: Color(0xFFF7F7FA),
    border: Color(0xFFE5E5EA),
    borderStrong: Color(0xFFD1D1D6),
    cardBorder: Color(0xFFE5E5EA),
    divider: Color(0xFFE5E5EA),
    text: Color(0xFF1C1C1E),
    textMuted: Color(0xFF5A5A60),
    accent: Color(0xFF0066CC),
    accentDark: Color(0xFF0055B3),
    accentSoft: Color(0xFFE5F1FF),
    gradientStart: Color(0xFF0071E3),
    gradientEnd: Color(0xFF005EC4),
    track: Color(0xFFE5E5EA),
    segment: Color(0xFFFFFFFF),
    field: Color(0xFFEBEBF0),
    switchOff: Color(0xFFC7C7CC),
    connected: Color(0xFF34C759),
    mutedDot: Color(0xFF86868B),
    recording: Color(0xFFFF3B30),
    recordingSoft: Color(0xFFFFEBE9),
    recordingBorder: Color(0xFFFFC2BE),
    recordingText: Color(0xFFB31B12),
    warningBg: Color(0xFFFFF4E0),
    warningFg: Color(0xFF8C4B00),
    warningBorder: Color(0xFFFFD699),
    ok: Color(0xFF34C759),
    okBg: Color(0xFFE7F7EC),
    okFg: Color(0xFF196B2E),
    mod: Color(0xFFFF9500),
    modBg: Color(0xFFFFF4E0),
    modFg: Color(0xFF8C4B00),
    bad: Color(0xFFFF3B30),
    badBg: Color(0xFFFFEBE9),
    badFg: Color(0xFFB31B12),
    healthRed: Color(0xFFFF2D55),
    healthRedFg: Color(0xFFC41740),
    healthRedSoft: Color(0xFFFFE8EE),
    healthTeal: Color(0xFF00A0B0),
    healthTealFg: Color(0xFF006F7A),
    healthTealSoft: Color(0xFFE3F5F7),
    healthIndigo: Color(0xFF5856D6),
    healthIndigoFg: Color(0xFF3E3CB0),
    healthIndigoSoft: Color(0xFFEEEDFC),
    healthPurple: Color(0xFFAF52DE),
    healthPurpleFg: Color(0xFF7D2BA6),
    healthPurpleSoft: Color(0xFFF6ECFC),
    tabBar: Color(0xFFF9F9FB),
    snackBg: Color(0xFF1C1C1E),
    snackFg: Color(0xFFFFFFFF),
    snackAction: Color(0xFF64D2FF),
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
    textMuted: Color(0xFFAEAEB2),
    accent: Color(0xFF0A84FF),
    accentDark: Color(0xFF64B5FF),
    accentSoft: Color(0xFF102A49),
    gradientStart: Color(0xFF0071E3),
    gradientEnd: Color(0xFF005EC4),
    track: Color(0xFF2C2C2E),
    segment: Color(0xFF5E5E63),
    field: Color(0xFF2C2C2E),
    switchOff: Color(0xFF48484A),
    connected: Color(0xFF30D158),
    mutedDot: Color(0xFF8E8E93),
    recording: Color(0xFFFF453A),
    recordingSoft: Color(0xFF3F1614),
    recordingBorder: Color(0xFF6D2622),
    recordingText: Color(0xFFFF9B94),
    warningBg: Color(0xFF3B2809),
    warningFg: Color(0xFFFFD085),
    warningBorder: Color(0xFF63430F),
    ok: Color(0xFF30D158),
    okBg: Color(0xFF13351C),
    okFg: Color(0xFF7BE397),
    mod: Color(0xFFFF9F0A),
    modBg: Color(0xFF3B2809),
    modFg: Color(0xFFFFD085),
    bad: Color(0xFFFF453A),
    badBg: Color(0xFF3F1614),
    badFg: Color(0xFFFF9B94),
    healthRed: Color(0xFFFF375F),
    healthRedFg: Color(0xFFFF7A95),
    healthRedSoft: Color(0xFF3D1420),
    healthTeal: Color(0xFF40CBE0),
    healthTealFg: Color(0xFF7CE0EF),
    healthTealSoft: Color(0xFF0F3238),
    healthIndigo: Color(0xFF7D7AFF),
    healthIndigoFg: Color(0xFFA2A1F7),
    healthIndigoSoft: Color(0xFF201F45),
    healthPurple: Color(0xFFBF5AF2),
    healthPurpleFg: Color(0xFFDC9FF9),
    healthPurpleSoft: Color(0xFF321A3D),
    tabBar: Color(0xFF121214),
    snackBg: Color(0xFFF2F2F7),
    snackFg: Color(0xFF1C1C1E),
    snackAction: Color(0xFF0062CC),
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
  static Color get border => _p.border;
  static Color get borderStrong => _p.borderStrong;
  static Color get cardBorder => _p.cardBorder;
  static Color get divider => _p.divider;
  static Color get text => _p.text;
  static Color get textMuted => _p.textMuted;
  static Color get accent => _p.accent;
  static Color get accentDark => _p.accentDark;
  static Color get accentSoft => _p.accentSoft;
  static Color get track => _p.track;

  /// Varianta aleasă dintr-un selector.
  static Color get segment => _p.segment;
  static Color get field => _p.field;
  static Color get switchOff => _p.switchOff;
  static Color get connected => _p.connected;
  static Color get mutedDot => _p.mutedDot;
  static Color get recording => _p.recording;
  static Color get recordingSoft => _p.recordingSoft;
  static Color get recordingBorder => _p.recordingBorder;
  static Color get recordingText => _p.recordingText;
  static Color get warningBg => _p.warningBg;
  static Color get warningFg => _p.warningFg;
  static Color get warningBorder => _p.warningBorder;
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

  static Color get tabBar => _p.tabBar;
  static Color get snackBg => _p.snackBg;
  static Color get snackFg => _p.snackFg;
  static Color get snackAction => _p.snackAction;

  /// Fondul albastru plin pe care stă text alb, pe ambele teme.
  static Color get accentFill => _p.gradientEnd;

  /// Fondul roșu pe care stă text alb (alerta, butonul de ștergere), pe ambele teme.
  static const danger = Color(0xFFD92B21);
  static const onDanger = Colors.white;

  /// Degradeurile pe care stă text alb, pe ambele teme: contrast de cel puțin 4,5 : 1 pe toată suprafața.
  static LinearGradient get gradient => _down(_p.gradientStart, _p.gradientEnd);
  static final dangerGradient = _down(const Color(0xFFDE2F26), const Color(0xFFC4241B));
  static final voiceGradient = _down(const Color(0xFF6462E0), const Color(0xFF4B49C8));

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
}

/// Umbre neutre, foarte discrete. Pe tema întunecată cartonașele au doar margine fină.
abstract final class AppShadows {
  static List<BoxShadow> get card => _one(const Color(0x0A000000), 10, 2);

  static List<BoxShadow> get button => glow(const Color(0xFF007AFF));

  static List<BoxShadow> get segment => _one(const Color(0x1E000000), 4, 1.5);

  /// Umbra unei piese care plutește peste conținut (bara de file, butonul înapoi, eticheta de pe grafic).
  static List<BoxShadow> get floating => _one(const Color(0x1F000000), 22, 7);

  /// Umbra unui buton colorat, în culoarea lui.
  static List<BoxShadow> glow(Color color) => _one(color.withValues(alpha: 0.18), 12, 4);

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
  static const buttonHeight = 64.0;
  static const touchTarget = 56.0;
  static const radius = 24.0;

  /// Jumătate din înălțimea butonului: o capsulă. Când textul trece pe două rânduri, colțurile rămân la fel.
  static const buttonRadius = 28.0;
  static const tileRadius = 14.0;
  static const gap = 12.0;
  static const pagePadding = 16.0;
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
  final font = UiMessages.fontFamily;
  const fallback = ['Atkinson', 'NotoSansSC', 'NotoSansJP', 'NotoSansArabic'];
  final buttonShape = smooth(AppSizes.buttonRadius);
  OutlineInputBorder fieldShape(BorderSide side) =>
      OutlineInputBorder(borderRadius: BorderRadius.circular(AppSizes.tileRadius), borderSide: side);

  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    fontFamily: font,
    fontFamilyFallback: fallback,
    scaffoldBackgroundColor: p.background,
    splashFactory: InkRipple.splashFactory,
    textTheme: const TextTheme(
      headlineMedium: TextStyle(fontSize: 32, fontWeight: FontWeight.w800, height: 1.12, letterSpacing: -0.5),
      titleLarge: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, letterSpacing: -0.2),
      titleMedium: TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
      bodyLarge: TextStyle(fontSize: 18, height: 1.35),
      bodyMedium: TextStyle(fontSize: 17, height: 1.35),
      labelLarge: TextStyle(fontSize: 19, height: 1.2, fontWeight: FontWeight.w800, letterSpacing: -0.2),
    ).apply(fontFamily: font, fontFamilyFallback: fallback, bodyColor: p.text, displayColor: p.text),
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
      surfaceTintColor: Colors.transparent,
      shape: smooth(26),
      titleTextStyle: TextStyle(
        fontFamily: font,
        fontFamilyFallback: fallback,
        fontSize: 22,
        height: 1.25,
        fontWeight: FontWeight.w800,
        color: p.text,
      ),
      contentTextStyle: TextStyle(fontFamily: font, fontFamilyFallback: fallback, fontSize: 18, height: 1.35, color: p.text),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: p.surface,
      surfaceTintColor: Colors.transparent,
      shape: const RoundedSuperellipseBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      dragHandleColor: p.borderStrong,
      // Pe tabletă foaia stă la mijloc, cât un telefon lat.
      constraints: const BoxConstraints(maxWidth: 640),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: p.snackBg,
      actionTextColor: p.snackAction,
      contentTextStyle: TextStyle(
        fontFamily: font,
        fontFamilyFallback: fallback,
        fontSize: 17,
        fontWeight: FontWeight.w700,
        color: p.snackFg,
      ),
      shape: smooth(18),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: p.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 6,
      shape: smooth(18, side: BorderSide(color: p.cardBorder, width: 0.6)),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: p.surface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
      hintStyle: TextStyle(color: p.textMuted),
      hintMaxLines: 3,
      border: fieldShape(BorderSide(color: p.borderStrong)),
      enabledBorder: fieldShape(BorderSide(color: p.borderStrong)),
      focusedBorder: fieldShape(BorderSide(color: p.accent, width: 2)),
      errorBorder: fieldShape(BorderSide(color: p.recording, width: 1.4)),
      focusedErrorBorder: fieldShape(BorderSide(color: p.recording, width: 2)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(AppSizes.buttonHeight),
        shape: buttonShape,
        backgroundColor: p.gradientEnd,
        foregroundColor: Colors.white,
        disabledBackgroundColor: p.track,
        disabledForegroundColor: p.textMuted,
        textStyle: TextStyle(fontFamily: font, fontFamilyFallback: fallback, fontSize: 20, fontWeight: FontWeight.w800),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(AppSizes.touchTarget),
        shape: buttonShape,
        side: BorderSide(color: p.borderStrong, width: 1.2),
        backgroundColor: p.surface,
        foregroundColor: p.accentDark,
        textStyle: TextStyle(fontFamily: font, fontFamilyFallback: fallback, fontSize: 18, fontWeight: FontWeight.w800),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: const Size(AppSizes.touchTarget, AppSizes.touchTarget),
        foregroundColor: p.accentDark,
        textStyle: TextStyle(fontFamily: font, fontFamilyFallback: fallback, fontSize: 17, fontWeight: FontWeight.w800),
      ),
    ),
  );
}
