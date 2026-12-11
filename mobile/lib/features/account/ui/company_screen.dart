import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:sitelog/app/home_shell.dart';
import 'package:sitelog/core/config/app_config.dart';
import 'package:sitelog/core/network/api_exception.dart';
import 'package:sitelog/core/theme/tokens.dart';
import 'package:sitelog/core/ui/common_widgets.dart';
import 'package:sitelog/core/ui/glass.dart';
import 'package:sitelog/core/ui/status_widgets.dart';
import 'package:sitelog/features/account/data/account_models.dart';
import 'package:sitelog/features/account/data/account_repository.dart';
import 'package:sitelog/features/account/state/account_providers.dart';
import 'package:sitelog/features/projects/state/project_providers.dart';

class CompanyScreen extends ConsumerWidget {
  const CompanyScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(meProvider);
    final current = ref.watch(currentMembershipProvider);
    final memberships = me.asData?.value?.memberships ?? const <MyMembership>[];

    if (current == null) {
      return Scaffold(
        appBar: GlassAppBar(title: const Text('Company')),
        body: me.isLoading
            ? const SkeletonList(count: 3)
            : me.hasError
            ? AppErrorView(error: me.error!, onRetry: () => ref.invalidate(meProvider))
            : AppEmptyState(
                icon: Icons.apartment_rounded,
                title: 'No company yet',
                body: 'Create your event company to start projects and add your team.',
                actionLabel: 'Create company',
                onAction: () => context.push('/company/new'),
              ),
      );
    }

    final canManage = current.role.canManage;
    final staff = ref.watch(staffProvider);
    return Scaffold(
      appBar: GlassAppBar(
        title: const Text('Company'),
        actions: [
          PopupMenuButton<String>(
            tooltip: 'Switch or create company',
            icon: const Icon(Icons.swap_horiz_rounded),
            onSelected: (id) async {
              if (id == '_new') {
                unawaited(context.push('/company/new'));
                return;
              }
              await ref.read(currentCompanyIdProvider.notifier).select(id);
            },
            itemBuilder: (_) => [
              for (final m in memberships)
                CheckedPopupMenuItem(
                  value: m.company.id,
                  checked: m.company.id == current.company.id,
                  child: Text(m.company.name),
                ),
              const PopupMenuDivider(),
              const PopupMenuItem(
                value: '_new',
                child: ListTile(leading: Icon(Icons.add_business_outlined), title: Text('New company')),
              ),
            ],
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          ref
            ..invalidate(meProvider)
            ..invalidate(staffProvider);
          await ref.read(staffProvider.future).catchError((_) => const <StaffMember>[]);
        },
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            context.space.md,
            context.space.md,
            context.space.md,
            navBarClearance(context) + 56,
          ),
          children: [
            _CompanyHeader(membership: current),
            SectionLabel(
              'Staff',
              trailing: staff.asData == null
                  ? null
                  : Text(
                      '${staff.asData!.value.where((s) => s.isActive).length} active',
                      style: context.text.labelSmall?.copyWith(color: context.colors.onSurfaceVariant),
                    ),
            ),
            switch (staff) {
              AsyncData(:final value) when value.isEmpty => const AppEmptyState(
                icon: Icons.groups_outlined,
                title: 'No staff yet',
              ),
              AsyncData(:final value) => Card(
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    for (final (i, s) in value.indexed) ...[
                      if (i > 0) const Divider(indent: 56),
                      _StaffTile(staff: s, onTap: canManage ? () => _openActions(context, ref, s, current) : null),
                    ],
                  ],
                ),
              ),
              AsyncError(:final error) => AppErrorView(
                error: error,
                compact: true,
                onRetry: () => ref.invalidate(staffProvider),
              ),
              _ => const SkeletonBox(height: 180),
            },
            if (canManage)
              Padding(
                padding: EdgeInsets.only(top: context.space.sm),
                child: Text(
                  'Disabling someone removes them from every project of this company. Their posts stay on record.',
                  style: context.text.bodySmall?.copyWith(color: context.colors.onSurfaceVariant),
                ),
              ),
          ],
        ),
      ),
      floatingActionButton: canManage
          ? Padding(
              padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
              child: FloatingActionButton.extended(
                heroTag: null,
                onPressed: () => showModalBottomSheet<void>(
                  context: context,
                  isScrollControlled: true,
                  builder: (_) => _AddStaffSheet(myRole: current.role),
                ),
                icon: const Icon(Icons.person_add_alt_1_rounded),
                label: const Text('Add staff'),
              ),
            )
          : null,
    );
  }

  Future<void> _openActions(BuildContext context, WidgetRef ref, StaffMember s, MyMembership me) async {
    final repo = ref.read(accountRepositoryProvider);
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(s.user.fullName, style: context.text.titleMedium),
              subtitle: Text([s.role.label, if (s.title.isNotEmpty) s.title, s.user.phone ?? ''].join(' · ')),
            ),
            const Divider(),
            ListTile(
              leading: const Icon(Icons.badge_outlined),
              title: const Text('Change role or title'),
              onTap: () => Navigator.pop(context, 'edit'),
            ),
            if (s.isActive)
              ListTile(
                leading: Icon(Icons.block_rounded, color: context.colors.error),
                title: Text('Disable', style: TextStyle(color: context.colors.error)),
                subtitle: const Text('Removes access to every project of the company'),
                onTap: () => Navigator.pop(context, 'disable'),
              )
            else
              ListTile(
                leading: const Icon(Icons.restore_rounded),
                title: const Text('Re-enable'),
                onTap: () => Navigator.pop(context, 'enable'),
              ),
          ],
        ),
      ),
    );
    if (!context.mounted || action == null) return;
    try {
      switch (action) {
        case 'edit':
          await showModalBottomSheet<void>(
            context: context,
            isScrollControlled: true,
            builder: (_) => _EditStaffSheet(staff: s, myRole: me.role),
          );
        case 'disable':
          final reason = await promptForText(
            context,
            title: 'Disable ${s.user.fullName}?',
            message: 'They lose access to every project of ${me.company.name}. You can re-enable them later.',
            label: 'Reason',
            confirm: 'Disable',
            destructive: true,
          );
          if (reason == null) return;
          await repo.disableStaff(s.id, reason);
          if (context.mounted) showInfoSnack(context, '${s.user.fullName} disabled');
        case 'enable':
          await repo.enableStaff(s.id);
          if (context.mounted) showInfoSnack(context, '${s.user.fullName} re-enabled');
      }
      ref.invalidate(staffProvider);
    } on ApiException catch (e) {
      if (context.mounted) showErrorSnack(context, e);
    }
  }
}

