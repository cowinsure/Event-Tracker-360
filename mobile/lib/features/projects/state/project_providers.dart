import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:sitelog/features/projects/data/project.dart';
import 'package:sitelog/features/projects/data/project_repository.dart';
import 'package:sitelog/features/updates/data/upload_queue.dart';

/// Cached projects; updates whenever a refresh writes the cache.
final projectsProvider = StreamProvider<List<Project>>((ref) => ref.watch(projectRepositoryProvider).watchProjects());

/// Server refresh of the project list. Its error means "showing cached data".
final projectsRefreshProvider = FutureProvider<void>((ref) => ref.watch(projectRepositoryProvider).refreshProjects());

final projectProvider = StreamProvider.family<Project?, String>(
  (ref, id) => ref.watch(projectRepositoryProvider).watchProject(id),
);

/// Live numbers for the project header; refetches after each upload.
final dashboardProvider = FutureProvider.autoDispose.family<ProjectDashboard, String>((ref, id) {
  ref.watch(uploadCompletionsProvider);
  return ref.watch(projectRepositoryProvider).dashboard(id);
});
