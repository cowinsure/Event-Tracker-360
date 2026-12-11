import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:sitelog/core/db/app_database.dart';
import 'package:sitelog/core/models/common.dart';
import 'package:sitelog/core/network/api_exception.dart';
import 'package:sitelog/core/theme/tokens.dart';
import 'package:sitelog/core/ui/common_widgets.dart';
import 'package:sitelog/core/ui/formatters.dart';
import 'package:sitelog/core/ui/photo_viewer.dart';
import 'package:sitelog/core/ui/status_widgets.dart';
import 'package:sitelog/features/items/data/item.dart';
import 'package:sitelog/features/items/data/item_repository.dart';
import 'package:sitelog/features/items/state/item_providers.dart';
import 'package:sitelog/features/items/ui/item_list_tab.dart';
import 'package:sitelog/features/projects/state/project_providers.dart';
import 'package:sitelog/features/updates/data/upload_queue.dart';
import 'package:sitelog/features/updates/state/update_providers.dart';
import 'package:sitelog/features/updates/ui/timeline.dart';

class ItemDetailScreen extends ConsumerWidget {
  const ItemDetailScreen({super.key, required this.projectId, required this.itemId});

  final String projectId;
  final String itemId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final item = ref.watch(itemProvider(itemId));
    final role = ref.watch(projectProvider(projectId)).asData?.value?.myRole ?? ProjectRole.unknown;
    return switch (item) {
      AsyncData(value: final i?) => _ItemDetail(item: i, role: role),
      AsyncData() => Scaffold(
        appBar: AppBar(),
        body: const AppEmptyState(icon: Icons.help_outline_rounded, title: 'Item not found on this phone'),
      ),
      AsyncError(:final error) => Scaffold(
        appBar: AppBar(),
        body: AppErrorView(error: error),
      ),
      _ => Scaffold(appBar: AppBar(), body: const SkeletonList()),
    };
  }
}

enum _Action { flag, edit, addSub, disable, enable }

class _ItemDetail extends ConsumerWidget {
  const _ItemDetail({required this.item, required this.role});

  final Item item;
  final ProjectRole role;

  String get _base => '/projects/${item.projectId}/items';

  Future<void> _run(BuildContext context, Future<Object?> Function() action, String done) async {
    try {
      await action();
      if (context.mounted) showInfoSnack(context, done);
    } on ApiException catch (e) {
      if (context.mounted) showErrorSnack(context, e);
    }
  }

