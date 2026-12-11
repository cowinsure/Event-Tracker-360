import 'package:flutter/material.dart';

import 'package:sitelog/core/network/api_exception.dart';
import 'package:sitelog/core/theme/tokens.dart';

/// Friendly error with a retry button.
class AppErrorView extends StatelessWidget {
  const AppErrorView({super.key, required this.error, this.onRetry, this.compact = false});

  final Object error;
  final VoidCallback? onRetry;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final offline = error is NetworkException;
    final message = error is ApiException ? (error as ApiException).message : 'Something went wrong.';
    return Center(
      child: Padding(
        padding: EdgeInsets.all(context.space.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: context.space.sm,
          children: [
            if (!compact)
              Icon(
                offline ? Icons.cloud_off_rounded : Icons.error_outline_rounded,
                size: 40,
                color: context.colors.onSurfaceVariant,
              ),
            Text(
              offline ? "You're offline" : "Couldn't load this",
              style: context.text.titleMedium,
              textAlign: TextAlign.center,
            ),
            Text(
              message,
              style: context.text.bodyMedium?.copyWith(color: context.colors.onSurfaceVariant),
              textAlign: TextAlign.center,
            ),
            if (onRetry != null)
              OutlinedButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Try again'),
              ),
          ],
        ),
      ),
    );
  }
}

class AppEmptyState extends StatelessWidget {
  const AppEmptyState({super.key, required this.icon, required this.title, this.body, this.actionLabel, this.onAction});

  final IconData icon;
  final String title;
  final String? body;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: EdgeInsets.all(context.space.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: context.space.sm,
          children: [
            Icon(icon, size: 44, color: context.colors.primary.withValues(alpha: 0.7)),
            Text(title, style: context.text.titleMedium, textAlign: TextAlign.center),
            if (body != null)
              Text(
                body!,
                style: context.text.bodyMedium?.copyWith(color: context.colors.onSurfaceVariant),
                textAlign: TextAlign.center,
              ),
            if (actionLabel != null && onAction != null) ...[
              SizedBox(height: context.space.sm),
              FilledButton.tonal(onPressed: onAction, child: Text(actionLabel!)),
            ],
          ],
        ),
      ),
    );
  }
}

/// Grey placeholder block used while content loads.
class SkeletonBox extends StatelessWidget {
  const SkeletonBox({super.key, this.height = 16, this.width});

  final double height;
  final double? width;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      width: width,
      decoration: BoxDecoration(
        color: context.glass.fill,
        border: Border.all(color: context.glass.border),
        borderRadius: BorderRadius.circular(context.radii.sm),
      ),
    );
  }
}

class SkeletonList extends StatelessWidget {
  const SkeletonList({super.key, this.count = 6, this.itemHeight = 88});

  final int count;
  final double itemHeight;

  @override
  Widget build(BuildContext context) {
    return ListView.separated(
      physics: const NeverScrollableScrollPhysics(),
      padding: EdgeInsets.all(context.space.md),
      itemCount: count,
      separatorBuilder: (_, _) => SizedBox(height: context.space.sm),
      itemBuilder: (_, _) => SkeletonBox(height: itemHeight),
    );
  }
}

String? requiredText(String? v) => (v == null || v.trim().isEmpty) ? 'Required' : null;

/// Optional temporary password for someone being added by phone. Mirrors the
/// server's rules so the mistake shows on the field, before anything is sent.
String? temporaryPassword(String? v) {
  final p = v ?? '';
  if (p.isEmpty) return null; // existing SiteLog users need none
  if (p.length < 8) return 'At least 8 characters';
  if (RegExp(r'^\d+$').hasMatch(p)) return 'Not only numbers: add a letter or a dash';
  return null;
}

const temporaryPasswordHelp = 'Only for a new phone number. 8+ characters, not only numbers, e.g. site-2026';

/// A form in a bottom sheet: title, fields, one primary button. Lifts above the keyboard.
class SheetForm extends StatelessWidget {
  const SheetForm({
    super.key,
    required this.formKey,
    required this.title,
    required this.children,
    required this.busy,
    required this.submitLabel,
    required this.onSubmit,
    this.subtitle,
  });

  final GlobalKey<FormState> formKey;
  final String title;
  final String? subtitle;
  final List<Widget> children;
  final bool busy;
  final String submitLabel;
  final VoidCallback onSubmit;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(context.space.lg, 0, context.space.lg, context.space.lg),
        child: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: context.space.md,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: context.space.xxs,
                children: [
                  Text(title, style: context.text.titleLarge),
                  if (subtitle != null)
                    Text(subtitle!, style: context.text.bodySmall?.copyWith(color: context.colors.onSurfaceVariant)),
                ],
              ),
              ...children,
              FilledButton(
                onPressed: busy ? null : onSubmit,
                child: busy
                    ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2.2))
                    : Text(submitLabel),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

void showErrorSnack(BuildContext context, Object error) {
  final message = error is ApiException ? error.message : 'Something went wrong.';
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

void showInfoSnack(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

/// Asks for a required reason; returns null if cancelled.
Future<String?> promptForText(
  BuildContext context, {
  required String title,
  required String label,
  required String confirm,
  String? message,
  bool required = true,
  bool destructive = false,
}) {
  return showDialog<String>(
    context: context,
    builder: (_) => _TextPromptDialog(
      title: title,
      label: label,
      confirm: confirm,
      message: message,
      required: required,
      destructive: destructive,
    ),
  );
}

class _TextPromptDialog extends StatefulWidget {
  const _TextPromptDialog({
    required this.title,
    required this.label,
    required this.confirm,
    required this.required,
    required this.destructive,
    this.message,
  });

  final String title;
  final String label;
  final String confirm;
  final String? message;
  final bool required;
  final bool destructive;

  @override
  State<_TextPromptDialog> createState() => _TextPromptDialogState();
}

class _TextPromptDialogState extends State<_TextPromptDialog> {
  final _controller = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final value = _controller.text.trim();
    if (widget.required && value.isEmpty) {
      setState(() => _error = 'Required');
      return;
    }
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: context.space.md,
        children: [
          if (widget.message != null) Text(widget.message!),
          TextField(
            controller: _controller,
            autofocus: true,
            minLines: 2,
            maxLines: 4,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(labelText: widget.label, errorText: _error),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(
          style: widget.destructive
              ? FilledButton.styleFrom(
                  backgroundColor: context.colors.error,
                  foregroundColor: context.colors.onError,
                  minimumSize: const Size(64, 44),
                )
              : FilledButton.styleFrom(minimumSize: const Size(64, 44)),
          onPressed: _submit,
          child: Text(widget.confirm),
        ),
      ],
    );
  }
}
