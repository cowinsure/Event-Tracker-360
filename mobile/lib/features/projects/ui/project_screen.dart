import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:sitelog/core/models/common.dart';
import 'package:sitelog/core/theme/tokens.dart';
import 'package:sitelog/core/ui/common_widgets.dart';
import 'package:sitelog/core/ui/formatters.dart';
import 'package:sitelog/core/ui/glass.dart';
import 'package:sitelog/core/ui/status_widgets.dart';
import 'package:sitelog/features/items/ui/item_list_tab.dart';
import 'package:sitelog/features/projects/data/project.dart';
import 'package:sitelog/features/projects/state/project_providers.dart';
import 'package:sitelog/features/projects/ui/project_list_screen.dart';
import 'package:sitelog/features/projects/ui/team_tab.dart';
import 'package:sitelog/features/updates/state/update_providers.dart';
import 'package:sitelog/features/updates/ui/approvals_tab.dart';
import 'package:sitelog/features/updates/ui/timeline.dart';

class ProjectScreen extends ConsumerWidget {
  const ProjectScreen({super.key, required this.projectId});

  final String projectId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final project = ref.watch(projectProvider(projectId));
    return switch (project) {
      AsyncData(value: final p?) => _ProjectTabs(project: p),
      AsyncData() => Scaffold(
        appBar: AppBar(),
        body: const AppEmptyState(
          icon: Icons.lock_outline_rounded,
          title: 'Project not available',
          body: 'It may have been removed, or your access changed. Go back and pull to refresh.',
        ),
      ),
      AsyncError(:final error) => Scaffold(
        appBar: AppBar(),
        body: AppErrorView(error: error),
      ),
      _ => Scaffold(appBar: AppBar(), body: const SkeletonList()),
    };
  }
}

class _ProjectTabs extends ConsumerStatefulWidget {
  const _ProjectTabs({required this.project});

  final Project project;

  @override
  ConsumerState<_ProjectTabs> createState() => _ProjectTabsState();
}

class _ProjectTabsState extends ConsumerState<_ProjectTabs> with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: _tabCount, vsync: this)..addListener(_onTab);

  int get _tabCount => widget.project.myRole.canManage ? 4 : 3;

  void _onTab() => setState(() {});

  @override
  void dispose() {
    _tabs
      ..removeListener(_onTab)
      ..dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final project = widget.project;
    final role = project.myRole;
    final pending = ref.watch(dashboardProvider(project.id)).asData?.value.pendingApprovals ?? 0;
    return Scaffold(
      body: NestedScrollView(
        headerSliverBuilder: (context, inner) => [
          SliverAppBar(
            pinned: true,
            flexibleSpace: const GlassBlur(),
            title: Text(project.name, maxLines: 1, overflow: TextOverflow.ellipsis),
            actions: [
              const UploadsButton(),
              if (role.canManage)
                PopupMenuButton<String>(
                  tooltip: 'Project options',
                  onSelected: (v) {
                    if (v == 'edit') unawaited(context.push('/projects/${project.id}/edit'));
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(
                      value: 'edit',
                      child: ListTile(leading: Icon(Icons.edit_outlined), title: Text('Edit project')),
                    ),
                  ],
                ),
            ],
          ),
          SliverToBoxAdapter(child: DashboardHeader(project: project)),
          SliverPersistentHeader(
            pinned: true,
            delegate: _TabBarDelegate(
              TabBar(
                controller: _tabs,
                isScrollable: true,
                tabs: [
                  const Tab(text: 'Items', height: 40),
                  const Tab(text: 'Timeline', height: 40),
                  if (role.canManage)
                    Tab(
                      height: 40,
                      child: Badge(
                        isLabelVisible: pending > 0,
                        label: Text('$pending'),
                        offset: const Offset(14, -6),
                        child: const Text('Approvals'),
                      ),
                    ),
                  const Tab(text: 'Team', height: 40),
                ],
              ),
            ),
          ),
        ],
        body: TabBarView(
          controller: _tabs,
          children: [
            ItemListTab(projectId: project.id, role: role),
            ProjectTimelineTab(projectId: project.id, role: role),
            if (role.canManage) ApprovalsTab(projectId: project.id),
            TeamTab(projectId: project.id, role: role, companyId: project.raw['tenant'] as String?),
          ],
        ),
      ),
      floatingActionButton: role.canManage && _tabs.index == 0
          ? FloatingActionButton.extended(
              heroTag: null,
              onPressed: () => context.push('/projects/${project.id}/items/new'),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add item'),
            )
          : null,
    );
  }
}

class _TabBarDelegate extends SliverPersistentHeaderDelegate {
  _TabBarDelegate(this.tabBar);

  final TabBar tabBar;

  @override
  double get minExtent => 41;

  @override
  double get maxExtent => 41;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) => GlassBlur(
    borderBottom: true,
    child: Align(alignment: Alignment.centerLeft, child: tabBar),
  );

  @override
  bool shouldRebuild(_TabBarDelegate old) => old.tabBar != tabBar;
}

