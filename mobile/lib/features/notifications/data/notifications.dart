import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:sitelog/core/models/common.dart';
import 'package:sitelog/core/network/api_client.dart';
import 'package:sitelog/features/auth/state/auth_controller.dart';

class AppNotification {
  const AppNotification({
    required this.id,
    required this.kind,
    required this.title,
    required this.body,
    required this.createdAt,
    this.projectId,
    this.itemId,
    this.readAt,
  });

  factory AppNotification.fromJson(Json j) {
    final data = (j['data'] as Json?) ?? const {};
    return AppNotification(
      id: j['id'] as String,
      kind: (j['kind'] as String?) ?? '',
      title: (j['title'] as String?) ?? '',
      body: (j['body'] as String?) ?? '',
      projectId: j['project'] as String?,
      itemId: data['item_id'] as String?,
      readAt: parseDate(j['read_at']),
      createdAt: parseDate(j['created_at']) ?? DateTime.now(),
    );
  }

  final String id;
  final String kind;
  final String title;
  final String body;
  final String? projectId;
  final String? itemId;
  final DateTime? readAt;
  final DateTime createdAt;

  bool get isUnread => readAt == null;

  /// Where tapping it should go.
  String? get route => switch ((projectId, itemId)) {
    (final p?, final i?) => '/projects/$p/items/$i',
    (final p?, null) => '/projects/$p',
    _ => null,
  };

  AppNotification markedRead() => AppNotification(
    id: id,
    kind: kind,
    title: title,
    body: body,
    projectId: projectId,
    itemId: itemId,
    createdAt: createdAt,
    readAt: DateTime.now(),
  );
}

class NotificationRepository {
  NotificationRepository(this._api);

  final ApiClient _api;

  Future<List<AppNotification>> recent() async {
    final j = await _api.getJson('/notifications/', query: {'page_size': 100});
    return [for (final n in (j['results'] as List)) AppNotification.fromJson(n as Json)];
  }

  Future<int> unreadCount() async => ((await _api.getJson('/notifications/unread-count/'))['unread'] as int?) ?? 0;

  Future<void> markRead(String id) => _api.postJson('/notifications/$id/read/');

  Future<void> markAllRead() => _api.postJson('/notifications/read-all/');
}

final notificationRepositoryProvider = Provider<NotificationRepository>(
  (ref) => NotificationRepository(ref.watch(apiClientProvider)),
);

/// The inbox. Refreshes on demand; marking read updates it in place.
class NotificationsController extends AsyncNotifier<List<AppNotification>> {
  @override
  Future<List<AppNotification>> build() {
    if (ref.watch(authControllerProvider) is! SignedIn) return Future.value(const []);
    return ref.watch(notificationRepositoryProvider).recent();
  }

  Future<void> refresh() async {
    state = await AsyncValue.guard(() => ref.read(notificationRepositoryProvider).recent());
    ref.invalidate(unreadCountProvider);
  }

  Future<void> markRead(AppNotification n) async {
    if (!n.isUnread) return;
    final list = state.asData?.value;
    if (list != null) state = AsyncData([for (final x in list) x.id == n.id ? x.markedRead() : x]);
    await ref.read(notificationRepositoryProvider).markRead(n.id);
    ref.invalidate(unreadCountProvider);
  }

  Future<void> markAllRead() async {
    final list = state.asData?.value;
    if (list != null) state = AsyncData([for (final x in list) x.isUnread ? x.markedRead() : x]);
    await ref.read(notificationRepositoryProvider).markAllRead();
    ref.invalidate(unreadCountProvider);
  }
}

final notificationsProvider = AsyncNotifierProvider<NotificationsController, List<AppNotification>>(
  NotificationsController.new,
);

/// Badge count on the Inbox tab; re-checked every 2 minutes while the app runs.
final unreadCountProvider = FutureProvider<int>((ref) async {
  if (ref.watch(authControllerProvider) is! SignedIn) return 0;
  final timer = Timer(const Duration(minutes: 2), ref.invalidateSelf);
  ref.onDispose(timer.cancel);
  return ref.watch(notificationRepositoryProvider).unreadCount();
});
