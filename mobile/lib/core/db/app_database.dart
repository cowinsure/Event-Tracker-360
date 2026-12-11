import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

part 'app_database.g.dart';

/// Projects the user can open, cached as API JSON for offline viewing.
class CachedProjects extends Table {
  TextColumn get id => text()();
  TextColumn get json => text()();
  DateTimeColumn get syncedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Items of every opened project. The UI reads items from here; sync writes here.
class CachedItems extends Table {
  TextColumn get id => text()();
  TextColumn get projectId => text()();
  TextColumn get parentId => text().nullable()();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  TextColumn get json => text()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Outbox: progress posts waiting to reach the server. Photos are copied into
/// app storage first, so nothing is lost if the app is closed or the phone restarts.
class PendingUploads extends Table {
  TextColumn get id => text()(); // also the server-side update id (idempotency)
  TextColumn get projectId => text()();
  TextColumn get itemId => text()();
  TextColumn get itemName => text()();
  TextColumn get remark => text()();
  TextColumn get statusTo => text()();
  TextColumn get visibility => text()();
  DateTimeColumn get capturedAt => dateTime()();
  TextColumn get photoPaths => text()(); // JSON list of absolute paths
  TextColumn get photosInApp => text()(); // JSON list of bools
  TextColumn get state => text()(); // queued | blocked
  IntColumn get attempts => integer().withDefault(const Constant(0))();
  TextColumn get lastError => text().nullable()();
  DateTimeColumn get nextAttemptAt => dateTime().nullable()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

@DriftDatabase(tables: [CachedProjects, CachedItems, PendingUploads])
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor]) : super(executor ?? driftDatabase(name: 'sitelog'));

  @override
  int get schemaVersion => 1;

  /// Sign-out: remove everything that belongs to the user.
  Future<void> clearUserData() => transaction(() async {
    await delete(cachedProjects).go();
    await delete(cachedItems).go();
    await delete(pendingUploads).go();
  });
}

final databaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase();
  ref.onDispose(db.close);
  return db;
});
