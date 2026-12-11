import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import 'package:sitelog/core/theme/tokens.dart';

/// The soft colour-glow background, painted once behind every screen.
/// Pure gradients (no blur filter) so it costs nothing per frame.
class AppBackground extends StatelessWidget {
  const AppBackground({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final g = context.glass;
    RadialGradient glow(Alignment at, Color c, double radius) =>
        RadialGradient(center: at, radius: radius, colors: [c, c.withValues(alpha: 0)]);
    return DecoratedBox(
      decoration: BoxDecoration(color: g.base),
      child: DecoratedBox(
        decoration: BoxDecoration(gradient: glow(const Alignment(-1.1, -1.0), g.glows[0], 1.1)),
        child: DecoratedBox(
          decoration: BoxDecoration(gradient: glow(const Alignment(1.2, -0.55), g.glows[1], 1.0)),
          child: DecoratedBox(
            decoration: BoxDecoration(gradient: glow(const Alignment(0.2, 1.25), g.glows[2], 1.2)),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// Frosted blur for surfaces that content scrolls under (app bars, nav bar,
/// pinned tab bars). Use as an app bar's `flexibleSpace`, or wrap a bar.
class GlassBlur extends StatelessWidget {
  const GlassBlur({super.key, this.child, this.borderTop = false, this.borderBottom = false});

  final Widget? child;
  final bool borderTop;
  final bool borderBottom;

  @override
  Widget build(BuildContext context) {
    final g = context.glass;
    final line = BorderSide(color: g.border);
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: g.blur, sigmaY: g.blur),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: g.fillStrong,
            border: Border(top: borderTop ? line : BorderSide.none, bottom: borderBottom ? line : BorderSide.none),
          ),
          child: child ?? const SizedBox.expand(),
        ),
      ),
    );
  }
}

/// A glass panel: translucent fill, hairline highlight, soft shadow.
/// Cards already look like this through the theme; use this for custom blocks.
class GlassPanel extends StatelessWidget {
  const GlassPanel({super.key, required this.child, this.padding, this.onTap, this.radius, this.tint});

  final Widget child;
  final EdgeInsetsGeometry? padding;
  final VoidCallback? onTap;
  final double? radius;

  /// Optional accent wash, e.g. the primary colour for a highlighted block.
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    final g = context.glass;
    final r = BorderRadius.circular(radius ?? context.radii.md);
    final content = Padding(padding: padding ?? EdgeInsets.all(context.space.md), child: child);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: r,
        boxShadow: [BoxShadow(color: g.shadow, blurRadius: 18, offset: const Offset(0, 6))],
      ),
      child: Material(
        color: tint == null ? g.fill : Color.alphaBlend(tint!.withValues(alpha: 0.10), g.fill),
        shape: RoundedRectangleBorder(
          borderRadius: r,
          side: BorderSide(color: g.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: onTap == null ? content : InkWell(onTap: onTap, child: content),
      ),
    );
  }
}

/// Small all-caps heading above a group of rows.
class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key, this.trailing, this.padding});

  final String text;
  final Widget? trailing;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding ?? EdgeInsets.fromLTRB(context.space.xs, context.space.md, context.space.xs, context.space.xs),
      child: Row(
        children: [
          Expanded(
            child: Text(
              text.toUpperCase(),
              style: context.text.labelSmall?.copyWith(color: context.colors.onSurfaceVariant, letterSpacing: 0.8),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// Glass app bar: blurred, with a hairline under it.
class GlassAppBar extends AppBar {
  GlassAppBar({super.key, super.title, super.actions, super.bottom, super.leading})
    : super(flexibleSpace: const GlassBlur(borderBottom: true));
}
