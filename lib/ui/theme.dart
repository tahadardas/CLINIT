import 'package:flutter/material.dart';

/// Medical Premium identity (docs/07 §1). The petrol sidebar and teal focus are
/// fixed baseline; changing them requires a Change Request, not a theme tweak.
@immutable
class ClinicTokens extends ThemeExtension<ClinicTokens> {
  const ClinicTokens({
    required this.sidebar,
    required this.sidebarInk,
    required this.sidebarMuted,
    required this.sidebarSelected,
    required this.primary,
    required this.onPrimary,
    required this.selection,
    required this.canvas,
    required this.card,
    required this.border,
    required this.ink,
    required this.inkMuted,
    required this.success,
    required this.successSoft,
    required this.warning,
    required this.warningSoft,
    required this.error,
    required this.errorSoft,
    required this.info,
    required this.infoSoft,
  });

  final Color sidebar;
  final Color sidebarInk;
  final Color sidebarMuted;
  final Color sidebarSelected;
  final Color primary;
  final Color onPrimary;
  final Color selection;
  final Color canvas;
  final Color card;
  final Color border;
  final Color ink;
  final Color inkMuted;
  final Color success;
  final Color successSoft;
  final Color warning;
  final Color warningSoft;
  final Color error;
  final Color errorSoft;
  final Color info;
  final Color infoSoft;

  static const light = ClinicTokens(
    sidebar: Color(0xFF164E63),
    sidebarInk: Color(0xFFFFFFFF),
    sidebarMuted: Color(0xFFB8D4DC),
    sidebarSelected: Color(0xFF0F766E),
    primary: Color(0xFF0F766E),
    onPrimary: Color(0xFFFFFFFF),
    selection: Color(0xFFE7F5F3),
    canvas: Color(0xFFF5F8FA),
    card: Color(0xFFFFFFFF),
    border: Color(0xFFDCE5E9),
    ink: Color(0xFF1E293B),
    inkMuted: Color(0xFF52606D),
    success: Color(0xFF046C4E),
    successSoft: Color(0xFFE6F4EA),
    warning: Color(0xFF93370D),
    warningSoft: Color(0xFFFEF4E6),
    error: Color(0xFFB42318),
    errorSoft: Color(0xFFFEECEB),
    info: Color(0xFF175CD3),
    infoSoft: Color(0xFFEAF1FE),
  );

  static const dark = ClinicTokens(
    sidebar: Color(0xFF102F3B),
    sidebarInk: Color(0xFFEDF4F7),
    sidebarMuted: Color(0xFF9FBAC4),
    sidebarSelected: Color(0xFF1C5F63),
    primary: Color(0xFF35B1A3),
    onPrimary: Color(0xFF08221F),
    selection: Color(0xFF193B3E),
    canvas: Color(0xFF101923),
    card: Color(0xFF1B2732),
    border: Color(0xFF35424D),
    ink: Color(0xFFEDF4F7),
    inkMuted: Color(0xFFAFC2CC),
    success: Color(0xFF6CE9A6),
    successSoft: Color(0xFF052E1C),
    warning: Color(0xFFFEC84B),
    warningSoft: Color(0xFF2A1D04),
    error: Color(0xFFFDA29B),
    errorSoft: Color(0xFF3A1210),
    info: Color(0xFF84ADFF),
    infoSoft: Color(0xFF101F3C),
  );

