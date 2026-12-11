import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:sitelog/app/home_shell.dart';
import 'package:sitelog/core/network/api_exception.dart';
import 'package:sitelog/core/theme/tokens.dart';
import 'package:sitelog/core/ui/common_widgets.dart';
import 'package:sitelog/core/ui/formatters.dart';
import 'package:sitelog/core/ui/glass.dart';
import 'package:sitelog/core/ui/status_widgets.dart';
import 'package:sitelog/features/account/state/account_providers.dart';
import 'package:sitelog/features/projects/data/project.dart';
import 'package:sitelog/features/projects/state/project_providers.dart';
import 'package:sitelog/features/updates/data/upload_queue.dart';

enum _ProjectFilter { live, all, done }

class ProjectListScreen extends ConsumerStatefulWidget {
  const ProjectListScreen({super.key});

  @override
  ConsumerState<ProjectListScreen> createState() => _ProjectListScreenState();
}

class _ProjectListScreenState extends ConsumerState<ProjectListScreen> {
  _ProjectFilter _filter = _ProjectFilter.live;
  String _query = '';

  Future<void> _onRefresh() async {
    try {
      ref
        ..invalidate(projectsRefreshProvider)
        ..invalidate(meProvider);
      await ref.read(projectsRefreshProvider.future);
    } on ApiException catch (e) {
      if (mounted) showErrorSnack(context, e);
    }
  }

