import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:sitelog/core/models/common.dart';
import 'package:sitelog/core/theme/tokens.dart';
import 'package:sitelog/core/ui/common_widgets.dart';
import 'package:sitelog/core/ui/formatters.dart';
import 'package:sitelog/core/ui/status_widgets.dart';
import 'package:sitelog/features/items/data/item.dart';
import 'package:sitelog/features/items/state/item_providers.dart';

/// Applies the chosen filter and search to the item tree.
List<ItemNode> filterItemTree(List<ItemNode> nodes, ItemListFilter f, DateTime now) {
  final q = f.query.trim().toLowerCase();
  bool matchesText(Item i) => q.isEmpty || i.name.toLowerCase().contains(q) || i.placement.toLowerCase().contains(q);
  bool needsAttention(Item i) => i.flag != ItemFlag.none || i.isStale(now) || i.workStatus == WorkStatus.submitted;

  final out = <ItemNode>[];
  for (final node in nodes) {
    if (!f.showDisabled && !node.item.isActive) continue;
    final children = f.showDisabled ? node.children : node.children.where((c) => c.isActive).toList();
    final all = [node.item, ...children];
    final keep = switch (f.filter) {
      ItemFilter.all => true,
      ItemFilter.attention => all.any(needsAttention),
      ItemFilter.open => node.item.workStatus == WorkStatus.notStarted || node.item.workStatus == WorkStatus.inProgress,
      ItemFilter.awaiting => all.any((i) => i.workStatus == WorkStatus.submitted),
      ItemFilter.done => node.item.workStatus == WorkStatus.completed,
    };
    if (keep && all.any(matchesText)) out.add(ItemNode(node.item, children));
  }
  return out;
}

class ItemListTab extends ConsumerStatefulWidget {
  const ItemListTab({super.key, required this.projectId, required this.role});

  final String projectId;
  final ProjectRole role;

  @override
  ConsumerState<ItemListTab> createState() => _ItemListTabState();
}

class _ItemListTabState extends ConsumerState<ItemListTab> {
  ItemListFilter _filter = const ItemListFilter();
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    try {
      ref.invalidate(itemSyncProvider(widget.projectId));
      await ref.read(itemSyncProvider(widget.projectId).future);
    } catch (e) {
      if (mounted) showErrorSnack(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tree = ref.watch(itemTreeProvider(widget.projectId));
    final sync = ref.watch(itemSyncProvider(widget.projectId));
    final nodes = tree.asData?.value ?? const <ItemNode>[];
    final now = DateTime.now();

    final Widget content;
    if (nodes.isEmpty && sync.isLoading) {
      content = const SliverFillRemaining(child: SkeletonList());
    } else if (nodes.isEmpty && sync.hasError) {
      content = SliverFillRemaining(
        hasScrollBody: false,
        child: AppErrorView(error: sync.error!, onRetry: () => ref.invalidate(itemSyncProvider(widget.projectId))),
      );
    } else if (nodes.isEmpty) {
      content = SliverFillRemaining(
        hasScrollBody: false,
        child: AppEmptyState(
          icon: Icons.inventory_2_outlined,
          title: 'No items yet',
          body: widget.role.canManage
              ? 'Add the stage, booths, branding and other parts of this build.'
              : 'The team leader has not added items to this project yet.',
          actionLabel: widget.role.canManage ? 'Add item' : null,
          onAction: () => context.push('/projects/${widget.projectId}/items/new'),
        ),
      );
    } else {
      final visible = filterItemTree(nodes, _filter, now);
      content = visible.isEmpty
          ? const SliverFillRemaining(
              hasScrollBody: false,
              child: AppEmptyState(icon: Icons.search_off_rounded, title: 'Nothing matches this filter'),
            )
          : SliverPadding(
              padding: EdgeInsets.fromLTRB(context.space.md, 0, context.space.md, 96),
              sliver: SliverList.separated(
                itemCount: visible.length,
                separatorBuilder: (_, _) => SizedBox(height: context.space.sm),
                itemBuilder: (context, i) => ItemCard(
                  key: ValueKey(visible[i].item.id),
                  node: visible[i],
                  now: now,
                  onOpen: (item) => context.push('/projects/${widget.projectId}/items/${item.id}'),
                ),
              ),
            );
    }

    return RefreshIndicator(
      onRefresh: _refresh,
      child: CustomScrollView(
        key: const PageStorageKey('items'),
        slivers: [
          SliverToBoxAdapter(
            child: _FilterBar(
              filter: _filter,
              search: _search,
              offline: sync.hasError && nodes.isNotEmpty,
              onChanged: (f) => setState(() => _filter = f),
            ),
          ),
          content,
        ],
      ),
    );
  }
}

class _FilterBar extends StatelessWidget {
  const _FilterBar({required this.filter, required this.search, required this.offline, required this.onChanged});

