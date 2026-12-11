import 'package:flutter/material.dart';

/// Design direction: "glass site-ops".
/// Frosted glass panels over a soft colour-glow background, one safety-orange
/// accent, a compact type scale so a screen holds more, and semantic status
/// colours that still read in sunlight. Tabular numbers for progress.

@immutable
class AppSpacing extends ThemeExtension<AppSpacing> {
  const AppSpacing();

  final double xxs = 2;
  final double xs = 4;
  final double sm = 8;
  final double md = 12;
  final double lg = 20;
  final double xl = 28;
  final double xxl = 40;

  @override
  AppSpacing copyWith() => this;

  @override
  AppSpacing lerp(AppSpacing? other, double t) => this;
}

@immutable
class AppRadii extends ThemeExtension<AppRadii> {
  const AppRadii();

  final double sm = 8;
  final double md = 14;
  final double lg = 20;

  @override
  AppRadii copyWith() => this;

  @override
  AppRadii lerp(AppRadii? other, double t) => this;
}

@immutable
class AppMotion extends ThemeExtension<AppMotion> {
  const AppMotion();

  final Duration short = const Duration(milliseconds: 180);
  final Duration medium = const Duration(milliseconds: 300);
  final Curve standard = Curves.easeOutCubic;

  @override
  AppMotion copyWith() => this;

  @override
  AppMotion lerp(AppMotion? other, double t) => this;
}

/// Colours for work status and flags. Never used alone: always with an icon or label.
@immutable
class StatusColors extends ThemeExtension<StatusColors> {
  const StatusColors({
    required this.notStarted,
    required this.inProgress,
    required this.submitted,
    required this.completed,
    required this.warning,
    required this.danger,
    required this.highPriority,
    required this.internal,
  });

  final Color notStarted;
  final Color inProgress;
  final Color submitted;
  final Color completed;
  final Color warning;
  final Color danger;
  final Color highPriority;
  final Color internal;

  static const light = StatusColors(
    notStarted: Color(0xFF64748B),
    inProgress: Color(0xFF1D4ED8),
    submitted: Color(0xFFB45309),
    completed: Color(0xFF15803D),
    warning: Color(0xFFB45309),
    danger: Color(0xFFB91C1C),
    highPriority: Color(0xFF7E22CE),
    internal: Color(0xFF475569),
  );

  static const dark = StatusColors(
    notStarted: Color(0xFF94A3B8),
    inProgress: Color(0xFF93C5FD),
    submitted: Color(0xFFFCD34D),
    completed: Color(0xFF86EFAC),
    warning: Color(0xFFFCD34D),
    danger: Color(0xFFFCA5A5),
    highPriority: Color(0xFFD8B4FE),
    internal: Color(0xFFCBD5E1),
  );

  @override
  StatusColors copyWith() => this;

  @override
  StatusColors lerp(StatusColors? other, double t) {
    if (other == null) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return StatusColors(
      notStarted: l(notStarted, other.notStarted),
      inProgress: l(inProgress, other.inProgress),
      submitted: l(submitted, other.submitted),
      completed: l(completed, other.completed),
      warning: l(warning, other.warning),
      danger: l(danger, other.danger),
      highPriority: l(highPriority, other.highPriority),
      internal: l(internal, other.internal),
    );
  }
}

/// Glass surfaces and the glow background behind them.
@immutable
class GlassStyle extends ThemeExtension<GlassStyle> {
  const GlassStyle({
    required this.fill,
    required this.fillStrong,
    required this.border,
    required this.shadow,
    required this.base,
    required this.glows,
    required this.blur,
  });

  /// Panel fill (cards, tiles).
  final Color fill;

  /// Bars and sheets that content scrolls under.
  final Color fillStrong;

  /// Hairline highlight around panels.
  final Color border;
  final Color shadow;

  /// Background colour under the glows.
  final Color base;

  /// Soft colour glows painted on the background (top-left, top-right, bottom).
  final List<Color> glows;
  final double blur;

  static const light = GlassStyle(
    fill: Color(0xB8FFFFFF),
    fillStrong: Color(0xD9F7F8FC),
    border: Color(0x99FFFFFF),
    shadow: Color(0x140F172A),
    base: Color(0xFFEDF0F7),
    glows: [Color(0x80FFB48A), Color(0x708EC5FF), Color(0x66C4B5FD)],
    blur: 18,
  );

  static const dark = GlassStyle(
    fill: Color(0x14FFFFFF),
    fillStrong: Color(0xB30D1324),
    border: Color(0x1FFFFFFF),
    shadow: Color(0x40000000),
    base: Color(0xFF090E1C),
    glows: [Color(0x40F97316), Color(0x427C3AED), Color(0x300EA5E9)],
    blur: 22,
  );

  @override
  GlassStyle copyWith() => this;

  @override
  GlassStyle lerp(GlassStyle? other, double t) {
    if (other == null) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return GlassStyle(
      fill: l(fill, other.fill),
      fillStrong: l(fillStrong, other.fillStrong),
      border: l(border, other.border),
      shadow: l(shadow, other.shadow),
      base: l(base, other.base),
      glows: [for (var i = 0; i < glows.length; i++) l(glows[i], other.glows[i])],
      blur: blur + (other.blur - blur) * t,
    );
  }
}

extension ThemeX on BuildContext {
  GlassStyle get glass => Theme.of(this).extension<GlassStyle>()!;
  ThemeData get theme => Theme.of(this);
  ColorScheme get colors => Theme.of(this).colorScheme;
  TextTheme get text => Theme.of(this).textTheme;
  AppSpacing get space => Theme.of(this).extension<AppSpacing>()!;
  AppRadii get radii => Theme.of(this).extension<AppRadii>()!;
  AppMotion get motion => Theme.of(this).extension<AppMotion>()!;
  StatusColors get status => Theme.of(this).extension<StatusColors>()!;
}
