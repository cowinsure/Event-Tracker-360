import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:sitelog/core/db/app_database.dart';
import 'package:sitelog/core/network/api_client.dart';
import 'package:sitelog/features/projects/data/project.dart';

/// Projects: the local cache feeds the UI, the API refreshes the cache.
class ProjectRepository {
  ProjectRepository(this._api, this._db);

  final ApiClient _api;
  final AppDatabase _db;

  Stream<List<Project>> watchProjects() {
    return _db.select(_db.cachedProjects).watch().map((rows) {
      final projects = [for (final r in rows) Project.fromJson(jsonDecode(r.json) as Json)];
      projects.sort(_byActivityThenDate);
      return projects;
    });
  }

  Stream<Project?> watchProject(String id) {
    final query = _db.select(_db.cachedProjects)..where((t) => t.id.equals(id));
    return query.watchSingleOrNull().map((r) => r == null ? null : Project.fromJson(jsonDecode(r.json) as Json));
  }

  /// Replaces the cache with what the server says the user can open now.
  Future<void> refreshProjects() async {
    final list = await _api.getAllPages('/projects/', pageSize: 200);
    final now = DateTime.now();
    await _db.transaction(() async {
      await _db.delete(_db.cachedProjects).go();
      await _db.batch((b) {
        b.insertAll(_db.cachedProjects, [
          for (final j in list)
            CachedProjectsCompanion.insert(id: j['id'] as String, json: jsonEncode(j), syncedAt: now),
        ]);
      });
    });
  }

  Future<Project> refreshProject(String id) async {
    final j = await _api.getJson('/projects/$id/');
    await _db
        .into(_db.cachedProjects)
        .insertOnConflictUpdate(CachedProjectsCompanion.insert(id: id, json: jsonEncode(j), syncedAt: DateTime.now()));
    return Project.fromJson(j);
  }

  Future<ProjectDashboard> dashboard(String id) async {
    final j = await _api.getJson('/projects/$id/dashboard/');
    final project = j['project'] as Json?;
    if (project != null) {
      await _db
          .into(_db.cachedProjects)
          .insertOnConflictUpdate(
            CachedProjectsCompanion.insert(id: id, json: jsonEncode(project), syncedAt: DateTime.now()),
          );
    }
    return ProjectDashboard.fromJson(j);
  }

  /// Creates a project in the current company and caches it.
  Future<Project> create(Json fields) async {
    final j = await _api.postJson('/projects/', fields);
    await _cache(j);
    return Project.fromJson(j);
  }

  Future<Project> update(String id, Json changes) async {
    final j = await _api.patchJson('/projects/$id/', changes);
    await _cache(j);
    return Project.fromJson(j);
  }

  Future<void> _cache(Json j) => _db
      .into(_db.cachedProjects)
      .insertOnConflictUpdate(
        CachedProjectsCompanion.insert(id: j['id'] as String, json: jsonEncode(j), syncedAt: DateTime.now()),
      );

  static int _byActivityThenDate(Project a, Project b) {
    int rank(Project p) => switch (p.status) {
      'active' => 0,
      'draft' => 1,
      'on_hold' => 2,
      _ => 3,
    };
    final r = rank(a).compareTo(rank(b));
    if (r != 0) return r;
    final da = a.startAt ?? DateTime(1970);
    final db = b.startAt ?? DateTime(1970);
    return db.compareTo(da);
  }
}

final projectRepositoryProvider = Provider<ProjectRepository>(
  (ref) => ProjectRepository(ref.watch(apiClientProvider), ref.watch(databaseProvider)),
);
