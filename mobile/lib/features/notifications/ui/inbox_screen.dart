import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:sitelog/app/home_shell.dart';
import 'package:sitelog/core/theme/tokens.dart';
import 'package:sitelog/core/ui/common_widgets.dart';
import 'package:sitelog/core/ui/formatters.dart';
import 'package:sitelog/core/ui/glass.dart';
import 'package:sitelog/features/notifications/data/notifications.dart';

class InboxScreen extends ConsumerWidget {
  const InboxScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final inbox = ref.watch(notificationsProvider);
    final list = inbox.asData?.value ?? const <AppNotification>[];
    final unread = list.where((n) => n.isUnread).length;
    final controller = ref.read(notificationsProvider.notifier);

    final Widget body;
    if (inbox.isLoading && list.isEmpty) {
      body = const SkeletonList(itemHeight: 60);
    } else if (inbox.hasError && list.isEmpty) {
      body = AppErrorView(error: inbox.error!, onRetry: () => ref.invalidate(notificationsProvider));
    } else if (list.isEmpty) {
      body = ListView(
        children: const [
          SizedBox(height: 80),
          AppEmptyState(
            icon: Icons.notifications_none_rounded,
            title: 'All caught up',
            body: 'Posts to approve, rejections, comments and mentions show up here.',
          ),
        ],
      );
    } else {
      final now = DateTime.now();
      body = ListView.separated(
        padding: EdgeInsets.fromLTRB(context.space.md, context.space.md, context.space.md, navBarClearance(context)),
        itemCount: list.length,
        separatorBuilder: (_, _) => SizedBox(height: context.space.xs + 2),
        itemBuilder: (context, i) {
          final n = list[i];
          return _NotificationTile(
            key: ValueKey(n.id),
            n: n,
            now: now,
            onTap: () {
              unawaited(controller.markRead(n).catchError((Object _) {}));
              final route = n.route;
              if (route != null) unawaited(context.push(route));
            },
          );
        },
      );
    }

    return Scaffold(
      appBar: GlassAppBar(
        title: Text(unread == 0 ? 'Inbox' : 'Inbox · $unread new'),
        actions: [
          if (unread > 0)
            TextButton(
              onPressed: () => unawaited(
                controller.markAllRead().catchError((Object e) {
                  if (context.mounted) showErrorSnack(context, e);
                }),
              ),
              child: const Text('Mark all read'),
            ),
        ],
      ),
      body: RefreshIndicator(onRefresh: controller.refresh, child: body),
    );
  }
}

class _NotificationTile extends StatelessWidget {
  const _NotificationTile({super.key, required this.n, required this.now, required this.onTap});

  final AppNotification n;
  final DateTime now;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final (icon, color) = switch (n.kind) {
      'approval_requested' => (Icons.hourglass_top_rounded, context.status.submitted),
      'approved' => (Icons.verified_rounded, context.status.completed),
      'rejected' => (Icons.undo_rounded, context.status.danger),
      'mention' => (Icons.alternate_email_rounded, context.colors.primary),
      'comment' => (Icons.chat_bubble_outline_rounded, context.status.inProgress),
      _ => (Icons.notifications_none_rounded, context.colors.onSurfaceVariant),
    };
    return GlassPanel(
      onTap: onTap,
      tint: n.isUnread ? context.colors.primary : null,
      padding: EdgeInsets.symmetric(horizontal: context.space.md, vertical: context.space.sm + 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: context.space.md,
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(color: color.withValues(alpha: 0.14), shape: BoxShape.circle),
            child: Icon(icon, size: 17, color: color),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: context.space.xxs,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        n.title,
                        style: context.text.titleSmall?.copyWith(
                          fontWeight: n.isUnread ? FontWeight.w700 : FontWeight.w500,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Text(
                      relativeTime(n.createdAt, now: now),
                      style: context.text.labelSmall?.copyWith(color: context.colors.onSurfaceVariant),
                    ),
                  ],
                ),
                if (n.body.isNotEmpty)
                  Text(
                    n.body,
                    style: context.text.bodySmall?.copyWith(color: context.colors.onSurfaceVariant),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
              ],
            ),
          ),
          if (n.isUnread)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(color: context.colors.primary, shape: BoxShape.circle),
              ),
            ),
        ],
      ),
    );
  }
}