  Future<void> _onAction(BuildContext context, WidgetRef ref, _Action action) async {
    final repo = ref.read(itemRepositoryProvider);
    switch (action) {
      case _Action.edit:
        await context.push('$_base/${item.id}/edit');
      case _Action.addSub:
        await context.push('$_base/new?parent=${item.id}');
      case _Action.flag:
        final choice = await showModalBottomSheet<(ItemFlag, String)>(
          context: context,
          showDragHandle: true,
          builder: (_) => _FlagSheet(current: item.flag, note: item.flagNote),
        );
        if (choice == null || !context.mounted) return;
        await _run(
          context,
          () => repo.setFlag(item.id, choice.$1.api, choice.$2),
          choice.$1 == ItemFlag.none ? 'Flag cleared' : 'Flagged: ${choice.$1.label}',
        );
      case _Action.disable:
        final reason = await promptForText(
          context,
          title: 'Disable "${item.name}"?',
          message:
              'It leaves the progress count but stays on record (and in the cost history). '
              'You can re-enable it later.',
          label: 'Reason (e.g. client changed the design)',
          confirm: 'Disable',
          destructive: true,
        );
        if (reason == null || !context.mounted) return;
        await _run(context, () => repo.deactivate(item.id, reason), 'Item disabled');
      case _Action.enable:
        await _run(context, () => repo.activate(item.id), 'Item re-enabled');
    }
    ref.invalidate(timelineProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final source = (id: item.id, isItem: true);
    final canPost = role.isInternal && item.isActive;
    return Scaffold(
      body: RefreshIndicator(
        onRefresh: () async {
          try {
            await ref.read(itemRepositoryProvider).sync(item.projectId);
          } on ApiException catch (e) {
            if (context.mounted) showErrorSnack(context, e);
          }
          await ref.read(timelineProvider(source).notifier).refresh();
        },
        child: CustomScrollView(
          slivers: [
            SliverAppBar(
              pinned: true,
              title: Text(item.name),
              actions: [
                if (role.isInternal)
                  PopupMenuButton<_Action>(
                    tooltip: 'Item actions',
                    onSelected: (a) => _onAction(context, ref, a),
                    itemBuilder: (_) => [
                      if (item.isActive)
                        const PopupMenuItem(
                          value: _Action.flag,
                          child: ListTile(leading: Icon(Icons.flag_outlined), title: Text('Flag')),
                        ),
                      if (role.canManage) ...[
                        const PopupMenuItem(
                          value: _Action.edit,
                          child: ListTile(leading: Icon(Icons.edit_outlined), title: Text('Edit')),
                        ),
                        if (item.isMaster && item.isActive)
                          const PopupMenuItem(
                            value: _Action.addSub,
                            child: ListTile(leading: Icon(Icons.playlist_add_rounded), title: Text('Add sub-item')),
                          ),
                        if (item.isActive)
                          const PopupMenuItem(
                            value: _Action.disable,
                            child: ListTile(leading: Icon(Icons.block_rounded), title: Text('Disable')),
                          )
                        else
                          const PopupMenuItem(
                            value: _Action.enable,
                            child: ListTile(leading: Icon(Icons.restore_rounded), title: Text('Re-enable')),
                          ),
                      ],
                    ],
                  ),
              ],
            ),
            if (item.designImage != null && item.designImage!.isNotEmpty)
              SliverToBoxAdapter(
                child: GestureDetector(
                  onTap: () =>
                      PhotoViewerScreen.open(context, [(url: item.designImage, filePath: null)], caption: 'Design'),
                  child: AspectRatio(
                    aspectRatio: 16 / 9,
                    child: NetworkPhoto(item.designImage!, semanticLabel: 'Design'),
                  ),
                ),
              ),
            SliverToBoxAdapter(child: _InfoCard(item: item)),
            if (item.isMaster)
              SliverToBoxAdapter(
                child: _SubItems(item: item, role: role),
              ),
            if (!item.isMaster) SliverToBoxAdapter(child: _ParentLink(item: item)),
            SliverToBoxAdapter(child: _PendingForItem(itemId: item.id)),
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(context.space.md, context.space.lg, context.space.md, 0),
                child: Text('Activity', style: context.text.titleLarge),
              ),
            ),
            TimelineSliver(source: source, role: role, showItemNames: item.isMaster),
            SliverToBoxAdapter(child: SizedBox(height: context.space.xxl)),
          ],
        ),
      ),
      bottomNavigationBar: canPost
          ? SafeArea(
              child: Padding(
                padding: EdgeInsets.fromLTRB(context.space.md, context.space.sm, context.space.md, context.space.sm),
                child: FilledButton.icon(
                  onPressed: () => context.push('$_base/${item.id}/post'),
                  icon: const Icon(Icons.add_a_photo_rounded),
                  label: const Text('Post progress'),
                ),
              ),
            )
          : null,
    );
  }
}

class _InfoCard extends StatelessWidget {
  const _InfoCard({required this.item});

  final Item item;

