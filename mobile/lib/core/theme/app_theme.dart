import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:sitelog/core/config/app_config.dart';
import 'package:sitelog/core/theme/tokens.dart';

const _safetyOrange = Color(0xFFE8590C);

/// Compact type scale: one step smaller than Material's default so a phone
/// screen shows more rows, still >= 11 px for the smallest labels.
TextTheme _typeScale(TextTheme base) {
  TextStyle? s(TextStyle? t, double size, FontWeight weight, {double height = 1.3, double spacing = 0}) =>
      t?.copyWith(fontSize: size, fontWeight: weight, height: height, letterSpacing: spacing);
  return base.copyWith(
    displaySmall: s(base.displaySmall, 30, FontWeight.w800, height: 1.1, spacing: -0.8),
    headlineMedium: s(base.headlineMedium, 24, FontWeight.w800, height: 1.15, spacing: -0.5),
    headlineSmall: s(base.headlineSmall, 19, FontWeight.w700, height: 1.2, spacing: -0.3),
    titleLarge: s(base.titleLarge, 17, FontWeight.w700, height: 1.25, spacing: -0.2),
    titleMedium: s(base.titleMedium, 14.5, FontWeight.w600, height: 1.3, spacing: -0.1),
    titleSmall: s(base.titleSmall, 13, FontWeight.w600),
    bodyLarge: s(base.bodyLarge, 14.5, FontWeight.w400, height: 1.4),
    bodyMedium: s(base.bodyMedium, 13.5, FontWeight.w400, height: 1.4),
    bodySmall: s(base.bodySmall, 12, FontWeight.w400, height: 1.35),
    labelLarge: s(base.labelLarge, 13.5, FontWeight.w600, spacing: 0.1),
    labelMedium: s(base.labelMedium, 12, FontWeight.w600, spacing: 0.1),
    labelSmall: s(base.labelSmall, 11, FontWeight.w600, spacing: 0.2),
  );
}