/// Progress and key counts. Falls back to the cached figures when offline.
class DashboardHeader extends ConsumerWidget {
  const DashboardHeader({super.key, required this.project});

  final Project project;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dash = ref.watch(dashboardProvider(project.id));
    final data = dash.asData?.value;
    final reported = data?.reported ?? project.reportedProgress;
    final approved = data?.approved ?? project.approvedProgress;
    final dates = dateRange(project.startAt, project.endAt);
    final where = [if (project.venueName.isNotEmpty) project.venueName, if (dates.isNotEmpty) dates].join(' · ');
    return Padding(
      padding: EdgeInsets.fromLTRB(context.space.md, context.space.xs, context.space.md, context.space.sm),
      child: GlassPanel(
        padding: EdgeInsets.fromLTRB(context.space.md, context.space.sm + 2, context.space.md, context.space.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: context.space.sm,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              spacing: context.space.md,
              children: [
                _ProgressRing(approved: approved, reported: reported),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: context.space.xxs,
                    children: [
                      Wrap(
                        spacing: context.space.xs,
                        runSpacing: context.space.xs,
                        children: [
                          Pill(label: project.statusLabel, color: projectStatusColor(context, project.status)),
                          Pill(label: project.myRole.label, color: context.colors.onSurfaceVariant),
                        ],
                      ),
                      Text(
                        reported > approved
                            ? '${percent(approved)} approved · ${percent(reported)} reported'
                            : '${percent(approved)} approved',
                        style: context.text.labelMedium,
                      ),
                      if (where.isNotEmpty)
                        Text(
                          where,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.text.bodySmall?.copyWith(color: context.colors.onSurfaceVariant),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            if (data != null)
              Wrap(
                spacing: context.space.xs,
                runSpacing: context.space.xs,
                children: [
                  _Stat(
                    icon: Icons.inventory_2_outlined,
                    label: '${data.byStatus[WorkStatus.completed] ?? 0}/${data.masterTotal} done',
                  ),
                  if (data.subTotal > 0)
                    _Stat(icon: Icons.account_tree_outlined, label: '${data.subCompleted}/${data.subTotal} sub-items'),
                  if (data.pendingApprovals > 0)
                    _Stat(
                      icon: Icons.hourglass_top_rounded,
                      label: '${data.pendingApprovals} to approve',
                      color: context.status.submitted,
                    ),
                  if (data.flaggedTotal > 0)
                    _Stat(
                      icon: Icons.flag_rounded,
                      label: '${data.flaggedTotal} flagged',
                      color: context.status.danger,
                    ),
                  if ((data.staleMasterItems ?? 0) > 0)
                    _Stat(
                      icon: Icons.schedule_rounded,
                      label: '${data.staleMasterItems} quiet 2h+',
                      color: context.status.warning,
                    ),
                ],
              )
            else if (dash.hasError)
              Text(
                'Offline: figures from last sync',
                style: context.text.bodySmall?.copyWith(color: context.colors.onSurfaceVariant),
              ),
            if (project.venueAccessNotes.isNotEmpty)
              Text(
                project.venueAccessNotes,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: context.text.bodySmall?.copyWith(color: context.colors.onSurfaceVariant),
              ),
          ],
        ),
      ),
    );
  }
}

/// Approved progress as a ring, with the reported share as a lighter arc behind it.
class _ProgressRing extends StatelessWidget {
  const _ProgressRing({required this.approved, required this.reported});

  final double approved;
  final double reported;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Progress ${percent(approved)} approved, ${percent(reported)} reported',
      child: SizedBox.square(
        dimension: 56,
        child: Stack(
          fit: StackFit.expand,
          children: [
            CircularProgressIndicator(
              value: (reported / 100).clamp(0, 1),
              strokeWidth: 5,
              strokeCap: StrokeCap.round,
              color: context.status.submitted.withValues(alpha: 0.45),
              backgroundColor: context.colors.onSurface.withValues(alpha: 0.08),
            ),
            CircularProgressIndicator(
              value: (approved / 100).clamp(0, 1),
              strokeWidth: 5,
              strokeCap: StrokeCap.round,
              color: context.status.completed,
            ),
            Center(
              child: Text(
                percent(approved),
                style: context.text.labelLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.icon, required this.label, this.color});

  final IconData icon;
  final String label;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = color ?? context.colors.onSurfaceVariant;
    return Pill(label: label, color: c, icon: icon);
  }
}

class ProjectTimelineTab extends ConsumerWidget {
  const ProjectTimelineTab({super.key, required this.projectId, required this.role});

  final String projectId;
  final ProjectRole role;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final source = (id: projectId, isItem: false);
    return RefreshIndicator(
      onRefresh: () => ref.read(timelineProvider(source).notifier).refresh(),
      child: CustomScrollView(
        key: const PageStorageKey('project-timeline'),
        slivers: [
          TimelineSliver(source: source, role: role, showItemNames: true),
          SliverToBoxAdapter(child: SizedBox(height: context.space.xxl)),
        ],
      ),
    );
  }
}