  @override
  Widget build(BuildContext context) {
    final facts = <(String, String)>[
      if (item.placement.isNotEmpty) ('Placement', item.placement),
      ('Quantity', quantity(item.quantity, item.unit)),
      if (item.estimatedHours != null) ('Estimated', '${quantity(item.estimatedHours!, '')} h'),
      if (item.weight != 1) ('Weight', quantity(item.weight, '')),
      if (item.cost != null) ('Cost', quantity(item.cost!, '')),
      ('Last update', item.lastUpdateAt == null ? 'never' : relativeTime(item.lastUpdateAt!)),
    ];
    return Padding(
      padding: EdgeInsets.all(context.space.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: context.space.md,
        children: [
          Wrap(
            spacing: context.space.xs,
            runSpacing: context.space.xs,
            children: [
              StatusPill(item.workStatus),
              FlagPill(item.flag, note: item.flagNote),
            ],
          ),
          if (!item.isActive)
            _Callout(
              icon: Icons.block_rounded,
              color: context.status.notStarted,
              title: 'Disabled',
              body: item.disabledReason.isEmpty ? 'Not counted in progress.' : item.disabledReason,
            ),
          if (item.flag != ItemFlag.none && item.flagNote.isNotEmpty)
            _Callout(
              icon: item.flag.icon,
              color: item.flag.color(context),
              title: item.flag.label,
              body: item.flagNote,
            ),
          DualProgressBar(reported: item.reportedProgress, approved: item.approvedProgress, height: 10),
          ProgressFigures(reported: item.reportedProgress, approved: item.approvedProgress),
          Wrap(
            spacing: context.space.lg,
            runSpacing: context.space.sm,
            children: [
              for (final (label, value) in facts)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: context.text.labelSmall?.copyWith(color: context.colors.onSurfaceVariant)),
                    Text(value, style: context.text.bodyLarge),
                  ],
                ),
            ],
          ),
          if (item.directions.isNotEmpty)
            _Callout(
              icon: Icons.assistant_direction_rounded,
              color: context.colors.primary,
              title: 'Directions',
              body: item.directions,
            ),
          if (item.scope.isNotEmpty) _TextSection(title: 'Scope', body: item.scope),
          if (item.description.isNotEmpty) _TextSection(title: 'Description', body: item.description),
        ],
      ),
    );
  }
}

class _Callout extends StatelessWidget {
  const _Callout({required this.icon, required this.color, required this.title, required this.body});

  final IconData icon;
  final Color color;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(context.space.md),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(context.radii.md),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: context.space.sm,
        children: [
          Icon(icon, color: color),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: context.space.xxs,
              children: [
                Text(title, style: context.text.labelLarge?.copyWith(color: color)),
                Text(body),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TextSection extends StatelessWidget {
  const _TextSection({required this.title, required this.body});

  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: context.space.xs,
      children: [
        Text(title, style: context.text.titleSmall),
        Text(body, style: context.text.bodyMedium),
      ],
    );
  }
}

class _SubItems extends ConsumerWidget {
  const _SubItems({required this.item, required this.role});

  final Item item;
  final ProjectRole role;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final children = ref.watch(itemChildrenProvider(item.id)).asData?.value ?? const <Item>[];
    if (children.isEmpty && !role.canManage) return const SizedBox.shrink();
    final now = DateTime.now();
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: context.space.md),
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(context.space.md, context.space.md, context.space.md, context.space.xs),
              child: Text(
                children.isEmpty ? 'Sub-items' : 'Sub-items (${children.length})',
                style: context.text.titleSmall,
              ),
            ),
            if (children.isEmpty)
              Padding(
                padding: EdgeInsets.symmetric(horizontal: context.space.md),
                child: Text(
                  'None yet. Split this item into parts (wall, print, carpet, lights…) to track each one.',
                  style: context.text.bodySmall?.copyWith(color: context.colors.onSurfaceVariant),
                ),
              ),
            for (final child in children)
              SubItemRow(
                key: ValueKey(child.id),
                item: child,
                now: now,
                onTap: () => context.push('/projects/${item.projectId}/items/${child.id}'),
              ),
            if (role.canManage && item.isActive)
              Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: EdgeInsets.all(context.space.sm),
                  child: TextButton.icon(
                    onPressed: () => context.push('/projects/${item.projectId}/items/new?parent=${item.id}'),
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('Add sub-item'),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ParentLink extends ConsumerWidget {
  const _ParentLink({required this.item});

  final Item item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final parent = ref.watch(itemProvider(item.parentId!)).asData?.value;
    if (parent == null) return const SizedBox.shrink();
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: context.space.md),
      child: Card(
        child: ListTile(
          leading: const Icon(Icons.subdirectory_arrow_right_rounded),
          title: Text(parent.name),
          subtitle: const Text('Part of'),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => context.push('/projects/${item.projectId}/items/${parent.id}'),
        ),
      ),
    );
  }
}

