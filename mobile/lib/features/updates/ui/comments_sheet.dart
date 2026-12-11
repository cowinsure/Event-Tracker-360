import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:sitelog/core/models/common.dart';
import 'package:sitelog/core/network/api_exception.dart';
import 'package:sitelog/core/theme/tokens.dart';
import 'package:sitelog/core/ui/common_widgets.dart';
import 'package:sitelog/core/ui/formatters.dart';
import 'package:sitelog/core/ui/status_widgets.dart';
import 'package:sitelog/features/updates/data/update_models.dart';
import 'package:sitelog/features/updates/data/update_repository.dart';
import 'package:sitelog/features/updates/state/update_providers.dart';

/// Feedback thread on one progress update (client, team leader, field team).
class CommentsSheet extends ConsumerStatefulWidget {
  const CommentsSheet({super.key, required this.update, required this.role});

  final ProgressUpdate update;
  final ProjectRole role;

  static Future<void> open(BuildContext context, {required ProgressUpdate update, required ProjectRole role}) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (_) => CommentsSheet(update: update, role: role),
    );
  }

  @override
  ConsumerState<CommentsSheet> createState() => _CommentsSheetState();
}

class _CommentsSheetState extends ConsumerState<CommentsSheet> {
  final _body = TextEditingController();
  String _kind = 'comment';
  bool _internal = false;
  bool _sending = false;

  bool get _updateIsInternal => widget.update.visibility == ContentVisibility.internal;

  @override
  void dispose() {
    _body.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _body.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      await ref
          .read(updateRepositoryProvider)
          .postComment(
            updateId: widget.update.id,
            body: text,
            kind: _kind,
            visibility: (_internal || _updateIsInternal) ? ContentVisibility.internal : ContentVisibility.shared,
          );
      _body.clear();
      ref
        ..invalidate(commentsProvider(widget.update.id))
        ..invalidate(timelineProvider);
    } on ApiException catch (e) {
      if (mounted) showErrorSnack(context, e);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final comments = ref.watch(commentsProvider(widget.update.id));
    final insets = MediaQuery.viewInsetsOf(context);
    return Padding(
      padding: EdgeInsets.only(bottom: insets.bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.85),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.symmetric(horizontal: context.space.md),
              child: Text('Comments · ${widget.update.itemName}', style: context.text.titleMedium),
            ),
            Flexible(
              child: switch (comments) {
                AsyncData(:final value) when value.isEmpty => const Padding(
                  padding: EdgeInsets.all(24),
                  child: AppEmptyState(icon: Icons.forum_outlined, title: 'No comments yet'),
                ),
                AsyncData(:final value) => ListView.separated(
                  shrinkWrap: true,
                  padding: EdgeInsets.all(context.space.md),
                  itemCount: value.length,
                  separatorBuilder: (_, _) => SizedBox(height: context.space.md),
                  itemBuilder: (_, i) => _CommentTile(comment: value[i]),
                ),
                AsyncError(:final error) => AppErrorView(
                  error: error,
                  compact: true,
                  onRetry: () => ref.invalidate(commentsProvider(widget.update.id)),
                ),
                _ => const Padding(
                  padding: EdgeInsets.all(32),
                  child: Center(child: CircularProgressIndicator()),
                ),
              },
            ),
            if (widget.role.canComment) _composer(context),
          ],
        ),
      ),
    );
  }

  Widget _composer(BuildContext context) {
    return Material(
      color: context.colors.surfaceContainerLow,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.all(context.space.sm),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: context.space.xs,
            children: [
              Wrap(
                spacing: context.space.xs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  for (final k in const ['comment', 'suggestion', 'direction'])
                    ChoiceChip(
                      label: Text(k[0].toUpperCase() + k.substring(1)),
                      selected: _kind == k,
                      onSelected: (_) => setState(() => _kind = k),
                    ),
                  if (widget.role.isInternal && !_updateIsInternal)
                    FilterChip(
                      avatar: const Icon(Icons.lock_outline_rounded, size: 16),
                      label: const Text('Internal'),
                      tooltip: 'Hidden from the client and organizer',
                      selected: _internal,
                      onSelected: (v) => setState(() => _internal = v),
                    ),
                ],
              ),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _body,
                      minLines: 1,
                      maxLines: 4,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: const InputDecoration(hintText: 'Write a comment', isDense: true),
                    ),
                  ),
                  IconButton.filled(
                    tooltip: 'Send',
                    onPressed: _sending ? null : _send,
                    icon: _sending
                        ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.send_rounded),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CommentTile extends StatelessWidget {
  const _CommentTile({required this.comment});

  final Comment comment;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: context.space.sm,
      children: [
        UserAvatar(comment.author),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: context.space.xxs,
            children: [
              Wrap(
                spacing: context.space.xs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(comment.author.fullName, style: context.text.labelLarge),
                  Text(relativeTime(comment.createdAt), style: context.text.labelSmall),
                  if (comment.kind != 'comment')
                    Pill(
                      label: comment.kind[0].toUpperCase() + comment.kind.substring(1),
                      color: context.colors.secondary,
                    ),
                  if (comment.visibility == ContentVisibility.internal) const InternalPill(),
                ],
              ),
              Text(comment.body),
            ],
          ),
        ),
      ],
    );
  }
}
