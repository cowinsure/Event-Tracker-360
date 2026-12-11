import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:sitelog/core/models/common.dart';
import 'package:sitelog/core/theme/tokens.dart';
import 'package:sitelog/core/ui/common_widgets.dart';
import 'package:sitelog/core/ui/formatters.dart';
import 'package:sitelog/core/ui/photo_viewer.dart';
import 'package:sitelog/core/ui/status_widgets.dart';
import 'package:sitelog/features/updates/data/update_models.dart';
import 'package:sitelog/features/updates/data/update_repository.dart';
import 'package:sitelog/features/updates/state/update_providers.dart';
import 'package:sitelog/features/updates/ui/comments_sheet.dart';

/// Activity feed as a sliver, grouped by day, loading older pages on scroll.
class TimelineSliver extends ConsumerWidget {
  const TimelineSliver({super.key, required this.source, required this.role, this.showItemNames = false});

  final TimelineSource source;
  final ProjectRole role;
  final bool showItemNames;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final timeline = ref.watch(timelineProvider(source));
    return switch (timeline) {
      AsyncData(:final value) when value.entries.isEmpty => const SliverToBoxAdapter(
        child: AppEmptyState(
          icon: Icons.timeline_rounded,
          title: 'No activity yet',
          body: 'Photos, status changes and comments will appear here hour by hour.',
        ),
      ),
      AsyncData(:final value) => _TimelineList(
        state: value,
        role: role,
        showItemNames: showItemNames,
        onLoadMore: () => ref.read(timelineProvider(source).notifier).loadMore(),
      ),
      AsyncError(:final error) => SliverToBoxAdapter(
        child: AppErrorView(error: error, compact: true, onRetry: () => ref.invalidate(timelineProvider(source))),
      ),
      _ => SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsets.all(context.space.md),
          child: Column(spacing: context.space.sm, children: const [SkeletonBox(height: 120), SkeletonBox(height: 72)]),
        ),
      ),
    };
  }
}

class _TimelineList extends StatelessWidget {
  const _TimelineList({required this.state, required this.role, required this.showItemNames, required this.onLoadMore});

  final TimelineState state;
  final ProjectRole role;
  final bool showItemNames;
  final Future<void> Function() onLoadMore;

  @override
  Widget build(BuildContext context) {
    final entries = state.entries;
    final count = entries.length + 1; // + footer
    return SliverPadding(
      padding: EdgeInsets.symmetric(horizontal: context.space.md),
      sliver: SliverList.builder(
        itemCount: count,
        itemBuilder: (context, i) {
          if (i == entries.length) {
            return _Footer(state: state, onLoadMore: onLoadMore);
          }
          if (i >= entries.length - 3 && state.hasMore && !state.loadingMore && state.loadMoreError == null) {
            unawaited(Future.microtask(onLoadMore));
          }
          final entry = entries[i];
          final showDay = i == 0 || !_sameDay(entries[i - 1].createdAt, entry.createdAt);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (showDay)
                Padding(
                  padding: EdgeInsets.only(top: context.space.md, bottom: context.space.sm),
                  child: Text(dayHeading(entry.createdAt), style: context.text.labelLarge),
                ),
              TimelineEntryTile(key: ValueKey(entry.id), entry: entry, role: role, showItemName: showItemNames),
            ],
          );
        },
      ),
    );
  }

  static bool _sameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;
}

class _Footer extends StatelessWidget {
  const _Footer({required this.state, required this.onLoadMore});

  final TimelineState state;
  final Future<void> Function() onLoadMore;

  @override
  Widget build(BuildContext context) {
    if (state.loadingMore) {
      return Padding(
        padding: EdgeInsets.all(context.space.md),
        child: const Center(child: CircularProgressIndicator()),
      );
    }
    if (state.loadMoreError != null) {
      return Center(
        child: TextButton.icon(
          onPressed: onLoadMore,
          icon: const Icon(Icons.refresh_rounded),
          label: const Text("Couldn't load older activity. Retry"),
        ),
      );
    }
    if (!state.hasMore) {
      return Padding(
        padding: EdgeInsets.all(context.space.lg),
        child: Center(
          child: Text('Start of timeline', style: context.text.bodySmall?.copyWith(color: context.colors.outline)),
        ),
      );
    }
    return const SizedBox(height: 48);
  }
}

({IconData icon, Color color}) _verbStyle(BuildContext context, String verb) => switch (verb) {
  'completion_approved' => (icon: Icons.verified_rounded, color: context.status.completed),
  'completion_rejected' => (icon: Icons.block_rounded, color: context.status.danger),
  'completion_submitted' => (icon: Icons.hourglass_top_rounded, color: context.status.submitted),
  'status_reversed' => (icon: Icons.undo_rounded, color: context.status.warning),
  'status_changed' => (icon: Icons.swap_horiz_rounded, color: context.status.inProgress),
  'update_posted' => (icon: Icons.photo_camera_rounded, color: context.colors.primary),
  'comment_added' => (icon: Icons.chat_bubble_outline_rounded, color: context.colors.secondary),
  'item_flagged' => (icon: Icons.flag_rounded, color: context.status.danger),
  'item_deactivated' => (icon: Icons.remove_circle_outline_rounded, color: context.status.notStarted),
  'item_activated' => (icon: Icons.add_circle_outline_rounded, color: context.status.inProgress),
  'item_created' => (icon: Icons.add_box_outlined, color: context.status.inProgress),
  _ => (icon: Icons.edit_note_rounded, color: context.colors.onSurfaceVariant),
};