/// Posts saved on this phone for this item that have not reached the server yet.
class _PendingForItem extends ConsumerWidget {
  const _PendingForItem({required this.itemId});

  final String itemId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pending = ref.watch(itemPendingUploadsProvider(itemId)).asData?.value ?? const <PendingUpload>[];
    if (pending.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: EdgeInsets.fromLTRB(context.space.md, context.space.md, context.space.md, 0),
      child: Card(
        color: context.status.submitted.withValues(alpha: 0.08),
        child: Padding(
          padding: EdgeInsets.all(context.space.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: context.space.sm,
            children: [
              Row(
                spacing: context.space.sm,
                children: [
                  Icon(Icons.cloud_upload_outlined, color: context.status.submitted),
                  Text('Waiting to upload (${pending.length})', style: context.text.titleSmall),
                ],
              ),
              for (final p in pending) PendingUploadSummary(upload: p),
            ],
          ),
        ),
      ),
    );
  }
}

/// Compact view of a queued post: thumbnails, remark, state.
class PendingUploadSummary extends StatelessWidget {
  const PendingUploadSummary({super.key, required this.upload});

  final PendingUpload upload;

  @override
  Widget build(BuildContext context) {
    final paths = (jsonDecode(upload.photoPaths) as List).cast<String>();
    final blocked = upload.state == UploadState.blocked.name;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: context.space.xs,
      children: [
        if (paths.isNotEmpty)
          SizedBox(
            height: 64,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: paths.length,
              separatorBuilder: (_, _) => SizedBox(width: context.space.xs),
              itemBuilder: (context, i) => ClipRRect(
                borderRadius: BorderRadius.circular(context.radii.sm),
                child: InkWell(
                  onTap: () => PhotoViewerScreen.open(
                    context,
                    [for (final pth in paths) (url: null, filePath: pth)],
                    index: i,
                    caption: upload.remark,
                  ),
                  child: Image.file(File(paths[i]), width: 64, height: 64, fit: BoxFit.cover, cacheWidth: 192),
                ),
              ),
            ),
          ),
        if (upload.remark.isNotEmpty) Text(upload.remark, maxLines: 2, overflow: TextOverflow.ellipsis),
        Text(
          blocked
              ? 'Not accepted: ${upload.lastError ?? ''}'
              : upload.lastError == null
              ? 'Uploading…'
              : 'Will retry: ${upload.lastError}',
          style: context.text.bodySmall?.copyWith(
            color: blocked ? context.colors.error : context.colors.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

class _FlagSheet extends StatefulWidget {
  const _FlagSheet({required this.current, required this.note});

  final ItemFlag current;
  final String note;

  @override
  State<_FlagSheet> createState() => _FlagSheetState();
}

class _FlagSheetState extends State<_FlagSheet> {
  late ItemFlag _flag = widget.current == ItemFlag.none ? ItemFlag.warning : widget.current;
  late final _note = TextEditingController(text: widget.note);

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          context.space.md,
          0,
          context.space.md,
          context.space.md + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: context.space.md,
          children: [
            Text('Flag item', style: context.text.titleMedium),
            SegmentedButton<ItemFlag>(
              segments: [
                for (final f in [ItemFlag.warning, ItemFlag.danger, ItemFlag.highPriority])
                  ButtonSegment(value: f, label: Text(f.label), icon: Icon(f.icon)),
              ],
              selected: {_flag},
              onSelectionChanged: (s) => setState(() => _flag = s.first),
            ),
            TextField(
              controller: _note,
              maxLength: 255,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Note (optional)'),
            ),
            Row(
              spacing: context.space.sm,
              children: [
                if (widget.current != ItemFlag.none)
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(context, (ItemFlag.none, '')),
                      child: const Text('Clear flag'),
                    ),
                  ),
                Expanded(
                  child: FilledButton(
                    onPressed: () => Navigator.pop(context, (_flag, _note.text.trim())),
                    child: const Text('Save'),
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
