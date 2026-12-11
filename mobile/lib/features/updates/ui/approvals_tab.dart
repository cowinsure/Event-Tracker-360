import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:sitelog/core/models/common.dart';
import 'package:sitelog/core/network/api_exception.dart';
import 'package:sitelog/core/theme/tokens.dart';
import 'package:sitelog/core/ui/common_widgets.dart';
import 'package:sitelog/core/ui/formatters.dart';
import 'package:sitelog/core/ui/status_widgets.dart';
import 'package:sitelog/features/items/data/item_repository.dart';
import 'package:sitelog/features/projects/state/project_providers.dart';
import 'package:sitelog/features/updates/data/update_models.dart';
import 'package:sitelog/features/updates/data/update_repository.dart';
import 'package:sitelog/features/updates/state/update_providers.dart';
import 'package:sitelog/features/updates/ui/timeline.dart';

/// Team leader's queue: completions waiting for approval.
class ApprovalsTab extends ConsumerWidget {
  const ApprovalsTab({super.key, required this.projectId});

  final String projectId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pending = ref.watch(pendingApprovalsProvider(projectId));
    return RefreshIndicator(
      onRefresh: () => ref.refresh(pendingApprovalsProvider(projectId).future),
      child: CustomScrollView(
        key: const PageStorageKey('approvals'),
        slivers: [
          switch (pending) {
            AsyncData(:final value) when value.isEmpty => const SliverFillRemaining(
              hasScrollBody: false,
              child: AppEmptyState(
                icon: Icons.task_alt_rounded,
                title: 'Nothing to approve',
                body: 'When the field team marks an item complete it will wait here for you.',
              ),
            ),
            AsyncData(:final value) => SliverPadding(
              padding: EdgeInsets.all(context.space.md),
              sliver: SliverList.separated(
                itemCount: value.length,
                separatorBuilder: (_, _) => SizedBox(height: context.space.md),
                itemBuilder: (_, i) => ApprovalCard(key: ValueKey(value[i].id), update: value[i], projectId: projectId),
              ),
            ),
            AsyncError(:final error) => SliverFillRemaining(
              hasScrollBody: false,
              child: AppErrorView(error: error, onRetry: () => ref.invalidate(pendingApprovalsProvider(projectId))),
            ),
            _ => const SliverFillRemaining(child: SkeletonList(itemHeight: 220, count: 3)),
          },
        ],
      ),
    );
  }
}

class ApprovalCard extends ConsumerStatefulWidget {
  const ApprovalCard({super.key, required this.update, required this.projectId});

  final ProgressUpdate update;
  final String projectId;

  @override
  ConsumerState<ApprovalCard> createState() => _ApprovalCardState();
}

class _ApprovalCardState extends ConsumerState<ApprovalCard> {
  bool _busy = false;

  Future<void> _review({required bool approve}) async {
    String? note;
    if (!approve) {
      note = await promptForText(
        context,
        title: 'Reject completion',
        message: 'The item goes back to "in progress". Tell the team what to fix.',
        label: 'Reason',
        confirm: 'Reject',
        destructive: true,
      );
      if (note == null) return;
    }
    setState(() => _busy = true);
    final repo = ref.read(updateRepositoryProvider);
    try {
      if (approve) {
        await repo.approve(widget.update.id);
      } else {
        await repo.reject(widget.update.id, note!);
      }
      if (mounted) showInfoSnack(context, approve ? 'Approved: ${widget.update.itemName}' : 'Sent back to the team');
    } on ApiException catch (e) {
      if (mounted) showErrorSnack(context, e);
    } finally {
      ref
        ..invalidate(pendingApprovalsProvider(widget.projectId))
        ..invalidate(dashboardProvider(widget.projectId))
        ..invalidate(timelineProvider);
      try {
        await ref.read(itemRepositoryProvider).sync(widget.projectId);
      } on ApiException {
        // List refreshes next time.
      }
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final u = widget.update;
    return Card(
      child: Padding(
        padding: EdgeInsets.all(context.space.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: context.space.sm,
          children: [
            Text(u.itemName, style: context.text.titleMedium),
            Row(
              spacing: context.space.sm,
              children: [
                UserAvatar(u.author, radius: 12),
                Expanded(
                  child: Text(
                    '${u.author.fullName} · ${relativeTime(u.createdAt)}',
                    style: context.text.bodySmall?.copyWith(color: context.colors.onSurfaceVariant),
                  ),
                ),
              ],
            ),
            UpdateBody(update: u, role: ProjectRole.teamLeader),
            Row(
              spacing: context.space.sm,
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _busy ? null : () => _review(approve: false),
                    icon: const Icon(Icons.close_rounded),
                    label: const Text('Reject'),
                  ),
                ),
                Expanded(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: context.status.completed),
                    onPressed: _busy ? null : () => _review(approve: true),
                    icon: const Icon(Icons.check_rounded),
                    label: const Text('Approve'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
