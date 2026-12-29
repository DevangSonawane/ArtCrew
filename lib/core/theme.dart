import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import 'l10n.dart';

/// One set of colour tokens per theme. Art Crew: warm beige on charcoal.
class Palette {
  final Color bg, surface, surface2, border, text, muted, primary, onPrimary, accent, accentSoft, chrome, onChrome;
  const Palette({
    required this.bg,
    required this.surface,
    required this.surface2,
    required this.border,
    required this.text,
    required this.muted,
    required this.primary,
    required this.onPrimary,
    required this.accent,
    required this.accentSoft,
    required this.chrome,
    required this.onChrome,
  });

  static const light = Palette(
    bg: Color(0xFFFBF8F3), // very light beige paper
    surface: Color(0xFFFFFFFF),
    surface2: Color(0xFFF4EFE7),
    border: Color(0xFFECE5DA),
    text: Color(0xFF0A0A0A), // black ink
    muted: Color(0xFF7A746C),
    primary: Color(0xFF000000),
    onPrimary: Color(0xFFFFFFFF),
    accent: Color(0xFF9C7F5A), // muted tan, used sparingly
    accentSoft: Color(0xFFF5EFE6),
    chrome: Color(0xFF000000),
    onChrome: Color(0xFFF3EDE3),
  );

  static const dark = Palette(
    bg: Color(0xFF000000),
    surface: Color(0xFF111111),
    surface2: Color(0xFF1B1B1B),
    border: Color(0xFF262626),
    text: Color(0xFFF7F3EC),
    muted: Color(0xFF948E85),
    primary: Color(0xFFF3EDE3), // light beige actions on black
    onPrimary: Color(0xFF000000),
    accent: Color(0xFFCDB896),
    accentSoft: Color(0xFF1C1915),
    chrome: Color(0xFF111111),
    onChrome: Color(0xFFF3EDE3),
  );
}

/// Design tokens. Read through getters so the whole app follows the active theme;
/// the root widget rebuilds everything when [dark] flips.
class AppColors {
  static bool dark = false;
  static Palette get p => dark ? Palette.dark : Palette.light;

  static Color get bg => p.bg;
  static Color get surface => p.surface;
  static Color get surface2 => p.surface2;
  static Color get border => p.border;
  static Color get text => p.text;
  static Color get muted => p.muted;
  static Color get primary => p.primary;
  static Color get onPrimary => p.onPrimary;
  static Color get accent => p.accent;
  static Color get accentSoft => p.accentSoft;
  static Color get chrome => p.chrome;
  static Color get onChrome => p.onChrome;
  static Color get secondary => accent;
  static Color get success => dark ? const Color(0xFF6CC28A) : const Color(0xFF2F7D4A);
  static Color get danger => dark ? const Color(0xFFE5816F) : const Color(0xFFB3362A);
  static Color get info => dark ? const Color(0xFF8FB3E0) : const Color(0xFF2E5C99);
  static Color get violet => accent;

  /// Primary fill (kept as a gradient so widgets share one fill API).
  static LinearGradient get gradient => LinearGradient(colors: [primary, primary]);

  static LinearGradient get violetGradient => gradient;

  static List<BoxShadow> get softShadow => [
        BoxShadow(
          color: dark ? Colors.black.withValues(alpha: 0.4) : const Color(0xFF2A2218).withValues(alpha: 0.05),
          blurRadius: 18,
          offset: const Offset(0, 6),
        ),
      ];
}

/// Type scale: Fraunces only for screen titles, Inter for everything else.
class Txt {
  /// Letter spacing breaks the line that joins Hindi letters.
  static double sp(double v) => L10n.hindi ? 0 : v;
  static TextStyle _t(double size, FontWeight w, [Color? c]) => GoogleFonts.inter(
        fontSize: size,
        fontWeight: w,
        color: c ?? AppColors.text,
        height: L10n.hindi ? 1.5 : 1.4,
        fontFeatures: const [FontFeature.tabularFigures()],
      );
  static TextStyle _serif(double size, FontWeight w) =>
      GoogleFonts.fraunces(fontSize: size, fontWeight: w, color: AppColors.text, height: L10n.hindi ? 1.35 : 1.15);

