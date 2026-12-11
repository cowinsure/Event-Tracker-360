import 'package:sitelog/core/models/common.dart';
import 'package:sitelog/core/network/api_client.dart';

enum ApprovalState {
  notRequired('not_required', ''),
  pending('pending', 'Awaiting approval'),
  approved('approved', 'Approved'),
  rejected('rejected', 'Rejected'),
  superseded('superseded', 'Superseded');

  const ApprovalState(this.api, this.label);

  final String api;
  final String label;

  static ApprovalState parse(Object? raw) =>
      values.firstWhere((s) => s.api == raw, orElse: () => ApprovalState.notRequired);
}

class UpdatePhoto {
  const UpdatePhoto({required this.id, required this.image, this.thumbnail, required this.capturedInApp});

  factory UpdatePhoto.fromJson(Json j) => UpdatePhoto(
    id: j['id'] as String,
    image: j['image'] as String,
    thumbnail: j['thumbnail'] as String?,
    capturedInApp: (j['captured_in_app'] as bool?) ?? false,
  );

  final String id;
  final String image;
  final String? thumbnail;
  final bool capturedInApp;

  String get preview => (thumbnail == null || thumbnail!.isEmpty) ? image : thumbnail!;
}

class ProgressUpdate {
  const ProgressUpdate({
    required this.id,
    required this.projectId,
    required this.itemId,
    required this.itemName,
    required this.author,
    required this.remark,
    required this.approvalState,
    required this.visibility,
    required this.photos,
    required this.commentCount,
    required this.createdAt,
    this.statusFrom,
    this.statusTo,
    this.reviewedBy,
    this.reviewNote = '',
  });

  factory ProgressUpdate.fromJson(Json j) {
    final item = j['item_detail'] as Json?;
    final from = j['status_from'] as String?;
    final to = j['status_to'] as String?;
    return ProgressUpdate(
      id: j['id'] as String,
      projectId: j['project'] as String,
      itemId: j['item'] as String,
      itemName: (item?['name'] as String?) ?? '',
      author: UserMini.fromJson(j['author'] as Json),
      remark: (j['remark'] as String?) ?? '',
      statusFrom: (from == null || from.isEmpty) ? null : WorkStatus.parse(from),
      statusTo: (to == null || to.isEmpty) ? null : WorkStatus.parse(to),
      approvalState: ApprovalState.parse(j['approval_state']),
      reviewedBy: j['reviewed_by'] == null ? null : UserMini.fromJson(j['reviewed_by'] as Json),
      reviewNote: (j['review_note'] as String?) ?? '',
      visibility: ContentVisibility.parse(j['visibility']),
      photos: [for (final p in (j['photos'] as List? ?? const <Object>[])) UpdatePhoto.fromJson(p as Json)],
      commentCount: (j['comment_count'] as int?) ?? 0,
      createdAt: parseDate(j['created_at']) ?? DateTime.now(),
    );
  }

  final String id;
  final String projectId;
  final String itemId;
  final String itemName;
  final UserMini author;
  final String remark;
  final WorkStatus? statusFrom;
  final WorkStatus? statusTo;
  final ApprovalState approvalState;
  final UserMini? reviewedBy;
  final String reviewNote;
  final ContentVisibility visibility;
  final List<UpdatePhoto> photos;
  final int commentCount;
  final DateTime createdAt;

  bool get hasUnverifiedPhotos => photos.any((p) => !p.capturedInApp);
}

class Comment {
  const Comment({
    required this.id,
    required this.author,
    required this.kind,
    required this.body,
    required this.visibility,
    required this.createdAt,
  });

  factory Comment.fromJson(Json j) => Comment(
    id: j['id'] as String,
    author: UserMini.fromJson(j['author'] as Json),
    kind: (j['kind'] as String?) ?? 'comment',
    body: (j['body'] as String?) ?? '',
    visibility: ContentVisibility.parse(j['visibility']),
    createdAt: parseDate(j['created_at']) ?? DateTime.now(),
  );

  final String id;
  final UserMini author;
  final String kind;
  final String body;
  final ContentVisibility visibility;
  final DateTime createdAt;
}

class ActivityEntry {
  const ActivityEntry({
    required this.id,
    required this.verb,
    required this.summary,
    required this.visibility,
    required this.createdAt,
    this.actor,
    this.itemId,
    this.itemName,
    this.update,
    this.comment,
  });

  factory ActivityEntry.fromJson(Json j) => ActivityEntry(
    id: j['id'] as String,
    verb: j['verb'] as String,
    summary: (j['summary'] as String?) ?? '',
    visibility: ContentVisibility.parse(j['visibility']),
    createdAt: parseDate(j['created_at']) ?? DateTime.now(),
    actor: j['actor'] == null ? null : UserMini.fromJson(j['actor'] as Json),
    itemId: j['item'] as String?,
    itemName: (j['item_detail'] as Json?)?['name'] as String?,
    update: j['update'] == null ? null : ProgressUpdate.fromJson(j['update'] as Json),
    comment: j['comment'] == null ? null : Comment.fromJson(j['comment'] as Json),
  );

  final String id;
  final String verb;
  final String summary;
  final ContentVisibility visibility;
  final DateTime createdAt;
  final UserMini? actor;
  final String? itemId;
  final String? itemName;
  final ProgressUpdate? update;
  final Comment? comment;
}

class PageResult<T> {
  const PageResult(this.items, {required this.hasMore});

  final List<T> items;
  final bool hasMore;
}
