import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sitelog/core/models/common.dart';
import 'package:sitelog/core/network/api_exception.dart';
import 'package:sitelog/core/theme/tokens.dart';
import 'package:sitelog/core/ui/common_widgets.dart';
import 'package:sitelog/core/ui/glass.dart';
import 'package:sitelog/core/ui/status_widgets.dart';
import 'package:sitelog/features/projects/data/team.dart';
import 'package:url_launcher/url_launcher.dart';

/// Who is on the project, and the contact card (tap to call / WhatsApp).
class TeamTab extends ConsumerWidget {
  const TeamTab({super.key, required this.projectId, required this.role, this.companyId});

  final String projectId;

  /// The project's company: contacts come from its directory.
  final String? companyId;
  final ProjectRole role;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final members = ref.watch(projectMembersProvider(projectId));
    final contacts = ref.watch(projectContactsProvider(projectId));
    final manage = role.canManage;

    return RefreshIndicator(
      onRefresh: () async {
        ref
          ..invalidate(projectMembersProvider(projectId))
          ..invalidate(projectContactsProvider(projectId));
        await Future.wait([
          ref.read(projectMembersProvider(projectId).future).catchError((_) => const <ProjectMember>[]),
          ref.read(projectContactsProvider(projectId).future).catchError((_) => const <ProjectContact>[]),
        ]);
      },
      child: ListView(
        key: const PageStorageKey('team'),
        padding: EdgeInsets.fromLTRB(context.space.md, context.space.xs, context.space.md, 96),
        children: [
          SectionLabel(
            'Contact card',
            trailing: manage
                ? _SmallAction(
                    icon: Icons.add_rounded,
                    label: 'Add',
                    onTap: () => showModalBottomSheet<void>(
                      context: context,
                      isScrollControlled: true,
                      builder: (_) => _AddContactSheet(projectId: projectId, companyId: companyId),
                    ),
                  )
                : null,
          ),
          switch (contacts) {
            AsyncData(:final value) when value.isEmpty => _Hint(
              manage
                  ? 'Add the numbers people need on site: site lead, client contact, organizer, vendors.'
                  : 'No contacts on this project yet.',
            ),
            AsyncData(:final value) => Card(
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  for (final (i, c) in value.indexed) ...[
                    if (i > 0) const Divider(indent: 56),
                    _ContactTile(
                      contact: c,
                      showVisibility: role.isInternal,
                      onRemove: manage ? () => _removeContact(context, ref, c) : null,
                    ),
                  ],
                ],
              ),
            ),
            AsyncError(:final error) => AppErrorView(
              error: error,
              compact: true,
              onRetry: () => ref.invalidate(projectContactsProvider(projectId)),
            ),
            _ => const SkeletonBox(height: 120),
          },
          SectionLabel(
            'People on this project',
            trailing: manage
                ? _SmallAction(
                    icon: Icons.person_add_alt_1_rounded,
                    label: 'Add',
                    onTap: () => showModalBottomSheet<void>(
                      context: context,
                      isScrollControlled: true,
                      builder: (_) => _AddMemberSheet(projectId: projectId),
                    ),
                  )
                : null,
          ),
          switch (members) {
            AsyncData(:final value) when value.isEmpty => const _Hint('Nobody has been added yet.'),
            AsyncData(:final value) => Card(
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  for (final (i, m) in value.indexed) ...[
                    if (i > 0) const Divider(indent: 56),
                    _MemberTile(member: m, onTap: manage ? () => _memberActions(context, ref, m) : null),
                  ],
                ],
              ),
            ),
            AsyncError(:final error) => AppErrorView(
              error: error,
              compact: true,
              onRetry: () => ref.invalidate(projectMembersProvider(projectId)),
            ),
            _ => const SkeletonBox(height: 160),
          },
          if (manage)
            Padding(
              padding: EdgeInsets.only(top: context.space.sm),
              child: Text(
                'Team leaders and field agents must be staff of the company; they are added to it automatically. '
                'Clients and organizers only see shared updates.',
                style: context.text.bodySmall?.copyWith(color: context.colors.onSurfaceVariant),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _removeContact(BuildContext context, WidgetRef ref, ProjectContact c) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove from contact card?'),
        content: Text('${c.person.fullName} stays in the company directory.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Remove')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await ref.read(teamRepositoryProvider).removeContact(projectId, c.id);
      ref.invalidate(projectContactsProvider(projectId));
    } on ApiException catch (e) {
      if (context.mounted) showErrorSnack(context, e);
    }
  }

  Future<void> _memberActions(BuildContext context, WidgetRef ref, ProjectMember m) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(m.user.fullName, style: context.text.titleMedium),
              subtitle: Text([m.role.label, m.user.phone ?? ''].where((s) => s.isNotEmpty).join(' · ')),
            ),
            const Divider(),
            if (m.user.phone != null)
              ListTile(
                leading: const Icon(Icons.call_outlined),
                title: const Text('Call'),
                onTap: () => Navigator.pop(context, 'call'),
              ),
            if (m.isActive)
              ListTile(
                leading: const Icon(Icons.swap_horiz_rounded),
                title: const Text('Change role'),
                onTap: () => Navigator.pop(context, 'role'),
              ),
            if (m.isActive)
              ListTile(
                leading: Icon(Icons.person_remove_outlined, color: context.colors.error),
                title: Text('Remove from project', style: TextStyle(color: context.colors.error)),
                onTap: () => Navigator.pop(context, 'disable'),
              )
            else
              ListTile(
                leading: const Icon(Icons.restore_rounded),
                title: const Text('Give access again'),
                onTap: () => Navigator.pop(context, 'enable'),
              ),
          ],
        ),
      ),
    );
    if (!context.mounted || action == null) return;
    final repo = ref.read(teamRepositoryProvider);
    try {
      switch (action) {
        case 'call':
          await launchUrl(Uri(scheme: 'tel', path: m.user.phone));
          return;
        case 'role':
          await showModalBottomSheet<void>(
            context: context,
            isScrollControlled: true,
            builder: (_) => _AddMemberSheet(projectId: projectId, existing: m),
          );
          return;
        case 'disable':
          final reason = await promptForText(
            context,
            title: 'Remove ${m.user.fullName}?',
            message: 'They lose access to this project. Their posts stay on the timeline.',
            label: 'Reason',
            confirm: 'Remove',
            destructive: true,
          );
          if (reason == null) return;
          await repo.setMemberActive(projectId, m.id, active: false, reason: reason);
        case 'enable':
          await repo.setMemberActive(projectId, m.id, active: true);
      }
      ref.invalidate(projectMembersProvider(projectId));
    } on ApiException catch (e) {
      if (context.mounted) showErrorSnack(context, e);
    }
  }
}