class TimelineEntryTile extends StatelessWidget {
  const TimelineEntryTile({super.key, required this.entry, required this.role, this.showItemName = false});

  final ActivityEntry entry;
  final ProjectRole role;
  final bool showItemName;

  @override
  Widget build(BuildContext context) {
    final style = _verbStyle(context, entry.verb);
    final update = entry.update;
    final comment = entry.comment;
    final isCommentOnUpdate = comment != null && update != null;
    return Padding(
      padding: EdgeInsets.only(bottom: context.space.md),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 44,
            child: Column(
              children: [
                Text(clockTime(entry.createdAt), style: context.text.labelSmall),
                SizedBox(height: context.space.xs),
                CircleAvatar(
                  radius: 14,
                  backgroundColor: style.color.withValues(alpha: 0.14),
                  child: Icon(style.icon, size: 16, color: style.color),
                ),
              ],
            ),
          ),
          SizedBox(width: context.space.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: context.space.xs,
              children: [
                Text.rich(
                  TextSpan(
                    children: [
                      if (entry.actor != null)
                        TextSpan(
                          text: '${entry.actor!.fullName}  ',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      TextSpan(text: entry.summary),
                    ],
                  ),
                  style: context.text.bodyMedium,
                ),
                Wrap(
                  spacing: context.space.xs,
                  children: [
                    if (entry.visibility == ContentVisibility.internal) const InternalPill(),
                    if (comment != null && comment.kind != 'comment')
                      Pill(
                        label: comment.kind[0].toUpperCase() + comment.kind.substring(1),
                        color: context.colors.secondary,
                      ),
                  ],
                ),
                // A comment entry links to its update instead of repeating the photos.
                if (update != null && !isCommentOnUpdate) UpdateBody(update: update, role: role),
                if (isCommentOnUpdate)
                  TextButton.icon(
                    onPressed: () => CommentsSheet.open(context, update: update, role: role),
                    icon: const Icon(Icons.forum_outlined, size: 18),
                    label: const Text('Open thread'),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Remark, photos, status and approval state of one progress update.
class UpdateBody extends StatelessWidget {
  const UpdateBody({super.key, required this.update, required this.role, this.trailing});

  final ProgressUpdate update;
  final ProjectRole role;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final approvalColor = switch (update.approvalState) {
      ApprovalState.approved => context.status.completed,
      ApprovalState.rejected => context.status.danger,
      ApprovalState.pending => context.status.submitted,
      _ => context.status.notStarted,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: context.space.sm,
      children: [
        if (update.remark.isNotEmpty) Text(update.remark, style: context.text.bodyLarge),
        if (update.photos.isNotEmpty) PhotoStrip(photos: update.photos, caption: update.remark),
        Wrap(
          spacing: context.space.xs,
          runSpacing: context.space.xs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (update.statusTo != null) StatusPill(update.statusTo!),
            if (update.approvalState != ApprovalState.notRequired && update.approvalState.label.isNotEmpty)
              Pill(label: update.approvalState.label, color: approvalColor),
            if (update.hasUnverifiedPhotos)
              Tooltip(
                message: 'Picked from the gallery, so the capture time is not verified',
                child: Pill(label: 'Gallery photo', color: context.status.warning, icon: Icons.photo_library_outlined),
              ),
          ],
        ),
        if (update.reviewNote.isNotEmpty)
          Text(
            '${update.reviewedBy?.fullName ?? 'Reviewer'}: ${update.reviewNote}',
            style: context.text.bodyMedium?.copyWith(fontStyle: FontStyle.italic),
          ),
        Row(
          children: [
            TextButton.icon(
              onPressed: () => CommentsSheet.open(context, update: update, role: role),
              icon: const Icon(Icons.chat_bubble_outline_rounded, size: 18),
              label: Text(
                update.commentCount == 0
                    ? (role.canComment ? 'Comment' : 'No comments')
                    : '${update.commentCount} comment${update.commentCount == 1 ? '' : 's'}',
              ),
            ),
            const Spacer(),
            ?trailing,
          ],
        ),
      ],
    );
  }
}

class PhotoStrip extends StatelessWidget {
  const PhotoStrip({super.key, required this.photos, this.caption});

  final List<UpdatePhoto> photos;
  final String? caption;

  @override
  Widget build(BuildContext context) {
    final viewer = [for (final p in photos) (url: p.image, filePath: null)];
    return SizedBox(
      height: 112,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: photos.length,
        separatorBuilder: (_, _) => SizedBox(width: context.space.sm),
        itemBuilder: (context, i) => ClipRRect(
          borderRadius: BorderRadius.circular(context.radii.sm),
          child: InkWell(
            onTap: () => PhotoViewerScreen.open(context, viewer, index: i, caption: caption),
            child: SizedBox(
              width: 148,
              child: NetworkPhoto(photos[i].preview, semanticLabel: 'Progress photo ${i + 1}'),
            ),
          ),
        ),
      ),
    );
  }
}

/// Re-exported so other screens can reload timelines after actions.
void refreshTimelines(WidgetRef ref) => ref.invalidate(timelineProvider);