ThemeData buildTheme(Brightness brightness) {
  final isLight = brightness == Brightness.light;
  final glass = isLight ? GlassStyle.light : GlassStyle.dark;
  final scheme =
      ColorScheme.fromSeed(
        seedColor: _safetyOrange,
        brightness: brightness,
        dynamicSchemeVariant: DynamicSchemeVariant.fidelity,
      ).copyWith(
        primary: isLight ? const Color(0xFFD9480F) : const Color(0xFFFF8A4C),
        onPrimary: isLight ? Colors.white : const Color(0xFF2A0E00),
        surface: glass.base,
        surfaceContainerLowest: isLight ? Colors.white : const Color(0xFF0D1428),
        surfaceContainerLow: isLight ? const Color(0xFFF4F6FB) : const Color(0xFF121A30),
        surfaceContainer: isLight ? const Color(0xFFEAEEF5) : const Color(0xFF172038),
        surfaceContainerHigh: isLight ? const Color(0xFFE1E6EF) : const Color(0xFF1D2742),
        surfaceContainerHighest: isLight ? const Color(0xFFD6DCE7) : const Color(0xFF25304D),
        onSurfaceVariant: isLight ? const Color(0xFF55607A) : const Color(0xFF9AA6C0),
        outlineVariant: isLight ? const Color(0xFFD3D9E4) : const Color(0xFF2A3554),
      );

  final base = ThemeData(colorScheme: scheme, brightness: brightness, useMaterial3: true);
  final text = _typeScale(base.textTheme).apply(bodyColor: scheme.onSurface, displayColor: scheme.onSurface);
  const radii = AppRadii();
  final panelShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(radii.md),
    side: BorderSide(color: glass.border),
  );
  final fieldBorder = OutlineInputBorder(
    borderRadius: BorderRadius.circular(radii.sm + 2),
    borderSide: BorderSide(color: scheme.outlineVariant),
  );

  return base.copyWith(
    textTheme: text,
    // Screens are transparent: the glow background is painted once behind the navigator.
    scaffoldBackgroundColor: Colors.transparent,
    canvasColor: glass.base,
    visualDensity: VisualDensity.compact,
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        // Fade-through keeps transparent pages from showing through each other.
        TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.iOS: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.macOS: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.linux: FadeForwardsPageTransitionsBuilder(),
      },
    ),
    extensions: [
      const AppSpacing(),
      radii,
      const AppMotion(),
      if (isLight) StatusColors.light else StatusColors.dark,
      glass,
    ],
    appBarTheme: AppBarTheme(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      foregroundColor: scheme.onSurface,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      toolbarHeight: 52,
      titleSpacing: 16,
      titleTextStyle: text.titleLarge?.copyWith(color: scheme.onSurface),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: glass.fill,
      surfaceTintColor: Colors.transparent,
      margin: EdgeInsets.zero,
      shape: panelShape,
    ),
    listTileTheme: ListTileThemeData(
      dense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12),
      minVerticalPadding: 6,
      horizontalTitleGap: 12,
      titleTextStyle: text.titleSmall?.copyWith(color: scheme.onSurface),
      subtitleTextStyle: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
      iconColor: scheme.onSurfaceVariant,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radii.sm)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(64, 46),
        padding: const EdgeInsets.symmetric(horizontal: 18),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radii.sm + 4)),
        textStyle: text.labelLarge,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(64, 42),
        padding: const EdgeInsets.symmetric(horizontal: 14),
        side: BorderSide(color: scheme.outlineVariant),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radii.sm + 4)),
        textStyle: text.labelLarge,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(minimumSize: const Size(48, 40), textStyle: text.labelLarge),
    ),
    iconButtonTheme: IconButtonThemeData(style: IconButton.styleFrom(iconSize: 22)),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      elevation: 2,
      highlightElevation: 4,
      extendedTextStyle: text.labelLarge,
      extendedPadding: const EdgeInsets.symmetric(horizontal: 18),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radii.md + 2)),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      isDense: true,
      fillColor: isLight ? Colors.white.withValues(alpha: 0.7) : Colors.white.withValues(alpha: 0.05),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      labelStyle: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
      hintStyle: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
      helperStyle: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
      border: fieldBorder,
      enabledBorder: fieldBorder,
      focusedBorder: fieldBorder.copyWith(borderSide: BorderSide(color: scheme.primary, width: 1.6)),
    ),
    chipTheme: base.chipTheme.copyWith(
      labelStyle: text.labelMedium,
      padding: const EdgeInsets.symmetric(horizontal: 4),
      side: BorderSide(color: scheme.outlineVariant),
      backgroundColor: glass.fill,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radii.sm)),
    ),
    tabBarTheme: TabBarThemeData(
      labelStyle: text.labelLarge,
      unselectedLabelStyle: text.labelLarge,
      labelColor: scheme.primary,
      unselectedLabelColor: scheme.onSurfaceVariant,
      indicatorColor: scheme.primary,
      dividerColor: Colors.transparent,
      tabAlignment: TabAlignment.start,
      labelPadding: const EdgeInsets.symmetric(horizontal: 14),
    ),
    navigationBarTheme: NavigationBarThemeData(
      height: 62,
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      indicatorColor: scheme.primary.withValues(alpha: isLight ? 0.14 : 0.22),
      labelTextStyle: WidgetStatePropertyAll(text.labelSmall),
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: isLight ? const Color(0xF2FFFFFF) : const Color(0xF2121A30),
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(radii.lg),
        side: BorderSide(color: glass.border),
      ),
      titleTextStyle: text.titleLarge?.copyWith(color: scheme.onSurface),
      contentTextStyle: text.bodyMedium?.copyWith(color: scheme.onSurface),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: isLight ? const Color(0xF5F7F8FC) : const Color(0xF50D1324),
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(radii.lg + 4))),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: isLight ? const Color(0xF7FFFFFF) : const Color(0xF7172038),
      surfaceTintColor: Colors.transparent,
      textStyle: text.bodyMedium,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(radii.md),
        side: BorderSide(color: glass.border),
      ),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: SegmentedButton.styleFrom(
        textStyle: text.labelMedium,
        visualDensity: VisualDensity.compact,
        side: BorderSide(color: scheme.outlineVariant),
      ),
    ),
    dividerTheme: DividerThemeData(color: scheme.outlineVariant.withValues(alpha: 0.6), space: 1),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: scheme.primary),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radii.md)),
    ),
  );
}

// --------------------------------------------------------------- theme mode

const _themeModeKey = 'theme_mode';

/// Light / dark / follow the phone. Saved on the device.
class ThemeModeController extends Notifier<ThemeMode> {
  @override
  ThemeMode build() {
    final saved = ref.read(sharedPreferencesProvider).getString(_themeModeKey);
    return ThemeMode.values.firstWhere((m) => m.name == saved, orElse: () => ThemeMode.system);
  }

  Future<void> set(ThemeMode mode) async {
    state = mode;
    await ref.read(sharedPreferencesProvider).setString(_themeModeKey, mode.name);
  }
}

final themeModeProvider = NotifierProvider<ThemeModeController, ThemeMode>(ThemeModeController.new);
