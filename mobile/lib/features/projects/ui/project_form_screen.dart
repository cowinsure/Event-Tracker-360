import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import 'package:sitelog/core/network/api_client.dart';
import 'package:sitelog/core/network/api_exception.dart';
import 'package:sitelog/core/theme/tokens.dart';
import 'package:sitelog/core/ui/common_widgets.dart';
import 'package:sitelog/core/ui/glass.dart';
import 'package:sitelog/features/account/state/account_providers.dart';
import 'package:sitelog/features/projects/data/project.dart';
import 'package:sitelog/features/projects/data/project_repository.dart';
import 'package:sitelog/features/projects/state/project_providers.dart';

const projectStatuses = {
  'draft': 'Draft',
  'active': 'Active',
  'on_hold': 'On hold',
  'completed': 'Completed',
  'cancelled': 'Cancelled',
};

/// New project (projectId null) or edit an existing one.
class ProjectFormScreen extends ConsumerWidget {
  const ProjectFormScreen({super.key, this.projectId});

  final String? projectId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (projectId == null) return const _ProjectForm();
    return switch (ref.watch(projectProvider(projectId!))) {
      AsyncData(value: final p?) => _ProjectForm(project: p),
      AsyncError(:final error) => Scaffold(
        appBar: AppBar(),
        body: AppErrorView(error: error),
      ),
      AsyncData() => Scaffold(
        appBar: AppBar(),
        body: const AppEmptyState(icon: Icons.lock_outline_rounded, title: 'Project not available'),
      ),
      _ => Scaffold(appBar: AppBar(), body: const SkeletonList(count: 4)),
    };
  }
}

class _ProjectForm extends ConsumerStatefulWidget {
  const _ProjectForm({this.project});

  final Project? project;

  @override
  ConsumerState<_ProjectForm> createState() => _ProjectFormState();
}

class _ProjectFormState extends ConsumerState<_ProjectForm> {
  final _form = GlobalKey<FormState>();
  late final Json _raw = widget.project?.raw ?? const {};
  late final _name = TextEditingController(text: widget.project?.name);
  late final _code = TextEditingController(text: widget.project?.code);
  late final _venue = TextEditingController(text: widget.project?.venueName);
  late final _address = TextEditingController(text: widget.project?.venueAddress);
  late final _access = TextEditingController(text: widget.project?.venueAccessNotes);
  late final _description = TextEditingController(text: (_raw['description'] as String?) ?? '');
  late String _status = widget.project?.status ?? 'active';
  late DateTime? _start = widget.project?.startAt;
  late DateTime? _end = widget.project?.endAt;
  bool _busy = false;

  bool get _isNew => widget.project == null;

  @override
  void dispose() {
    for (final c in [_name, _code, _venue, _address, _access, _description]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickDates() async {
    final now = DateTime.now();
    final range = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 2),
      lastDate: DateTime(now.year + 3),
      initialDateRange: _start != null && _end != null && !_end!.isBefore(_start!)
          ? DateTimeRange(start: _start!, end: _end!)
          : null,
    );
    if (range == null) return;
    setState(() {
      _start = range.start;
      _end = DateTime(range.end.year, range.end.month, range.end.day, 23, 59);
    });
  }

  Json _fields() => {
    'name': _name.text.trim(),
    'code': _code.text.trim(),
    'status': _status,
    'venue_name': _venue.text.trim(),
    'venue_address': _address.text.trim(),
    'venue_access_notes': _access.text.trim(),
    'description': _description.text.trim(),
    'start_at': _start?.toUtc().toIso8601String(),
    'end_at': _end?.toUtc().toIso8601String(),
  };

  Future<void> _save() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() => _busy = true);
    final repo = ref.read(projectRepositoryProvider);
    try {
      if (_isNew) {
        final p = await repo.create(_fields());
        ref.invalidate(projectsRefreshProvider);
        if (mounted) context.pushReplacement('/projects/${p.id}');
      } else {
        await repo.update(widget.project!.id, _fields());
        if (mounted) context.pop();
      }
    } on ApiException catch (e) {
      if (mounted) showErrorSnack(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final company = ref.watch(currentMembershipProvider);
    final fmt = DateFormat('EEE d MMM yyyy');
    return Scaffold(
      appBar: GlassAppBar(title: Text(_isNew ? 'New project' : 'Edit project')),
      body: Form(
        key: _form,
        child: ListView(
          padding: EdgeInsets.fromLTRB(context.space.md, context.space.md, context.space.md, context.space.xxl),
          children: [
            if (_isNew && company != null)
              Padding(
                padding: EdgeInsets.only(bottom: context.space.sm),
                child: Text(
                  'In ${company.company.name}. '
                  '${company.role.canManage ? '' : 'You will be its team leader.'}',
                  style: context.text.bodySmall?.copyWith(color: context.colors.onSurfaceVariant),
                ),
              ),
            GlassPanel(
              child: Column(
                spacing: context.space.md,
                children: [
                  TextFormField(
                    controller: _name,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(
                      labelText: 'Project name',
                      hintText: 'e.g. Acme pavilion – Trade fair',
                    ),
                    validator: requiredText,
                  ),
                  Row(
                    spacing: context.space.sm,
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: _code,
                          textCapitalization: TextCapitalization.characters,
                          decoration: const InputDecoration(labelText: 'Code (optional)'),
                        ),
                      ),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: _status,
                          isDense: true,
                          decoration: const InputDecoration(labelText: 'Status'),
                          items: [
                            for (final e in projectStatuses.entries)
                              DropdownMenuItem(value: e.key, child: Text(e.value)),
                          ],
                          onChanged: (v) => setState(() => _status = v ?? _status),
                        ),
                      ),
                    ],
                  ),
                  InkWell(
                    borderRadius: BorderRadius.circular(context.radii.sm),
                    onTap: _pickDates,
                    child: InputDecorator(
                      decoration: InputDecoration(
                        labelText: 'Build dates',
                        suffixIcon: _start == null
                            ? const Icon(Icons.date_range_rounded, size: 20)
                            : IconButton(
                                tooltip: 'Clear dates',
                                icon: const Icon(Icons.close_rounded, size: 20),
                                onPressed: () => setState(() => _start = _end = null),
                              ),
                      ),
                      child: Text(
                        _start == null
                            ? 'Not set'
                            : '${fmt.format(_start!)}  →  ${_end == null ? '…' : fmt.format(_end!)}',
                        style: context.text.bodyMedium,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SectionLabel('Venue'),
            GlassPanel(
              child: Column(
                spacing: context.space.md,
                children: [
                  TextFormField(
                    controller: _venue,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(labelText: 'Venue', hintText: 'e.g. ICCB Hall 4'),
                  ),
                  TextFormField(
                    controller: _address,
                    minLines: 1,
                    maxLines: 3,
                    decoration: const InputDecoration(labelText: 'Address'),
                  ),
                  TextFormField(
                    controller: _access,
                    minLines: 1,
                    maxLines: 4,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(
                      labelText: 'Access notes',
                      hintText: 'Gate, loading bay, entry passes, working hours',
                    ),
                  ),
                ],
              ),
            ),
            const SectionLabel('About'),
            GlassPanel(
              child: TextFormField(
                controller: _description,
                minLines: 3,
                maxLines: 8,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(labelText: 'Description (optional)'),
              ),
            ),
            SizedBox(height: context.space.lg),
            FilledButton(
              onPressed: _busy ? null : _save,
              child: _busy
                  ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2.2))
                  : Text(_isNew ? 'Create project' : 'Save changes'),
            ),
          ],
        ),
      ),
    );
  }
}