class _SmallAction extends StatelessWidget {
  const _SmallAction({required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return TextButton.icon(
      style: TextButton.styleFrom(
        minimumSize: const Size(0, 30),
        padding: const EdgeInsets.symmetric(horizontal: 8),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        textStyle: context.text.labelMedium,
      ),
      onPressed: onTap,
      icon: Icon(icon, size: 16),
      label: Text(label),
    );
  }
}

class _Hint extends StatelessWidget {
  const _Hint(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => GlassPanel(
    child: Text(text, style: context.text.bodySmall?.copyWith(color: context.colors.onSurfaceVariant)),
  );
}

class _MemberTile extends StatelessWidget {
  const _MemberTile({required this.member, this.onTap});

  final ProjectMember member;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final color = switch (member.role) {
      MemberRole.teamLeader => context.colors.primary,
      MemberRole.fieldAgent => context.status.inProgress,
      MemberRole.client => context.status.highPriority,
      MemberRole.organizer => context.status.completed,
    };
    return Opacity(
      opacity: member.isActive ? 1 : 0.55,
      child: ListTile(
        onTap: onTap,
        leading: UserAvatar(member.user, radius: 16),
        title: Text(member.user.fullName),
        subtitle: Text(
          member.isActive
              ? (member.user.phone ?? '')
              : 'Removed${member.disabledReason.isEmpty ? '' : ': ${member.disabledReason}'}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: Pill(label: member.role.label, color: color),
      ),
    );
  }
}

class _ContactTile extends StatelessWidget {
  const _ContactTile({required this.contact, required this.showVisibility, this.onRemove});