  List<Project> _visible(List<Project> all) {
    final q = _query.trim().toLowerCase();
    return [
      for (final p in all)
        if (switch (_filter) {
              _ProjectFilter.live => p.status == 'active' || p.status == 'draft' || p.status == 'on_hold',
              _ProjectFilter.done => p.status == 'completed' || p.status == 'cancelled',
              _ProjectFilter.all => true,
            } &&
            (q.isEmpty ||
                p.name.toLowerCase().contains(q) ||
                p.code.toLowerCase().contains(q) ||
                p.venueName.toLowerCase().contains(q) ||
                (p.clientName ?? '').toLowerCase().contains(q)))
          p,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final projects = ref.watch(projectsProvider);
    final refresh = ref.watch(projectsRefreshProvider);
    final me = ref.watch(meProvider).asData?.value;
    final company = ref.watch(currentMembershipProvider);
    final cached = projects.asData?.value ?? const <Project>[];
    final visible = _visible(cached);
    final canCreate = me?.isStaff ?? false;

    final Widget content;
    if (cached.isEmpty && (refresh.isLoading || projects.isLoading)) {
      content = const SliverFillRemaining(child: SkeletonList(itemHeight: 96));
    } else if (cached.isEmpty && refresh.hasError) {
      content = SliverFillRemaining(
        hasScrollBody: false,
        child: AppErrorView(error: refresh.error!, onRetry: () => ref.invalidate(projectsRefreshProvider)),
      );
    } else if (cached.isEmpty) {
      content = SliverFillRemaining(
        hasScrollBody: false,
        child: AppEmptyState(
          icon: Icons.event_note_rounded,
          title: 'No projects yet',
          body: canCreate
              ? 'Start your first project, or ask a team leader to add you to one.'
              : 'When a team leader adds you to a project it will show up here.',
          actionLabel: canCreate ? 'New project' : null,
          onAction: () => context.push('/projects/new'),
        ),
      );
    } else if (visible.isEmpty) {
      content = const SliverFillRemaining(
        hasScrollBody: false,
        child: AppEmptyState(icon: Icons.search_off_rounded, title: 'No projects match'),
      );
    } else {
      content = SliverPadding(
        padding: EdgeInsets.fromLTRB(context.space.md, 0, context.space.md, navBarClearance(context) + 56),
        sliver: SliverList.separated(
          itemCount: visible.length,
          separatorBuilder: (_, _) => SizedBox(height: context.space.sm),
          itemBuilder: (context, i) => ProjectCard(
            key: ValueKey(visible[i].id),
            project: visible[i],
            onTap: () => context.push('/projects/${visible[i].id}'),
          ),
        ),
      );
    }

    return Scaffold(
      body: RefreshIndicator(
        onRefresh: _onRefresh,
        edgeOffset: MediaQuery.paddingOf(context).top + 52,
        child: CustomScrollView(
          slivers: [
            SliverAppBar(
              pinned: true,
              flexibleSpace: const GlassBlur(borderBottom: true),
              title: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Projects'),
                  if (company != null)
                    Text(
                      company.company.name,
                      style: context.text.labelSmall?.copyWith(color: context.colors.onSurfaceVariant),
                    ),
                ],
              ),
              actions: const [UploadsButton(), SizedBox(width: 4)],
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(context.space.md, context.space.md, context.space.md, context.space.sm),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: context.space.sm,
                  children: [
                    if (cached.isNotEmpty) _Overview(projects: cached),
                    TextField(
                      onChanged: (v) => setState(() => _query = v),
                      decoration: const InputDecoration(
                        hintText: 'Search name, code, venue, client',
                        prefixIcon: Icon(Icons.search_rounded, size: 20),
                      ),
                    ),
                    Row(
                      children: [
                        SegmentedButton<_ProjectFilter>(
                          showSelectedIcon: false,
                          segments: const [
                            ButtonSegment(value: _ProjectFilter.live, label: Text('Live')),
                            ButtonSegment(value: _ProjectFilter.done, label: Text('Finished')),
                            ButtonSegment(value: _ProjectFilter.all, label: Text('All')),
                          ],
                          selected: {_filter},
                          onSelectionChanged: (s) => setState(() => _filter = s.first),
                        ),
                        const Spacer(),
                        if (refresh.hasError && cached.isNotEmpty)
                          Tooltip(
                            message: 'Offline: showing saved data. Pull down to retry.',
                            child: Icon(Icons.cloud_off_rounded, size: 18, color: context.colors.onSurfaceVariant),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            content,
          ],
        ),
      ),
      floatingActionButton: canCreate && cached.isNotEmpty
          ? Padding(
              padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
              child: FloatingActionButton.extended(
                heroTag: null,
                onPressed: () => context.push('/projects/new'),
                icon: const Icon(Icons.add_rounded),
                label: const Text('New project'),
              ),
            )
          : null,
    );
  }
}

/// Three small figures across the top: live projects, average progress, needing approval.
class _Overview extends StatelessWidget {
  const _Overview({required this.projects});

  final List<Project> projects;

  @override
  Widget build(BuildContext context) {
    final live = projects.where((p) => p.status == 'active').toList();
    final avg = live.isEmpty ? 0.0 : live.map((p) => p.approvedProgress).reduce((a, b) => a + b) / live.length;
    final behind = live.where((p) => p.reportedProgress > p.approvedProgress).length;
    return Row(
      spacing: context.space.sm,
      children: [
        Expanded(
          child: _Figure(value: '${live.length}', label: 'Active', icon: Icons.bolt_rounded),
        ),
        Expanded(
          child: _Figure(value: percent(avg), label: 'Avg approved', icon: Icons.trending_up_rounded),
        ),
        Expanded(
          child: _Figure(
            value: '$behind',
            label: 'To review',
            icon: Icons.hourglass_top_rounded,
            color: behind > 0 ? context.status.submitted : null,
          ),
        ),
      ],
    );
  }
}

class _Figure extends StatelessWidget {
  const _Figure({required this.value, required this.label, required this.icon, this.color});

  final String value;
  final String label;
  final IconData icon;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = color ?? context.colors.primary;
    return GlassPanel(
      padding: EdgeInsets.symmetric(horizontal: context.space.md, vertical: context.space.sm + 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: c),
          SizedBox(height: context.space.xs),
          Text(value, style: context.text.titleLarge?.copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
          Text(label, style: context.text.labelSmall?.copyWith(color: context.colors.onSurfaceVariant)),
        ],
      ),
    );
  }
}

class ProjectCard extends StatelessWidget {
  const ProjectCard({super.key, required this.project, required this.onTap});

  final Project project;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final dates = dateRange(project.startAt, project.endAt);
    final subtitle = [
      if (project.clientName != null) project.clientName!,
      if (project.venueName.isNotEmpty) project.venueName,
      if (dates.isNotEmpty) dates,
    ].join(' · ');
    final color = projectStatusColor(context, project.status);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.fromLTRB(context.space.md, context.space.sm + 2, context.space.md, context.space.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: context.space.xs + 2,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: context.space.sm,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          project.name,
                          style: context.text.titleMedium,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        if (subtitle.isNotEmpty)
                          Text(
                            subtitle,
                            style: context.text.bodySmall?.copyWith(color: context.colors.onSurfaceVariant),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                      ],
                    ),
                  ),
                  Text(
                    percent(project.approvedProgress),
                    style: context.text.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
              DualProgressBar(reported: project.reportedProgress, approved: project.approvedProgress, height: 5),
              Row(
                spacing: context.space.xs,
                children: [
                  Expanded(
                    child: Wrap(
                      spacing: context.space.xs,
                      runSpacing: context.space.xs,
                      children: [
                        Pill(label: project.statusLabel, color: color),
                        Pill(label: project.myRole.label, color: context.colors.onSurfaceVariant),
                      ],
                    ),
                  ),
                  if (project.reportedProgress > project.approvedProgress)
                    Text(
                      '${percent(project.reportedProgress)} reported',
                      style: context.text.labelSmall?.copyWith(color: context.status.submitted),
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

Color projectStatusColor(BuildContext context, String status) => switch (status) {
  'active' => context.status.inProgress,
  'completed' => context.status.completed,
  'on_hold' => context.status.warning,
  'cancelled' => context.status.danger,
  _ => context.status.notStarted,
};

/// App bar button showing how many posts are waiting to upload.
class UploadsButton extends ConsumerWidget {
  const UploadsButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pending = ref.watch(pendingUploadsProvider).asData?.value ?? const [];
    final blocked = pending.where((u) => u.state == UploadState.blocked.name).length;
    return IconButton(
      tooltip: pending.isEmpty ? 'Uploads: all sent' : '${pending.length} waiting to upload',
      onPressed: () => context.push('/uploads'),
      icon: Badge(
        isLabelVisible: pending.isNotEmpty,
        backgroundColor: blocked > 0 ? context.colors.error : context.status.submitted,
        label: Text('${pending.length}'),
        child: Icon(pending.isEmpty ? Icons.cloud_done_outlined : Icons.cloud_upload_outlined),
      ),
    );
  }
}
