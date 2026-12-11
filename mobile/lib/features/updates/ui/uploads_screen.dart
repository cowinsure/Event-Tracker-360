import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:sitelog/core/db/app_database.dart';
import 'package:sitelog/core/theme/tokens.dart';
import 'package:sitelog/core/ui/common_widgets.dart';
import 'package:sitelog/core/ui/formatters.dart';
import 'package:sitelog/features/items/ui/item_detail_screen.dart';
import 'package:sitelog/features/updates/data/upload_queue.dart';

/// Everything saved on this phone that has not reached the server yet.
class UploadsScreen extends ConsumerWidget {
  const UploadsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pending = ref.watch(pendingUploadsProvider);
    final queue = ref.read(uploadQueueProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Uploads'),
        actions: [IconButton(tooltip: 'Upload now', onPressed: queue.process, icon: const Icon(Icons.sync_rounded))],
      ),
      body: switch (pending) {
        AsyncData(:final value) when value.isEmpty => const AppEmptyState(
          icon: Icons.cloud_done_outlined,
          title: 'All caught up',
          body: 'Every photo and update has reached the server.',
        ),
        AsyncData(:final value) => ListView.separated(
          padding: EdgeInsets.all(context.space.md),
          itemCount: value.length,
          separatorBuilder: (_, _) => SizedBox(height: context.space.sm),
          itemBuilder: (_, i) => _UploadCard(key: ValueKey(value[i].id), upload: value[i]),
        ),
        AsyncError(:final error) => AppErrorView(error: error),
        _ => const SkeletonList(count: 3),
      },
    );
  }
}

class _UploadCard extends ConsumerWidget {
  const _UploadCard({super.key, required this.upload});

  final PendingUpload upload;

  Future<void> _discard(BuildContext context, WidgetRef ref) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Discard this post?'),
        content: const Text('The post and its photos are deleted from this phone. This cannot be undone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Keep')),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: context.colors.error,
              foregroundColor: context.colors.onError,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
    if (ok == true) await ref.read(uploadQueueProvider).discard(upload.id);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final blocked = upload.state == UploadState.blocked.name;
    return Card(
      child: Padding(
        padding: EdgeInsets.all(context.space.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: context.space.sm,
          children: [
            Row(
              children: [
                Expanded(child: Text(upload.itemName, style: context.text.titleMedium)),
                Text(relativeTime(upload.createdAt), style: context.text.labelSmall),
              ],
            ),
            PendingUploadSummary(upload: upload),
            if (upload.attempts > 0 && !blocked)
              Text(
                'Attempt ${upload.attempts}'
                '${upload.nextAttemptAt == null ? '' : ' · next try ${clockTime(upload.nextAttemptAt!)}'}',
                style: context.text.labelSmall,
              ),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              spacing: context.space.sm,
              children: [
                if (blocked) TextButton(onPressed: () => _discard(context, ref), child: const Text('Discard')),
                OutlinedButton.icon(
                  onPressed: () => ref.read(uploadQueueProvider).retry(upload.id),
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('Retry now'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