  final ProjectContact contact;
  final bool showVisibility;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final p = contact.person;
    final whatsapp = (p.whatsapp.isNotEmpty ? p.whatsapp : p.phone).replaceAll(RegExp(r'[^0-9]'), '');
    return ListTile(
      leading: UserAvatar(p.mini, radius: 16),
      title: Row(
        spacing: 6,
        children: [
          Flexible(child: Text(p.fullName, overflow: TextOverflow.ellipsis)),
          if (contact.isPrimary) Icon(Icons.star_rounded, size: 14, color: context.status.submitted),
          if (showVisibility && !contact.visibleToClient)
            Icon(Icons.visibility_off_outlined, size: 14, color: context.colors.onSurfaceVariant),
        ],
      ),
      subtitle: Text(
        [
          contact.side.label,
          if (contact.roleLabel.isNotEmpty) contact.roleLabel,
          p.phone,
        ].where((s) => s.isNotEmpty).join(' · '),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      onLongPress: onRemove,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (p.phone.isNotEmpty)
            IconButton(
              tooltip: 'Call ${p.fullName}',
              icon: const Icon(Icons.call_outlined, size: 20),
              onPressed: () => unawaited(launchUrl(Uri(scheme: 'tel', path: p.phone))),
            ),
          if (whatsapp.isNotEmpty)
            IconButton(
              tooltip: 'WhatsApp ${p.fullName}',
              icon: const Icon(Icons.chat_outlined, size: 20),
              onPressed: () =>
                  unawaited(launchUrl(Uri.parse('https://wa.me/$whatsapp'), mode: LaunchMode.externalApplication)),
            ),
          if (onRemove != null)
            IconButton(
              tooltip: 'Remove from card',
              icon: const Icon(Icons.close_rounded, size: 18),
              onPressed: onRemove,
            ),
        ],
      ),
    );
  }
}

/// Add someone by phone, or change an existing member's role.
class _AddMemberSheet extends ConsumerStatefulWidget {
  const _AddMemberSheet({required this.projectId, this.existing});

  final String projectId;
  final ProjectMember? existing;

  @override
  ConsumerState<_AddMemberSheet> createState() => _AddMemberSheetState();
}

class _AddMemberSheetState extends ConsumerState<_AddMemberSheet> {
  final _form = GlobalKey<FormState>();
  late final _phone = TextEditingController(text: widget.existing?.user.phone);
  late final _name = TextEditingController(text: widget.existing?.user.fullName);
  final _password = TextEditingController();
  late MemberRole _role = widget.existing?.role ?? MemberRole.fieldAgent;
  bool _busy = false;

  @override
  void dispose() {
    _phone.dispose();
    _name.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      await ref
          .read(teamRepositoryProvider)
          .addMember(widget.projectId, phone: _phone.text, fullName: _name.text, role: _role, password: _password.text);
      ref.invalidate(projectMembersProvider(widget.projectId));
      if (mounted) {
        Navigator.pop(context);
        showInfoSnack(context, widget.existing == null ? '${_name.text.trim()} added' : 'Role changed');
      }
    } on ApiException catch (e) {
      if (mounted) showErrorSnack(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.existing != null;
    return SheetForm(
      formKey: _form,
      title: editing ? 'Change role' : 'Add to project',
      subtitle: editing
          ? null
          : 'If the phone has no SiteLog account yet, one is created with the temporary password you set.',
      busy: _busy,
      submitLabel: editing ? 'Save' : 'Add',
      onSubmit: _save,
      children: [
        if (!editing) ...[
          TextFormField(
            controller: _phone,
            keyboardType: TextInputType.phone,
            decoration: const InputDecoration(labelText: 'Phone (with country code)'),
            validator: requiredText,
          ),
          TextFormField(
            controller: _name,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(labelText: 'Full name'),
            validator: requiredText,
          ),
        ],
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final r in MemberRole.values)
              ChoiceChip(label: Text(r.label), selected: _role == r, onSelected: (_) => setState(() => _role = r)),
          ],
        ),
        Text(switch (_role) {
          MemberRole.teamLeader => 'Manages items, approves posts, adds people.',
          MemberRole.fieldAgent => 'Posts progress and photos for items.',
          MemberRole.client => 'Sees shared progress, photos and comments; can comment.',
          MemberRole.organizer => 'Sees shared progress and photos.',
        }, style: context.text.bodySmall?.copyWith(color: context.colors.onSurfaceVariant)),
        if (!editing)
          TextFormField(
            controller: _password,
            validator: temporaryPassword,
            decoration: const InputDecoration(
              labelText: 'Temporary password',
              helperText: temporaryPasswordHelp,
              helperMaxLines: 2,
            ),
          ),
      ],
    );
  }
}

/// Pick someone from the company directory (or add them) and put them on the card.
class _AddContactSheet extends ConsumerStatefulWidget {
  const _AddContactSheet({required this.projectId, this.companyId});

  final String projectId;
  final String? companyId;

  @override
  ConsumerState<_AddContactSheet> createState() => _AddContactSheetState();
}