  final ItemListFilter filter;
  final TextEditingController search;
  final bool offline;
  final ValueChanged<ItemListFilter> onChanged;

  static const _labels = {
    ItemFilter.all: 'All',
    ItemFilter.attention: 'Needs attention',
    ItemFilter.open: 'Open',
    ItemFilter.awaiting: 'Awaiting approval',
    ItemFilter.done: 'Done',
  };

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(context.space.md, context.space.sm, context.space.md, context.space.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: context.space.sm,
        children: [
          TextField(
            controller: search,
            onChanged: (v) => onChanged(filter.copyWith(query: v)),
            decoration: InputDecoration(
              hintText: 'Search items or placement',
              prefixIcon: const Icon(Icons.search_rounded),
              isDense: true,
              suffixIcon: search.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Clear search',
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () {
                        search.clear();
                        onChanged(filter.copyWith(query: ''));
                      },
                    ),
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              spacing: context.space.sm,
              children: [
                for (final entry in _labels.entries)
                  ChoiceChip(
                    label: Text(entry.value),
                    selected: filter.filter == entry.key,
                    onSelected: (_) => onChanged(filter.copyWith(filter: entry.key)),
                  ),
                FilterChip(
                  label: const Text('Show disabled'),
                  selected: filter.showDisabled,
                  onSelected: (v) => onChanged(filter.copyWith(showDisabled: v)),
                ),
              ],
            ),
          ),
          if (offline)
            Row(
              spacing: context.space.xs,
              children: [
                Icon(Icons.cloud_off_rounded, size: 16, color: context.colors.onSurfaceVariant),
                Text(
                  'Offline: showing saved items',
                  style: context.text.bodySmall?.copyWith(color: context.colors.onSurfaceVariant),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

/// A master item with its sub-items folded underneath.
class ItemCard extends StatefulWidget {
  const ItemCard({super.key, required this.node, required this.now, required this.onOpen});

  final ItemNode node;
  final DateTime now;
  final ValueChanged<Item> onOpen;

  @override
  State<ItemCard> createState() => _ItemCardState();
}

class _ItemCardState extends State<ItemCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final item = widget.node.item;
    final children = widget.node.children;
    final doneKids = children.where((c) => c.workStatus == WorkStatus.completed).length;
    return Opacity(
      opacity: item.isActive ? 1 : 0.55,
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            InkWell(
              onTap: () => widget.onOpen(item),
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  context.space.md,
                  context.space.sm + 2,
                  context.space.md,
                  context.space.md,
                ),
                child: _ItemSummary(item: item, now: widget.now, showProgress: true),
              ),
            ),
            if (children.isNotEmpty) ...[
              const Divider(height: 1),
              InkWell(
                onTap: () => setState(() => _expanded = !_expanded),
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: context.space.md, vertical: context.space.sm),
                  child: Row(
                    children: [
                      Icon(Icons.account_tree_outlined, size: 16, color: context.colors.onSurfaceVariant),
                      SizedBox(width: context.space.sm),
                      Expanded(
                        child: Text(
                          '${children.length} sub-items · $doneKids done',
                          style: context.text.labelMedium?.copyWith(color: context.colors.onSurfaceVariant),
                        ),
                      ),
                      AnimatedRotation(
                        turns: _expanded ? 0.5 : 0,
                        duration: context.motion.short,
                        child: const Icon(Icons.expand_more_rounded),
                      ),
                    ],
                  ),
                ),
              ),
              AnimatedSize(
                duration: context.motion.medium,
                curve: context.motion.standard,
                alignment: Alignment.topCenter,
                child: _expanded
                    ? Column(
                        children: [
                          for (final child in children)
                            SubItemRow(
                              key: ValueKey(child.id),
                              item: child,
                              now: widget.now,
                              onTap: () => widget.onOpen(child),
                            ),
                        ],
                      )
                    : const SizedBox(width: double.infinity),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ItemSummary extends StatelessWidget {
  const _ItemSummary({required this.item, required this.now, required this.showProgress});

  final Item item;
  final DateTime now;
  final bool showProgress;

  @override
  Widget build(BuildContext context) {
    final meta = [
      if (item.placement.isNotEmpty) item.placement,
      quantity(item.quantity, item.unit),
      if (item.lastUpdateAt != null) 'updated ${relativeTime(item.lastUpdateAt!, now: now)}',
    ].join(' · ');
    final pct = context.text.labelMedium?.copyWith(
      fontFeatures: const [FontFeature.tabularFigures()],
      color: context.colors.onSurfaceVariant,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: context.space.xs + 2,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: context.space.sm,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Icon(item.workStatus.icon, size: 18, color: item.workStatus.color(context)),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(item.name, style: context.text.titleMedium, maxLines: 2, overflow: TextOverflow.ellipsis),
                  Text(
                    meta,
                    style: context.text.bodySmall?.copyWith(color: context.colors.onSurfaceVariant),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            if (showProgress)
              Text(
                item.reportedProgress > item.approvedProgress
                    ? '${percent(item.approvedProgress)} · ${percent(item.reportedProgress)}'
                    : percent(item.approvedProgress),
                style: pct?.copyWith(fontWeight: FontWeight.w700, color: context.colors.onSurface),
              ),
          ],
        ),
        Wrap(
          spacing: context.space.xs,
          runSpacing: context.space.xs,
          children: [
            StatusPill(item.workStatus),
            FlagPill(item.flag, note: item.flagNote),
            if (item.isStale(now))
              Pill(label: 'No update 2h+', color: context.status.warning, icon: Icons.schedule_rounded),
            if (!item.isActive) Pill(label: 'Disabled', color: context.status.notStarted, icon: Icons.block_rounded),
          ],
        ),
        if (showProgress) DualProgressBar(reported: item.reportedProgress, approved: item.approvedProgress, height: 5),
      ],
    );
  }
}

class SubItemRow extends StatelessWidget {
  const SubItemRow({super.key, required this.item, required this.now, required this.onTap});

  final Item item;
  final DateTime now;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: item.isActive ? 1 : 0.55,
      child: ListTile(
        onTap: onTap,
        visualDensity: const VisualDensity(vertical: -3),
        contentPadding: EdgeInsets.only(left: context.space.lg, right: context.space.sm),
        leading: Icon(item.workStatus.icon, size: 18, color: item.workStatus.color(context)),
        title: Text(item.name),
        subtitle: Text(
          [item.workStatus.label, if (!item.isActive) 'disabled', if (item.isStale(now)) 'no update 2h+'].join(' · '),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (item.flag != ItemFlag.none)
              Tooltip(
                message: item.flag.label,
                child: Icon(item.flag.icon, color: item.flag.color(context), size: 20),
              ),
            const Icon(Icons.chevron_right_rounded),
          ],
        ),
      ),
    );
  }
}