  /// Screen titles ("Welcome back", "What's your name?").
  static TextStyle get display => _serif(26, FontWeight.w500).copyWith(letterSpacing: sp(-0.5));
  /// Section / card titles.
  static TextStyle get h1 => _t(19, FontWeight.w600).copyWith(letterSpacing: sp(-0.4), height: L10n.hindi ? 1.4 : 1.25);
  static TextStyle get h2 => _t(16, FontWeight.w600).copyWith(letterSpacing: sp(-0.2));
  static TextStyle get h3 => _t(14, FontWeight.w600).copyWith(letterSpacing: sp(-0.1));
  static TextStyle get body => _t(14, FontWeight.w400);
  static TextStyle get bodyMuted => _t(13.5, FontWeight.w400, AppColors.muted).copyWith(height: 1.5);
  static TextStyle get small => _t(12, FontWeight.w500, AppColors.muted);
  static TextStyle get tiny => _t(10.5, FontWeight.w600, AppColors.muted).copyWith(letterSpacing: sp(0.9));
  static TextStyle get button => _t(14.5, FontWeight.w600, AppColors.onPrimary).copyWith(letterSpacing: sp(0.1));
}

void applySystemBars() {
  final d = AppColors.dark;
  SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: d ? Brightness.light : Brightness.dark,
    statusBarBrightness: d ? Brightness.dark : Brightness.light,
    systemNavigationBarColor: AppColors.bg,
    systemNavigationBarIconBrightness: d ? Brightness.light : Brightness.dark,
  ));
}

ThemeData buildTheme() {
  final d = AppColors.dark;
  final base = d ? ThemeData.dark(useMaterial3: true) : ThemeData.light(useMaterial3: true);
  return base.copyWith(
    scaffoldBackgroundColor: AppColors.bg,
    colorScheme: (d ? const ColorScheme.dark() : const ColorScheme.light()).copyWith(
      primary: AppColors.primary,
      onPrimary: AppColors.onPrimary,
      secondary: AppColors.accent,
      surface: AppColors.surface,
      onSurface: AppColors.text,
      error: AppColors.danger,
    ),
    textTheme: base.textTheme.apply(
      fontFamily: GoogleFonts.inter().fontFamily,
      bodyColor: AppColors.text,
      displayColor: AppColors.text,
    ),
    splashFactory: InkRipple.splashFactory,
    dividerColor: AppColors.border,
    iconTheme: IconThemeData(color: AppColors.text),
    appBarTheme: AppBarTheme(
      backgroundColor: Colors.transparent,
      elevation: 0,
      foregroundColor: AppColors.text,
      systemOverlayStyle: d ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
    ),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: AppColors.text,
      selectionColor: AppColors.accent.withValues(alpha: 0.3),
      selectionHandleColor: AppColors.accent,
    ),
    inputDecorationTheme: InputDecorationTheme(
      errorMaxLines: 3,
      filled: true,
      fillColor: AppColors.surface,
      hintStyle: Txt.bodyMuted,
      prefixIconColor: AppColors.muted,
      suffixIconColor: AppColors.muted,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      isDense: true,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: AppColors.border),
      ),
      disabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: AppColors.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: AppColors.text, width: 1.2),
      ),
      // Without these, a field with an error falls back to `border` (no outline).
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: AppColors.danger),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: AppColors.danger, width: 1.2),
      ),
    ),
    bottomSheetTheme: const BottomSheetThemeData(backgroundColor: Colors.transparent),
    // Selected chips use the brand ink, never Material's default teal.
    chipTheme: ChipThemeData(
      color: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? AppColors.primary : AppColors.surface,
      ),
      // Chips resolve only the colour by state, not a whole text style.
      labelStyle: Txt.body.copyWith(
        fontSize: 14,
        color: WidgetStateColor.resolveWith((s) => s.contains(WidgetState.selected) ? AppColors.onPrimary : AppColors.text),
      ),
      checkmarkColor: AppColors.onPrimary,
      side: BorderSide(color: AppColors.border),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: AppColors.text,
      contentTextStyle: TextStyle(color: AppColors.bg),
    ),
  );
}