class _CompanyHeader extends StatelessWidget {
  const _CompanyHeader({required this.membership});

  final MyMembership membership;

  @override
  Widget build(BuildContext context) {
    final c = membership.company;
    final initials = c.name.trim().isEmpty ? '?' : c.name.trim()[0].toUpperCase();
    return GlassPanel(
      tint: context.colors.primary,
      child: Row(
        spacing: context.space.md,
        children: [
          Container(
            width: 44,
            height: 44,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [context.colors.primary, Color.lerp(context.colors.primary, Colors.purple, 0.45)!],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(context.radii.md),
            ),
            child: Text(initials, style: context.text.titleLarge?.copyWith(color: context.colors.onPrimary)),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: context.space.xxs,
              children: [
                Text(c.name, style: context.text.titleMedium),
                Text(
                  [
                    'You: ${membership.role.label}${membership.title.isEmpty ? '' : ' (${membership.title})'}',
                    if (c.currency.isNotEmpty) c.currency,
                  ].join(' · '),
                  style: context.text.bodySmall?.copyWith(color: context.colors.onSurfaceVariant),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _StaffTile extends StatelessWidget {
  const _StaffTile({required this.staff, this.onTap});

  final StaffMember staff;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final roleColor = switch (staff.role) {
      CompanyRole.owner => context.colors.primary,
      CompanyRole.admin => context.status.inProgress,
      CompanyRole.member => context.colors.onSurfaceVariant,
    };
    return Opacity(
      opacity: staff.isActive ? 1 : 0.55,
      child: ListTile(
        onTap: onTap,
        leading: UserAvatar(staff.user, radius: 16),
        title: Text(staff.user.fullName),
        subtitle: Text(
          staff.isActive
              ? [if (staff.title.isNotEmpty) staff.title, staff.user.phone ?? ''].where((s) => s.isNotEmpty).join(' · ')
              : 'Disabled${staff.disabledReason.isEmpty ? '' : ': ${staff.disabledReason}'}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: Pill(label: staff.role.label, color: roleColor),
      ),
    );
  }
}

class _AddStaffSheet extends ConsumerStatefulWidget {
  const _AddStaffSheet({required this.myRole});

  final CompanyRole myRole;

  @override
  ConsumerState<_AddStaffSheet> createState() => _AddStaffSheetState();
}

class _AddStaffSheetState extends ConsumerState<_AddStaffSheet> {
  final _form = GlobalKey<FormState>();
  final _phone = TextEditingController();
  final _name = TextEditingController();
  final _title = TextEditingController();
  final _password = TextEditingController();
  CompanyRole _role = CompanyRole.member;
  bool _busy = false;

  @override
  void dispose() {
    for (final c in [_phone, _name, _title, _password]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      final s = await ref
          .read(accountRepositoryProvider)
          .addStaff(
            phone: _phone.text,
            fullName: _name.text,
            role: _role,
            title: _title.text,
            password: _password.text,
          );
      ref.invalidate(staffProvider);
      if (mounted) {
        Navigator.pop(context);
        showInfoSnack(context, '${s.user.fullName} added');
      }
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
      title: 'Add staff',
      subtitle:
          'Staff can be put on any project of the company. New phone numbers get a login with the '
          'temporary password you set; tell them in person.',
      busy: _busy,
      submitLabel: 'Add',
      onSubmit: _save,
      children: [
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
        TextFormField(
          controller: _title,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(labelText: 'Title (optional)', hintText: 'e.g. Site supervisor'),
        ),
        _RolePicker(value: _role, myRole: widget.myRole, onChanged: (r) => setState(() => _role = r)),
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

class _EditStaffSheet extends ConsumerStatefulWidget {
  const _EditStaffSheet({required this.staff, required this.myRole});

  final StaffMember staff;
  final CompanyRole myRole;

  @override
  ConsumerState<_EditStaffSheet> createState() => _EditStaffSheetState();
}

class _EditStaffSheetState extends ConsumerState<_EditStaffSheet> {
  final _form = GlobalKey<FormState>();
  late final _title = TextEditingController(text: widget.staff.title);
  late CompanyRole _role = widget.staff.role;
  bool _busy = false;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await ref.read(accountRepositoryProvider).updateStaff(widget.staff.id, role: _role, title: _title.text);
      ref
        ..invalidate(staffProvider)
        ..invalidate(meProvider);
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
      title: widget.staff.user.fullName,
      busy: _busy,
      submitLabel: 'Save',
      onSubmit: _save,
      children: [
        _RolePicker(value: _role, myRole: widget.myRole, onChanged: (r) => setState(() => _role = r)),
        TextFormField(
          controller: _title,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(labelText: 'Title'),
        ),
      ],
    );
  }
}

class _RolePicker extends StatelessWidget {
  const _RolePicker({required this.value, required this.myRole, required this.onChanged});

  final CompanyRole value;
  final CompanyRole myRole;
  final ValueChanged<CompanyRole> onChanged;

  @override
  Widget build(BuildContext context) {
    final help = switch (value) {
      CompanyRole.owner => 'Full control, including other owners.',
      CompanyRole.admin => 'Manages every project, the staff list and the directory.',
      CompanyRole.member => 'Works on the projects they are added to.',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: context.space.xs,
      children: [
        SizedBox(
          width: double.infinity,
          child: SegmentedButton<CompanyRole>(
            showSelectedIcon: false,
            segments: [
              for (final r in CompanyRole.values)
                ButtonSegment(
                  value: r,
                  label: Text(r.label),
                  // Only an owner can hand out the owner role.
                  enabled: r != CompanyRole.owner || myRole == CompanyRole.owner,
                ),
            ],
            selected: {value},
            onSelectionChanged: (s) => onChanged(s.first),
          ),
        ),
        Text(help, style: context.text.bodySmall?.copyWith(color: context.colors.onSurfaceVariant)),
      ],
    );
  }
}

/// Create an event company; the creator becomes its owner.
class CreateCompanyScreen extends ConsumerStatefulWidget {
  const CreateCompanyScreen({super.key, this.afterSignUp = false});

  /// Shown right after sign-up: offers "Skip" instead of a back button.
  final bool afterSignUp;

  @override
  ConsumerState<CreateCompanyScreen> createState() => _CreateCompanyScreenState();
}

class _CreateCompanyScreenState extends ConsumerState<CreateCompanyScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _currency = TextEditingController(text: 'BDT');
  final _phone = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    _currency.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      final company = await ref
          .read(accountRepositoryProvider)
          .createCompany(name: _name.text, currency: _currency.text, phone: _phone.text);
      await ref.read(currentCompanyIdProvider.notifier).select(company.id);
      ref
        ..invalidate(meProvider)
        ..invalidate(projectsRefreshProvider);
      if (mounted) context.go('/projects');
    } on ApiException catch (e) {
      if (mounted) showErrorSnack(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: GlassAppBar(
        title: const Text('New company'),
        actions: [
          if (widget.afterSignUp) TextButton(onPressed: () => context.go('/projects'), child: const Text('Skip')),
        ],
      ),
      body: Form(
        key: _form,
        child: ListView(
          padding: EdgeInsets.all(context.space.md),
          children: [
            GlassPanel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: context.space.md,
                children: [
                  Text(
                    widget.afterSignUp
                        ? 'Run event builds? Create your company to start projects and add your team. '
                              'Joining someone else\'s project? Skip this.'
                        : 'You will be the owner. You can add admins and staff afterwards.',
                    style: context.text.bodyMedium?.copyWith(color: context.colors.onSurfaceVariant),
                  ),
                  TextFormField(
                    controller: _name,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(labelText: 'Company name'),
                    validator: requiredText,
                  ),
                  Row(
                    spacing: context.space.sm,
                    children: [
                      SizedBox(
                        width: 110,
                        child: TextFormField(
                          controller: _currency,
                          textCapitalization: TextCapitalization.characters,
                          maxLength: 3,
                          decoration: const InputDecoration(labelText: 'Currency', counterText: ''),
                          validator: (v) => (v ?? '').trim().length == 3 ? null : '3 letters',
                        ),
                      ),
                      Expanded(
                        child: TextFormField(
                          controller: _phone,
                          keyboardType: TextInputType.phone,
                          decoration: const InputDecoration(labelText: 'Office phone (optional)'),
                        ),
                      ),
                    ],
                  ),
                  FilledButton(
                    onPressed: _busy ? null : _save,
                    child: _busy
                        ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2.2))
                        : const Text('Create company'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