  @override
  ClinicTokens copyWith({
    Color? sidebar,
    Color? sidebarInk,
    Color? sidebarMuted,
    Color? sidebarSelected,
    Color? primary,
    Color? onPrimary,
    Color? selection,
    Color? canvas,
    Color? card,
    Color? border,
    Color? ink,
    Color? inkMuted,
    Color? success,
    Color? successSoft,
    Color? warning,
    Color? warningSoft,
    Color? error,
    Color? errorSoft,
    Color? info,
    Color? infoSoft,
  }) =>
      ClinicTokens(
        sidebar: sidebar ?? this.sidebar,
        sidebarInk: sidebarInk ?? this.sidebarInk,
        sidebarMuted: sidebarMuted ?? this.sidebarMuted,
        sidebarSelected: sidebarSelected ?? this.sidebarSelected,
        primary: primary ?? this.primary,
        onPrimary: onPrimary ?? this.onPrimary,
        selection: selection ?? this.selection,
        canvas: canvas ?? this.canvas,
        card: card ?? this.card,
        border: border ?? this.border,
        ink: ink ?? this.ink,
        inkMuted: inkMuted ?? this.inkMuted,
        success: success ?? this.success,
        successSoft: successSoft ?? this.successSoft,
        warning: warning ?? this.warning,
        warningSoft: warningSoft ?? this.warningSoft,
        error: error ?? this.error,
        errorSoft: errorSoft ?? this.errorSoft,
        info: info ?? this.info,
        infoSoft: infoSoft ?? this.infoSoft,
      );

  @override
  ClinicTokens lerp(ClinicTokens? other, double t) {
    if (other is! ClinicTokens) return this;
    Color mix(Color a, Color b) => Color.lerp(a, b, t)!;
    return ClinicTokens(
      sidebar: mix(sidebar, other.sidebar),
      sidebarInk: mix(sidebarInk, other.sidebarInk),
      sidebarMuted: mix(sidebarMuted, other.sidebarMuted),
      sidebarSelected: mix(sidebarSelected, other.sidebarSelected),
      primary: mix(primary, other.primary),
      onPrimary: mix(onPrimary, other.onPrimary),
      selection: mix(selection, other.selection),
      canvas: mix(canvas, other.canvas),
      card: mix(card, other.card),
      border: mix(border, other.border),
      ink: mix(ink, other.ink),
      inkMuted: mix(inkMuted, other.inkMuted),
      success: mix(success, other.success),
      successSoft: mix(successSoft, other.successSoft),
      warning: mix(warning, other.warning),
      warningSoft: mix(warningSoft, other.warningSoft),
      error: mix(error, other.error),
      errorSoft: mix(errorSoft, other.errorSoft),
      info: mix(info, other.info),
      infoSoft: mix(infoSoft, other.infoSoft),
    );
  }
}

extension ClinicContext on BuildContext {
  ClinicTokens get tokens => Theme.of(this).extension<ClinicTokens>() ?? ClinicTokens.light;
  bool get isWide => MediaQuery.sizeOf(this).width >= 1024;
  bool get isTablet => MediaQuery.sizeOf(this).width >= 600;
}

class ClinicTheme {
  ClinicTheme._();

  static ThemeData light() => _build(ClinicTokens.light, Brightness.light);
  static ThemeData dark() => _build(ClinicTokens.dark, Brightness.dark);

