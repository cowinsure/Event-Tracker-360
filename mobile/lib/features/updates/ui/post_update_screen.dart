import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import 'package:sitelog/core/models/common.dart';
import 'package:sitelog/core/theme/tokens.dart';
import 'package:sitelog/core/ui/common_widgets.dart';
import 'package:sitelog/core/ui/status_widgets.dart';
import 'package:sitelog/features/items/data/item.dart';
import 'package:sitelog/features/items/state/item_providers.dart';
import 'package:sitelog/features/projects/state/project_providers.dart';
import 'package:sitelog/features/updates/data/upload_queue.dart';

const maxPhotosPerUpdate = 10;

/// Status choices a role may pick for an item, mirroring the server rules.
/// `null` in the result means "no status change".
List<WorkStatus?> allowedStatusChoices(Item item, ProjectRole role) {
  if (item.statusIsDerived || !item.isActive) return const [null];
  final current = item.workStatus;
  final manager = role.canManage;
  return [
    null,
    if (current != WorkStatus.inProgress && (current != WorkStatus.completed || manager)) WorkStatus.inProgress,
    if (current != WorkStatus.completed) WorkStatus.completed,
    if (manager && current != WorkStatus.notStarted) WorkStatus.notStarted,
  ];
}

/// Why the post can't be saved yet, or null if it can.
String? validatePost({required WorkStatus? status, required String remark, required int photoCount}) {
  if (status == null && remark.trim().isEmpty && photoCount == 0) return 'Add a photo or a remark.';
  if (status != null && remark.trim().isEmpty) return 'Add a remark explaining the status change.';
  if (status == WorkStatus.completed && photoCount == 0) return 'Completion needs at least one photo.';
  return null;
}

class PostUpdateScreen extends ConsumerStatefulWidget {
  const PostUpdateScreen({super.key, required this.projectId, required this.itemId});

  final String projectId;
  final String itemId;

  @override
  ConsumerState<PostUpdateScreen> createState() => _PostUpdateScreenState();
}

