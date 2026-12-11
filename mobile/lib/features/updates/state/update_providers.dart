import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:sitelog/features/updates/data/update_models.dart';
import 'package:sitelog/features/updates/data/update_repository.dart';
import 'package:sitelog/features/updates/data/upload_queue.dart';

class TimelineState {
  const TimelineState({required this.entries, required this.nextPage, this.loadingMore = false, this.loadMoreError});

  final List<ActivityEntry> entries;
  final int? nextPage;
  final bool loadingMore;
  final Object? loadMoreError;

  bool get hasMore => nextPage != null;

  TimelineState copyWith({
    List<ActivityEntry>? entries,
    int? Function()? nextPage,
    bool? loadingMore,
    Object? Function()? loadMoreError,
  }) => TimelineState(
    entries: entries ?? this.entries,
    nextPage: nextPage != null ? nextPage() : this.nextPage,
    loadingMore: loadingMore ?? this.loadingMore,
    loadMoreError: loadMoreError != null ? loadMoreError() : this.loadMoreError,
  );
}

/// Paged activity feed for a project or an item. Reloads after every upload.
class TimelineController extends AsyncNotifier<TimelineState> {
  TimelineController(this.source);

  final TimelineSource source;

  @override
  Future<TimelineState> build() async {
    ref.watch(uploadCompletionsProvider);
    final page = await ref.read(updateRepositoryProvider).timeline(source);
    return TimelineState(entries: page.items, nextPage: page.hasMore ? 2 : null);
  }

  Future<void> loadMore() async {
    final current = state.asData?.value;
    if (current == null || !current.hasMore || current.loadingMore) return;
    state = AsyncData(current.copyWith(loadingMore: true, loadMoreError: () => null));
    try {
      final page = await ref.read(updateRepositoryProvider).timeline(source, page: current.nextPage!);
      if (!ref.mounted) return;
      state = AsyncData(
        current.copyWith(
          entries: [...current.entries, ...page.items],
          nextPage: () => page.hasMore ? current.nextPage! + 1 : null,
          loadingMore: false,
        ),
      );
    } catch (e) {
      if (!ref.mounted) return;
      state = AsyncData(current.copyWith(loadingMore: false, loadMoreError: () => e));
    }
  }

  Future<void> refresh() async {
    ref.invalidateSelf();
    await future;
  }
}

final timelineProvider = AsyncNotifierProvider.autoDispose.family<TimelineController, TimelineState, TimelineSource>(
  TimelineController.new,
);

final pendingApprovalsProvider = FutureProvider.autoDispose.family<List<ProgressUpdate>, String>((ref, projectId) {
  ref.watch(uploadCompletionsProvider);
  return ref.watch(updateRepositoryProvider).pendingApprovals(projectId);
});

final commentsProvider = FutureProvider.autoDispose.family<List<Comment>, String>(
  (ref, updateId) => ref.watch(updateRepositoryProvider).comments(updateId),
);