class _AddContactSheetState extends ConsumerState<_AddContactSheet> {
  final _form = GlobalKey<FormState>();
  final _search = TextEditingController();
  final _label = TextEditingController();
  final _newName = TextEditingController();
  final _newPhone = TextEditingController();
  Timer? _debounce;
  var _results = const <Person>[];
  Person? _person;
  bool _createNew = false;
  ContactSide _side = ContactSide.executioner;
  bool _visibleToClient = true;
  bool _busy = false;
  Object? _searchError;

  @override
  void initState() {
    super.initState();
    unawaited(_runSearch(''));
  }

  @override
  void dispose() {
    _debounce?.cancel();
    for (final c in [_search, _label, _newName, _newPhone]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _runSearch(String q) async {
    try {
      final people = await ref.read(teamRepositoryProvider).people(search: q, companyId: widget.companyId);
      if (!mounted) return;
      setState(() {
        _results = people;
        _searchError = null;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _searchError = e);
    }
  }

  Future<void> _save() async {
    if (_busy || !_form.currentState!.validate()) return;
    if (!_createNew && _person == null) {
      showInfoSnack(context, 'Pick a person, or add a new one');
      return;
    }
    setState(() => _busy = true);
    final repo = ref.read(teamRepositoryProvider);
    try {
      final person = _createNew
          ? await repo.addPerson(fullName: _newName.text, phone: _newPhone.text, companyId: widget.companyId)
          : _person!;
      await repo.addContact(
        widget.projectId,
        personId: person.id,
        side: _side,
        roleLabel: _label.text,
        visibleToClient: _visibleToClient,
      );
      ref.invalidate(projectContactsProvider(widget.projectId));
      if (mounted) Navigator.pop(context);
    } on ApiException catch (e) {
      if (mounted) showErrorSnack(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SheetForm(
      formKey: _form,
      title: 'Add to contact card',
      busy: _busy,
      submitLabel: 'Add',
      onSubmit: _save,
      children: [
        SegmentedButton<bool>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: false, label: Text('From directory')),
            ButtonSegment(value: true, label: Text('New person')),
          ],
          selected: {_createNew},
          onSelectionChanged: (s) => setState(() => _createNew = s.first),
        ),
        if (_createNew) ...[
          TextFormField(
            controller: _newName,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(labelText: 'Full name'),
            validator: requiredText,
          ),
          TextFormField(
            controller: _newPhone,
            keyboardType: TextInputType.phone,
            decoration: const InputDecoration(labelText: 'Phone'),
          ),
        ] else ...[
          TextField(
            controller: _search,
            decoration: const InputDecoration(
              hintText: 'Search the company directory',
              prefixIcon: Icon(Icons.search_rounded, size: 20),
            ),
            onChanged: (v) {
              _debounce?.cancel();
              _debounce = Timer(const Duration(milliseconds: 300), () => unawaited(_runSearch(v)));
            },
          ),
          if (_searchError != null)
            Text(
              _searchError is ApiException ? (_searchError! as ApiException).message : 'Search failed',
              style: context.text.bodySmall?.copyWith(color: context.colors.error),
            )
          else
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 220),
              child: Card(
                clipBehavior: Clip.antiAlias,
                child: _results.isEmpty
                    ? Padding(
                        padding: EdgeInsets.all(context.space.md),
                        child: Text('Nobody found. Use "New person".', style: context.text.bodySmall),
                      )
                    : ListView(
                        shrinkWrap: true,
                        children: [
                          for (final p in _results)
                            ListTile(
                              selected: _person?.id == p.id,
                              leading: UserAvatar(p.mini, radius: 14),
                              title: Text(p.fullName),
                              subtitle: Text([p.designation, p.phone].where((s) => s.isNotEmpty).join(' · ')),
                              trailing: _person?.id == p.id ? const Icon(Icons.check_circle_rounded, size: 20) : null,
                              onTap: () => setState(() => _person = p),
                            ),
                        ],
                      ),
              ),
            ),
        ],
        DropdownButtonFormField<ContactSide>(
          initialValue: _side,
          decoration: const InputDecoration(labelText: 'Side'),
          items: [for (final s in ContactSide.values) DropdownMenuItem(value: s, child: Text(s.label))],
          onChanged: (v) => setState(() => _side = v ?? _side),
        ),
        TextFormField(
          controller: _label,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
            labelText: 'Role on card (optional)',
            hintText: 'e.g. Site lead, Electrician',
          ),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _visibleToClient,
          onChanged: (v) => setState(() => _visibleToClient = v),
          title: const Text('Client can see this number'),
        ),
      ],
    );
  }
}