class _PostUpdateScreenState extends ConsumerState<PostUpdateScreen> {
  final _picker = ImagePicker();
  final _remark = TextEditingController();
  final List<DraftPhoto> _photos = [];
  WorkStatus? _status;
  bool _internal = false;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _remark.dispose();
    super.dispose();
  }

  bool get _cameraAvailable => _picker.supportsImageSource(ImageSource.camera);

  Future<void> _takePhoto() async {
    final shot = await _picker.pickImage(source: ImageSource.camera, imageQuality: 75, maxWidth: 2048);
    if (shot != null && mounted) setState(() => _photos.add((path: shot.path, capturedInApp: true)));
  }

  Future<void> _pickFromGallery() async {
    final remaining = maxPhotosPerUpdate - _photos.length;
    if (remaining <= 0) return;
    final picked = await _picker.pickMultiImage(
      imageQuality: 75,
      maxWidth: 2048,
      limit: remaining < 2 ? null : remaining,
    );
    if (!mounted) return;
    setState(() {
      for (final x in picked.take(remaining)) {
        _photos.add((path: x.path, capturedInApp: false));
      }
    });
  }

  Future<void> _save(Item item) async {
    final problem = validatePost(status: _status, remark: _remark.text, photoCount: _photos.length);
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref
          .read(uploadQueueProvider)
          .enqueue(
            projectId: widget.projectId,
            itemId: item.id,
            itemName: item.name,
            remark: _remark.text.trim(),
            statusTo: _status?.api ?? '',
            visibility: _internal ? ContentVisibility.internal : ContentVisibility.shared,
            photos: List.of(_photos),
          );
      if (!mounted) return;
      showInfoSnack(context, 'Saved. It uploads as soon as there is a connection.');
      context.pop();
    } on FileSystemException catch (e) {
      if (mounted) setState(() => _error = 'Could not save the photos on this phone: ${e.message}');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final item = ref.watch(itemProvider(widget.itemId)).asData?.value;
    final role = ref.watch(projectProvider(widget.projectId)).asData?.value?.myRole ?? ProjectRole.unknown;
    if (item == null) {
      return Scaffold(appBar: AppBar(), body: const SkeletonList(count: 3));
    }
    final choices = allowedStatusChoices(item, role);
    final completing = _status == WorkStatus.completed;
    return Scaffold(
      appBar: AppBar(title: Text('Progress · ${item.name}')),
      body: ListView(
        padding: EdgeInsets.all(context.space.md),
        children: [
          Row(
            spacing: context.space.sm,
            children: [
              Text('Now:', style: context.text.labelLarge),
              StatusPill(item.workStatus),
            ],
          ),
          SizedBox(height: context.space.lg),
          Text('Photos', style: context.text.titleMedium),
          SizedBox(height: context.space.sm),
          _PhotoGrid(photos: _photos, onRemove: (i) => setState(() => _photos.removeAt(i))),
          SizedBox(height: context.space.sm),
          Row(
            spacing: context.space.sm,
            children: [
              if (_cameraAvailable)
                Expanded(
                  child: FilledButton.tonalIcon(
                    onPressed: _photos.length >= maxPhotosPerUpdate ? null : _takePhoto,
                    icon: const Icon(Icons.photo_camera_rounded),
                    label: const Text('Camera'),
                  ),
                ),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _photos.length >= maxPhotosPerUpdate ? null : _pickFromGallery,
                  icon: const Icon(Icons.photo_library_outlined),
                  label: const Text('Gallery'),
                ),
              ),
            ],
          ),
          if (_photos.any((p) => !p.capturedInApp))
            Padding(
              padding: EdgeInsets.only(top: context.space.xs),
              child: Text(
                'Gallery photos are marked as such: their capture time cannot be verified.',
                style: context.text.bodySmall?.copyWith(color: context.status.warning),
              ),
            ),
          SizedBox(height: context.space.lg),
          TextField(
            controller: _remark,
            minLines: 2,
            maxLines: 6,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'Remark',
              hintText: 'What was done, what is next, any problem…',
            ),
          ),
          SizedBox(height: context.space.lg),
          Text('Status', style: context.text.titleMedium),
          SizedBox(height: context.space.sm),
          if (item.statusIsDerived)
            Text(
              "This item's status follows its sub-items. Post photos here, change status on the sub-items.",
              style: context.text.bodyMedium?.copyWith(color: context.colors.onSurfaceVariant),
            )
          else
            Wrap(
              spacing: context.space.sm,
              runSpacing: context.space.sm,
              children: [
                for (final choice in choices)
                  ChoiceChip(
                    avatar: choice == null ? null : Icon(choice.icon, size: 18, color: choice.color(context)),
                    label: Text(_choiceLabel(choice, item, role)),
                    selected: _status == choice,
                    onSelected: (_) => setState(() => _status = choice),
                  ),
              ],
            ),
          if (completing && !role.canManage)
            Padding(
              padding: EdgeInsets.only(top: context.space.sm),
              child: Text(
                'A team leader will review the photos before it counts as complete.',
                style: context.text.bodySmall?.copyWith(color: context.colors.onSurfaceVariant),
              ),
            ),
          SizedBox(height: context.space.md),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _internal,
            onChanged: (v) => setState(() => _internal = v),
            title: const Text('Internal only'),
            subtitle: const Text('Hidden from the client and organizer'),
          ),
          if (_error != null)
            Padding(
              padding: EdgeInsets.only(top: context.space.sm),
              child: Text(_error!, style: TextStyle(color: context.colors.error)),
            ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(context.space.md, context.space.sm, context.space.md, context.space.sm),
          child: FilledButton.icon(
            onPressed: _saving ? null : () => _save(item),
            icon: const Icon(Icons.send_rounded),
            label: Text(completing && !role.canManage ? 'Submit for approval' : 'Post'),
          ),
        ),
      ),
    );
  }

  static String _choiceLabel(WorkStatus? s, Item item, ProjectRole role) => switch (s) {
    null => 'No change',
    WorkStatus.completed => role.canManage ? 'Completed' : 'Mark complete',
    WorkStatus.inProgress when item.workStatus == WorkStatus.completed => 'Reopen',
    WorkStatus.inProgress when item.workStatus == WorkStatus.submitted => 'Withdraw (back to in progress)',
    _ => s.label,
  };
}

class _PhotoGrid extends StatelessWidget {
  const _PhotoGrid({required this.photos, required this.onRemove});

  final List<DraftPhoto> photos;
  final ValueChanged<int> onRemove;

  @override
  Widget build(BuildContext context) {
    if (photos.isEmpty) {
      return Container(
        height: 96,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: context.colors.surfaceContainerLow,
          borderRadius: BorderRadius.circular(context.radii.md),
          border: Border.all(color: context.colors.outlineVariant),
        ),
        child: Text('No photos yet', style: context.text.bodyMedium?.copyWith(color: context.colors.onSurfaceVariant)),
      );
    }
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 120,
        mainAxisSpacing: context.space.sm,
        crossAxisSpacing: context.space.sm,
      ),
      itemCount: photos.length,
      itemBuilder: (context, i) => Stack(
        fit: StackFit.expand,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(context.radii.sm),
            child: Image.file(File(photos[i].path), fit: BoxFit.cover, cacheWidth: 360),
          ),
          if (!photos[i].capturedInApp)
            Positioned(
              left: 4,
              bottom: 4,
              child: Icon(Icons.photo_library_rounded, size: 18, color: context.status.warning),
            ),
          Positioned(
            right: 0,
            top: 0,
            child: IconButton.filledTonal(
              tooltip: 'Remove photo',
              iconSize: 18,
              visualDensity: VisualDensity.compact,
              onPressed: () => onRemove(i),
              icon: const Icon(Icons.close_rounded),
            ),
          ),
        ],
      ),
    );
  }
}
