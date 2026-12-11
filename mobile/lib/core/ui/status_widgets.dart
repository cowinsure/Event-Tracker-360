import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:sitelog/core/config/app_config.dart';
import 'package:sitelog/core/models/common.dart';
import 'package:sitelog/core/theme/tokens.dart';
import 'package:sitelog/core/ui/formatters.dart';

extension WorkStatusStyle on WorkStatus {
  Color color(BuildContext context) => switch (this) {
    WorkStatus.notStarted => context.status.notStarted,
    WorkStatus.inProgress => context.status.inProgress,
    WorkStatus.submitted => context.status.submitted,
    WorkStatus.completed => context.status.completed,
  };

  IconData get icon => switch (this) {
    WorkStatus.notStarted => Icons.radio_button_unchecked_rounded,
    WorkStatus.inProgress => Icons.construction_rounded,
    WorkStatus.submitted => Icons.hourglass_top_rounded,
    WorkStatus.completed => Icons.check_circle_rounded,
  };
}

extension ItemFlagStyle on ItemFlag {
  Color color(BuildContext context) => switch (this) {
    ItemFlag.none => context.colors.onSurfaceVariant,
    ItemFlag.warning => context.status.warning,
    ItemFlag.danger => context.status.danger,
    ItemFlag.highPriority => context.status.highPriority,
  };

  IconData get icon => switch (this) {
    ItemFlag.none => Icons.outlined_flag_rounded,
    ItemFlag.warning => Icons.warning_amber_rounded,
    ItemFlag.danger => Icons.dangerous_rounded,
    ItemFlag.highPriority => Icons.priority_high_rounded,
  };
}

/// Small pill with icon + label (never colour alone).
class Pill extends StatelessWidget {
  const Pill({super.key, required this.label, required this.color, this.icon});

  final String label;
  final Color color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: context.space.sm - 1, vertical: context.space.xxs),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: color.withValues(alpha: 0.28)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: context.space.xxs + 1,
        children: [
          if (icon != null) Icon(icon, size: 12, color: color),
          Text(
            label,
            style: context.text.labelSmall?.copyWith(color: color, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}

class StatusPill extends StatelessWidget {
  const StatusPill(this.status, {super.key});

  final WorkStatus status;

  @override
  Widget build(BuildContext context) => Pill(label: status.label, color: status.color(context), icon: status.icon);
}

class FlagPill extends StatelessWidget {
  const FlagPill(this.flag, {super.key, this.note = ''});

  final ItemFlag flag;
  final String note;

  @override
  Widget build(BuildContext context) {
    if (flag == ItemFlag.none) return const SizedBox.shrink();
    return Tooltip(
      message: note.isEmpty ? flag.label : '${flag.label}: $note',
      child: Pill(label: flag.label, color: flag.color(context), icon: flag.icon),
    );
  }
}

class InternalPill extends StatelessWidget {
  const InternalPill({super.key});

  @override
  Widget build(BuildContext context) =>
      Pill(label: 'Internal', color: context.status.internal, icon: Icons.lock_outline_rounded);
}

/// Two-layer bar: light = reported (includes awaiting approval), solid = approved.
class DualProgressBar extends StatelessWidget {
  const DualProgressBar({super.key, required this.reported, required this.approved, this.height = 8});

  final double reported;
  final double approved;
  final double height;

  @override
  Widget build(BuildContext context) {
    final done = context.status.completed;
    return Semantics(
      label: 'Progress ${percent(approved)} approved, ${percent(reported)} reported',
      child: ClipRRect(
        borderRadius: BorderRadius.circular(height),
        child: SizedBox(
          height: height,
          child: Stack(
            fit: StackFit.expand,
            children: [
              ColoredBox(color: context.colors.surfaceContainerHighest),
              FractionallySizedBox(
                alignment: Alignment.centerLeft,
                widthFactor: (reported / 100).clamp(0, 1),
                child: ColoredBox(color: context.status.submitted.withValues(alpha: 0.45)),
              ),
              FractionallySizedBox(
                alignment: Alignment.centerLeft,
                widthFactor: (approved / 100).clamp(0, 1),
                child: ColoredBox(color: done),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class ProgressFigures extends StatelessWidget {
  const ProgressFigures({super.key, required this.reported, required this.approved});

  final double reported;
  final double approved;

  @override
  Widget build(BuildContext context) {
    final numbers = context.text.labelMedium?.copyWith(
      fontFeatures: const [FontFeature.tabularFigures()],
      color: context.colors.onSurfaceVariant,
    );
    return Wrap(
      spacing: context.space.sm,
      children: [
        Text('${percent(approved)} approved', style: numbers?.copyWith(fontWeight: FontWeight.w700)),
        if (reported > approved) Text('· ${percent(reported)} reported', style: numbers),
      ],
    );
  }
}

class UserAvatar extends StatelessWidget {
  const UserAvatar(this.user, {super.key, this.radius = 16});

  final UserMini? user;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return CircleAvatar(
      radius: radius,
      backgroundColor: context.colors.secondaryContainer,
      child: Text(
        user?.initials ?? '?',
        style: TextStyle(
          fontSize: radius * 0.75,
          fontWeight: FontWeight.w700,
          color: context.colors.onSecondaryContainer,
        ),
      ),
    );
  }
}

/// Image from the API's media URLs, with loading and broken states.
class NetworkPhoto extends ConsumerWidget {
  const NetworkPhoto(this.url, {super.key, this.fit = BoxFit.cover, this.semanticLabel});

  final String url;
  final BoxFit fit;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final full = resolveMediaUrl(ref.watch(serverUrlProvider), url);
    return Image.network(
      full,
      fit: fit,
      semanticLabel: semanticLabel,
      loadingBuilder: (context, child, progress) =>
          progress == null ? child : ColoredBox(color: context.colors.surfaceContainerHigh),
      errorBuilder: (context, _, _) => ColoredBox(
        color: context.colors.surfaceContainerHigh,
        child: Icon(Icons.broken_image_outlined, color: context.colors.onSurfaceVariant),
      ),
    );
  }
}
