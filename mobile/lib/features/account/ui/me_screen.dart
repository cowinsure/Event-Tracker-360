import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:sitelog/app/home_shell.dart';
import 'package:sitelog/core/config/app_config.dart';
import 'package:sitelog/core/network/api_exception.dart';
import 'package:sitelog/core/theme/app_theme.dart';
import 'package:sitelog/core/theme/tokens.dart';
import 'package:sitelog/core/ui/common_widgets.dart';
import 'package:sitelog/core/ui/glass.dart';
import 'package:sitelog/core/ui/status_widgets.dart';
import 'package:sitelog/features/account/data/account_repository.dart';
import 'package:sitelog/features/account/state/account_providers.dart';
import 'package:sitelog/features/auth/state/auth_controller.dart';
import 'package:sitelog/features/updates/data/upload_queue.dart';

class MeScreen extends ConsumerWidget {
  const MeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(meProvider);
    final auth = ref.watch(authControllerProvider);
    final name = me.asData?.value?.fullName ?? (auth is SignedIn ? auth.fullName : '');
    final pending = ref.watch(pendingUploadsProvider).asData?.value.length ?? 0;
    final mode = ref.watch(themeModeProvider);
    final user = me.asData?.value;

    return Scaffold(
      appBar: GlassAppBar(title: const Text('Me')),
      body: ListView(
        padding: EdgeInsets.fromLTRB(context.space.md, context.space.md, context.space.md, navBarClearance(context)),
        children: [
          GlassPanel(
            child: Row(
              spacing: context.space.md,
              children: [
                UserAvatar(user?.mini, radius: 24),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(name.isEmpty ? 'Your account' : name, style: context.text.titleMedium),
                      if (user != null)
                        Text(
                          [user.phone, if (user.email.isNotEmpty) user.email].join(' · '),
                          style: context.text.bodySmall?.copyWith(color: context.colors.onSurfaceVariant),
                        ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Edit profile',
                  onPressed: user == null
                      ? null
                      : () => showModalBottomSheet<void>(
                          context: context,
                          isScrollControlled: true,
                          builder: (_) => _ProfileSheet(fullName: user.fullName, email: user.email),
                        ),
                  icon: const Icon(Icons.edit_outlined),
                ),
              ],
            ),
          ),
          if (me.hasError && user == null)
            Padding(
              padding: EdgeInsets.only(top: context.space.sm),
              child: Text(
                'Offline: profile not loaded.',
                style: context.text.bodySmall?.copyWith(color: context.colors.onSurfaceVariant),
              ),
            ),
          if (user != null && !user.isStaff) ...[
            const SectionLabel('Your company'),
            Card(
              child: ListTile(
                leading: const Icon(Icons.add_business_outlined),
                title: const Text('Create a company'),
                subtitle: const Text('Run your own projects and team. You will be the owner.'),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => context.push('/company/new'),
              ),
            ),
          ],
          const SectionLabel('Appearance'),
          GlassPanel(
            padding: EdgeInsets.all(context.space.sm),
            child: SizedBox(
              width: double.infinity,
              child: SegmentedButton<ThemeMode>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(
                    value: ThemeMode.system,
                    icon: Icon(Icons.brightness_auto_rounded, size: 18),
                    label: Text('System'),
                  ),
                  ButtonSegment(
                    value: ThemeMode.light,
                    icon: Icon(Icons.light_mode_rounded, size: 18),
                    label: Text('Light'),
                  ),
                  ButtonSegment(
                    value: ThemeMode.dark,
                    icon: Icon(Icons.dark_mode_rounded, size: 18),
                    label: Text('Dark'),
                  ),
                ],
                selected: {mode},
                onSelectionChanged: (s) => unawaited(ref.read(themeModeProvider.notifier).set(s.first)),
              ),
            ),
          ),
          const SectionLabel('This phone'),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: Icon(pending == 0 ? Icons.cloud_done_outlined : Icons.cloud_upload_outlined),
                  title: const Text('Uploads'),
                  subtitle: Text(pending == 0 ? 'Everything is sent' : '$pending waiting to upload'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => context.push('/uploads'),
                ),
                const Divider(indent: 12, endIndent: 12),
                ListTile(
                  leading: const Icon(Icons.dns_outlined),
                  title: const Text('Server'),
                  subtitle: Text(ref.watch(serverUrlProvider)),
                ),
              ],
            ),
          ),
          SizedBox(height: context.space.lg),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(foregroundColor: context.colors.error),
            onPressed: () => unawaited(confirmSignOut(context, ref)),
            icon: const Icon(Icons.logout_rounded, size: 18),
            label: const Text('Sign out'),
          ),
        ],
      ),
    );
  }
}

Future<void> confirmSignOut(BuildContext context, WidgetRef ref) async {
  final waiting = await ref.read(uploadQueueProvider).pendingCount();
  if (!context.mounted) return;
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Sign out?'),
      content: Text(
        waiting == 0
            ? 'Saved project data will be removed from this phone.'
            : '$waiting post(s) have not been uploaded yet. Signing out deletes them and their photos '
                  'from this phone. This cannot be undone.',
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
        FilledButton(
          style: waiting == 0
              ? null
              : FilledButton.styleFrom(backgroundColor: context.colors.error, foregroundColor: context.colors.onError),
          onPressed: () => Navigator.pop(context, true),
          child: Text(waiting == 0 ? 'Sign out' : 'Delete and sign out'),
        ),
      ],
    ),
  );
  if (ok == true) await ref.read(authControllerProvider.notifier).signOut();
}

class _ProfileSheet extends ConsumerStatefulWidget {
  const _ProfileSheet({required this.fullName, required this.email});

  final String fullName;
  final String email;

  @override
  ConsumerState<_ProfileSheet> createState() => _ProfileSheetState();
}

class _ProfileSheetState extends ConsumerState<_ProfileSheet> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.fullName);
  late final _email = TextEditingController(text: widget.email);
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      final me = await ref.read(accountRepositoryProvider).updateMe(fullName: _name.text, email: _email.text);
      await ref.read(authControllerProvider.notifier).setDisplayName(me.fullName);
      ref.invalidate(meProvider);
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
      title: 'Edit profile',
      busy: _busy,
      submitLabel: 'Save',
      onSubmit: _save,
      children: [
        TextFormField(
          controller: _name,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(labelText: 'Full name'),
          validator: requiredText,
        ),
        TextFormField(
          controller: _email,
          keyboardType: TextInputType.emailAddress,
          decoration: const InputDecoration(labelText: 'Email (optional)', helperText: 'You can sign in with it'),
        ),
      ],
    );
  }
}
