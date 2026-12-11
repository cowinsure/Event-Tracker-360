import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sitelog/core/models/common.dart';
import 'package:sitelog/core/network/api_client.dart';
import 'package:sitelog/features/updates/data/update_models.dart';
import 'package:uuid/uuid.dart';

/// Where a timeline comes from: a whole project, or one item (with its sub-items).
typedef TimelineSource = ({String id, bool isItem});

/// Online-only reads and actions around progress updates, approvals and comments.
/// Posting new updates goes through the offline [UploadQueue] instead.
class UpdateRepository {
  UpdateRepository(this._api);

  final ApiClient _api;

  Future<PageResult<ActivityEntry>> timeline(TimelineSource source, {int page = 1}) async {
    final path = source.isItem ? '/items/${source.id}/timeline/' : '/projects/${source.id}/timeline/';
    final j = await _api.getJson(path, query: {'page': page, 'page_size': 30});
    return PageResult([
      for (final e in j['results'] as List) ActivityEntry.fromJson(e as Json),
    ], hasMore: j['next'] != null);
  }

  Future<List<ProgressUpdate>> pendingApprovals(String projectId) async {
    final j = await _api.getJson(
      '/updates/',
      query: {'project': projectId, 'approval_state': 'pending', 'page_size': 100},
    );
    return [for (final e in j['results'] as List) ProgressUpdate.fromJson(e as Json)];
  }

  Future<ProgressUpdate> approve(String updateId) async =>
      ProgressUpdate.fromJson(await _api.postJson('/updates/$updateId/approve/'));

  Future<ProgressUpdate> reject(String updateId, String note) async =>
      ProgressUpdate.fromJson(await _api.postJson('/updates/$updateId/reject/', {'note': note}));

  Future<List<Comment>> comments(String updateId) async {
    final j = await _api.getJson('/comments/', query: {'update': updateId, 'page_size': 200});
    return [for (final e in j['results'] as List) Comment.fromJson(e as Json)];
  }

  Future<Comment> postComment({
    required String updateId,
    required String body,
    required ContentVisibility visibility,
    String kind = 'comment',
  }) async {
    final j = await _api.postJson('/comments/', {
      'id': const Uuid().v4(),
      'update': updateId,
      'body': body,
      'kind': kind,
      'visibility': visibility.api,
    });
    return Comment.fromJson(j);
  }
}

final updateRepositoryProvider = Provider<UpdateRepository>((ref) => UpdateRepository(ref.watch(apiClientProvider)));
