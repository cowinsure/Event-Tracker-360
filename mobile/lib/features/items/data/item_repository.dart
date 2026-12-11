import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sitelog/core/db/app_database.dart';
import 'package:sitelog/core/network/api_client.dart';
import 'package:sitelog/features/items/data/item.dart';
import 'package:uuid/uuid.dart';

/// Items are read from the local DB (works offline) and synced incrementally
/// using the server's `updated_since` filter.
class ItemRepository {
  ItemRepository(this._api, this._db);

  final ApiClient _api;
  final AppDatabase _db;

  Stream<List<Item>> watchProjectItems(String projectId) {
    final q = _db.select(_db.cachedItems)..where((t) => t.projectId.equals(projectId));
    return q.watch().map(_parseAll);
  }

  Stream<Item?> watchItem(String id) {
    final q = _db.select(_db.cachedItems)..where((t) => t.id.equals(id));
    return q.watchSingleOrNull().map((r) => r == null ? null : _parse(r));
  }

  Stream<List<Item>> watchChildren(String parentId) {
    final q = _db.select(_db.cachedItems)
      ..where((t) => t.parentId.equals(parentId))
      ..orderBy([(t) => OrderingTerm(expression: t.sortOrder)]);
    return q.watch().map(_parseAll);
  }

  /// Pulls items changed since the last sync (or all, the first time).
  /// Returns how many items changed.
  Future<int> sync(String projectId, {bool full = false}) async {
    DateTime? since;
    if (!full) {
      final maxUpdated = _db.cachedItems.updatedAt.max();
      final row =
          await (_db.selectOnly(_db.cachedItems)
                ..addColumns([maxUpdated])
                ..where(_db.cachedItems.projectId.equals(projectId)))
              .getSingleOrNull();
      // Stored to the second: step back one so nothing on the boundary is missed.
      since = row?.read(maxUpdated)?.subtract(const Duration(seconds: 1));
    }
    final list = await _api.getAllPages(
      '/items/',
      query: {'project': projectId, 'updated_since': since?.toUtc().toIso8601String()},
    );
    await _upsertAll(list);
    return list.length;
  }

  Future<Item> create(Json body) async {
    // Client-side id: if the response is lost and the user retries, the server dedupes.
    final j = await _api.postJson('/items/', {'id': const Uuid().v4(), ...body});
    await _upsertAll([j]);
    return Item.fromJson(j);
  }

  Future<Item> edit(String id, Json changes) => _mutate(() => _api.patchJson('/items/$id/', changes));

  Future<Item> deactivate(String id, String reason) =>
      _mutate(() => _api.postJson('/items/$id/deactivate/', {'reason': reason}));

  Future<Item> activate(String id) => _mutate(() => _api.postJson('/items/$id/activate/'));

  Future<Item> setFlag(String id, String flag, String note) =>
      _mutate(() => _api.postJson('/items/$id/flag/', {'flag': flag, 'note': note}));

  Future<Item> _mutate(Future<Json> Function() call) async {
    final j = await call();
    await _upsertAll([j]);
    final item = Item.fromJson(j);
    // Progress of the parent and project may have changed; pull those too.
    await sync(item.projectId);
    return item;
  }

  Future<void> _upsertAll(List<Json> list) async {
    if (list.isEmpty) return;
    await _db.batch((b) {
      b.insertAllOnConflictUpdate(_db.cachedItems, [
        for (final j in list)
          CachedItemsCompanion.insert(
            id: j['id'] as String,
            projectId: j['project'] as String,
            parentId: Value(j['parent'] as String?),
            sortOrder: Value((j['sort_order'] as int?) ?? 0),
            json: jsonEncode(j),
            updatedAt: DateTime.tryParse((j['updated_at'] as String?) ?? '') ?? DateTime.now(),
          ),
      ]);
    });
  }

  static Item _parse(CachedItem r) => Item.fromJson(jsonDecode(r.json) as Json);

  static List<Item> _parseAll(List<CachedItem> rows) => [for (final r in rows) _parse(r)];
}

final itemRepositoryProvider = Provider<ItemRepository>(
  (ref) => ItemRepository(ref.watch(apiClientProvider), ref.watch(databaseProvider)),
);