  static ThemeData _build(ClinicTokens t, Brightness brightness) {
    final scheme = ColorScheme.fromSeed(
      seedColor: t.primary,
      brightness: brightness,
    ).copyWith(
      primary: t.primary,
      onPrimary: t.onPrimary,
      secondary: t.sidebar,
      surface: t.card,
      onSurface: t.ink,
      error: t.error,
      onError: brightness == Brightness.light ? const Color(0xFFFFFFFF) : const Color(0xFF3A1210),
      outline: t.border,
      outlineVariant: t.border,
    );
    final text = _textTheme(t);
    final radius = BorderRadius.circular(10);
    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      extensions: [t],
      scaffoldBackgroundColor: t.canvas,
      canvasColor: t.card,
      dividerColor: t.border,
      textTheme: text,
      primaryTextTheme: text,
      visualDensity: VisualDensity.standard,
      splashFactory: NoSplash.splashFactory,
      highlightColor: t.selection,
      focusColor: t.primary.withValues(alpha: 0.24),
      appBarTheme: AppBarTheme(
        backgroundColor: t.card,
        foregroundColor: t.ink,
        surfaceTintColor: t.card,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: text.titleLarge,
      ),
      cardTheme: CardThemeData(
        color: t.card,
        surfaceTintColor: t.card,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: t.border)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: t.card,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        hintStyle: text.bodyMedium?.copyWith(color: t.inkMuted),
        labelStyle: text.bodyMedium?.copyWith(color: t.inkMuted),
        border: OutlineInputBorder(borderRadius: radius, borderSide: BorderSide(color: t.border)),
        enabledBorder: OutlineInputBorder(borderRadius: radius, borderSide: BorderSide(color: t.border)),
        focusedBorder: OutlineInputBorder(borderRadius: radius, borderSide: BorderSide(color: t.primary, width: 2)),
        errorBorder: OutlineInputBorder(borderRadius: radius, borderSide: BorderSide(color: t.error)),
        focusedErrorBorder: OutlineInputBorder(borderRadius: radius, borderSide: BorderSide(color: t.error, width: 2)),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: t.primary,
          foregroundColor: t.onPrimary,
          textStyle: text.labelLarge,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          shape: RoundedRectangleBorder(borderRadius: radius),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: t.primary,
          textStyle: text.labelLarge,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 15),
          side: BorderSide(color: t.border),
          shape: RoundedRectangleBorder(borderRadius: radius),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: t.primary, textStyle: text.labelLarge),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          foregroundColor: t.inkMuted,
          // Touch targets stay >= 48dp on Android (docs/07 §2).
          minimumSize: const Size(48, 48),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: t.canvas,
        selectedColor: t.selection,
        side: BorderSide(color: t.border),
        labelStyle: text.labelMedium,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: t.card,
        surfaceTintColor: t.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: t.border)),
        titleTextStyle: text.titleLarge,
        contentTextStyle: text.bodyMedium,
      ),
      dividerTheme: DividerThemeData(color: t.border, thickness: 1, space: 1),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: t.sidebar,
        contentTextStyle: text.bodyMedium?.copyWith(color: t.sidebarInk),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(color: t.sidebar, borderRadius: BorderRadius.circular(8)),
        textStyle: text.bodySmall?.copyWith(color: t.sidebarInk),
        waitDuration: const Duration(milliseconds: 400),
      ),
      listTileTheme: ListTileThemeData(
        iconColor: t.inkMuted,
        textColor: t.ink,
        titleTextStyle: text.bodyMedium,
        subtitleTextStyle: text.bodySmall?.copyWith(color: t.inkMuted),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: t.sidebar,
        selectedIconTheme: IconThemeData(color: t.sidebarInk),
        unselectedIconTheme: IconThemeData(color: t.sidebarMuted),
        indicatorColor: t.sidebarSelected,
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: t.primary,
        unselectedLabelColor: t.inkMuted,
        labelStyle: text.titleSmall,
        unselectedLabelStyle: text.titleSmall,
        indicatorColor: t.primary,
        dividerColor: t.border,
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: t.primary, linearTrackColor: t.selection),
      scrollbarTheme: ScrollbarThemeData(
        thumbColor: WidgetStatePropertyAll(t.border),
        thickness: const WidgetStatePropertyAll(10),
        radius: const Radius.circular(6),
      ),
    );
  }

  static TextTheme _textTheme(ClinicTokens t) => TextTheme(
        displaySmall: TextStyle(fontSize: 24, fontWeight: FontWeight.w700, color: t.ink, height: 1.35),
        headlineMedium: TextStyle(fontSize: 23, fontWeight: FontWeight.w700, color: t.ink, height: 1.35),
        headlineSmall: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: t.ink, height: 1.4),
        titleLarge: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: t.ink, height: 1.4),
        titleMedium: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: t.ink, height: 1.45),
        titleSmall: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: t.ink, height: 1.45),
        bodyLarge: TextStyle(fontSize: 16, fontWeight: FontWeight.w400, color: t.ink, height: 1.6),
        bodyMedium: TextStyle(fontSize: 15, fontWeight: FontWeight.w400, color: t.ink, height: 1.6),
        bodySmall: TextStyle(fontSize: 13, fontWeight: FontWeight.w400, color: t.inkMuted, height: 1.55),
        labelLarge: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: t.ink, height: 1.4),
        labelMedium: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: t.ink, height: 1.4),
        labelSmall: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: t.inkMuted, height: 1.4),
      );
}