import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sitelog/core/db/app_database.dart';
import 'package:sitelog/core/models/common.dart';
import 'package:sitelog/core/network/api_client.dart';
import 'package:sitelog/core/network/api_exception.dart';
import 'package:sitelog/core/storage/token_store.dart';
import 'package:sitelog/features/items/data/item_repository.dart';
import 'package:uuid/uuid.dart';

enum UploadState { queued, blocked }

/// A photo picked for a new update: [path] is a temporary file, [capturedInApp]
/// is false when it came from the gallery (the server flags those).
typedef DraftPhoto = ({String path, bool capturedInApp});

/// Bumped after each successful upload so open timelines and dashboards refetch.
class UploadCompletions extends Notifier<int> {
  @override
  int build() => 0;

  void bump() => state++;
}

final uploadCompletionsProvider = NotifierProvider<UploadCompletions, int>(UploadCompletions.new);

/// Outbox for progress updates. Everything is written to the local DB first;
/// this worker drains it whenever it can reach the server.
class UploadQueue {
  UploadQueue(this._ref, {Duration tick = const Duration(seconds: 30)}) {
    _timer = Timer.periodic(tick, (_) => unawaited(process()));
  }

  final Ref _ref;
  late final Timer _timer;
  bool _running = false;
  bool _runAgain = false;

  AppDatabase get _db => _ref.read(databaseProvider);

  void dispose() => _timer.cancel();

  Stream<List<PendingUpload>> watchAll() =>
      (_db.select(_db.pendingUploads)..orderBy([(t) => OrderingTerm(expression: t.createdAt)])).watch();

  Stream<List<PendingUpload>> watchForItem(String itemId) =>
      (_db.select(_db.pendingUploads)
            ..where((t) => t.itemId.equals(itemId))
            ..orderBy([(t) => OrderingTerm(expression: t.createdAt, mode: OrderingMode.desc)]))
          .watch();

  Future<int> pendingCount() async => (await _db.select(_db.pendingUploads).get()).length;

  /// Saves the post locally and starts uploading. Returns the update id.
  Future<String> enqueue({
    required String projectId,
    required String itemId,
    required String itemName,
    required String remark,
    required String statusTo,
    required ContentVisibility visibility,
    required List<DraftPhoto> photos,
  }) async {
    final id = const Uuid().v4();
    final dir = Directory(p.join((await getApplicationDocumentsDirectory()).path, 'pending_uploads'));
    await dir.create(recursive: true);
    final saved = <String>[];
    for (final (i, photo) in photos.indexed) {
      final ext = p.extension(photo.path).isEmpty ? '.jpg' : p.extension(photo.path);
      final dest = p.join(dir.path, '${id}_$i$ext');
      await File(photo.path).copy(dest);
      saved.add(dest);
    }
    await _db
        .into(_db.pendingUploads)
        .insert(
          PendingUploadsCompanion.insert(
            id: id,
            projectId: projectId,
            itemId: itemId,
            itemName: itemName,
            remark: remark,
            statusTo: statusTo,
            visibility: visibility.api,
            capturedAt: DateTime.now(),
            photoPaths: jsonEncode(saved),
            photosInApp: jsonEncode([for (final ph in photos) ph.capturedInApp]),
            state: UploadState.queued.name,
            createdAt: DateTime.now(),
          ),
        );
    unawaited(process());
    return id;
  }

  /// Sends queued posts oldest first. Safe to call any time; runs one at a time.
  Future<void> process() async {
    if (_running) {
      _runAgain = true;
      return;
    }
    if (await _ref.read(tokenStoreProvider).read() == null) return;
    _running = true;
    try {
      do {
        _runAgain = false;
        final now = DateTime.now();
        final rows =
            await (_db.select(_db.pendingUploads)
                  ..where((t) => t.state.equals(UploadState.queued.name))
                  ..orderBy([(t) => OrderingTerm(expression: t.createdAt)]))
                .get();
        for (final row in rows) {
          final next = row.nextAttemptAt;
          if (next != null && next.isAfter(now)) continue;
          final keepGoing = await _send(row);
          if (!keepGoing) break; // offline: the rest would fail too
        }
      } while (_runAgain);
    } finally {
      _running = false;
    }
  }

  /// Returns false when the failure means "stop for now" (no connection).
  Future<bool> _send(PendingUpload row) async {
    final paths = (jsonDecode(row.photoPaths) as List).cast<String>();
    final inApp = (jsonDecode(row.photosInApp) as List).cast<bool>();
    try {
      final form = FormData()
        ..fields.addAll([
          MapEntry('id', row.id),
          MapEntry('item', row.itemId),
          MapEntry('remark', row.remark),
          MapEntry('status_to', row.statusTo),
          MapEntry('visibility', row.visibility),
          MapEntry('captured_at', row.capturedAt.toUtc().toIso8601String()),
          for (final flag in inApp) MapEntry('photos_in_app', flag.toString()),
        ]);
      for (final path in paths) {
        form.files.add(
          MapEntry(
            'photos',
            await MultipartFile.fromFile(path, filename: p.basename(path), contentType: DioMediaType('image', 'jpeg')),
          ),
        );
      }
      await _ref.read(apiClientProvider).postForm('/updates/', form);
      await (_db.delete(_db.pendingUploads)..where((t) => t.id.equals(row.id))).go();
      await _deleteFiles(paths);
      _afterSuccess(row);
      return true;
    } on ApiException catch (e) {
      if (e.isTransient) {
        final attempts = row.attempts + 1;
        final wait = Duration(seconds: math.min(600, 10 * math.pow(2, math.min(attempts, 6)).toInt()));
        await _update(
          row.id,
          PendingUploadsCompanion(
            attempts: Value(attempts),
            lastError: Value(e.message),
            nextAttemptAt: Value(DateTime.now().add(wait)),
          ),
        );
        return false;
      }
      // The server refused it (e.g. item disabled meanwhile): needs a person to decide.
      await _update(
        row.id,
        PendingUploadsCompanion(state: Value(UploadState.blocked.name), lastError: Value(e.message)),
      );
      return true;
    } on FileSystemException catch (e) {
      await _update(
        row.id,
        PendingUploadsCompanion(
          state: Value(UploadState.blocked.name),
          lastError: Value('A photo file is missing on this phone (${e.path ?? 'unknown'}).'),
        ),
      );
      return true;
    }
  }

  void _afterSuccess(PendingUpload row) {
    _ref.read(uploadCompletionsProvider.notifier).bump();
    unawaited(
      _ref
          .read(itemRepositoryProvider)
          .sync(row.projectId)
          .then<void>(
            (_) {},
            onError: (Object e) {
              debugPrint('item sync after upload failed: $e');
            },
          ),
    );
  }

  /// Puts a blocked or waiting post back in line and tries now.
  Future<void> retry(String id) async {
    await _update(
      id,
      const PendingUploadsCompanion(state: Value('queued'), attempts: Value(0), nextAttemptAt: Value(null)),
    );
    unawaited(process());
  }

  /// Drops a post that will never go through. Its photos are deleted from the phone.
  Future<void> discard(String id) async {
    final row = await (_db.select(_db.pendingUploads)..where((t) => t.id.equals(id))).getSingleOrNull();
    if (row == null) return;
    await (_db.delete(_db.pendingUploads)..where((t) => t.id.equals(id))).go();
    await _deleteFiles((jsonDecode(row.photoPaths) as List).cast<String>());
  }

  Future<void> _update(String id, PendingUploadsCompanion values) =>
      (_db.update(_db.pendingUploads)..where((t) => t.id.equals(id))).write(values);

  static Future<void> _deleteFiles(List<String> paths) async {
    for (final path in paths) {
      final f = File(path);
      if (f.existsSync()) await f.delete();
    }
  }
}

final uploadQueueProvider = Provider<UploadQueue>((ref) {
  final queue = UploadQueue(ref);
  ref.onDispose(queue.dispose);
  return queue;
});

final pendingUploadsProvider = StreamProvider<List<PendingUpload>>((ref) => ref.watch(uploadQueueProvider).watchAll());

final itemPendingUploadsProvider = StreamProvider.family<List<PendingUpload>, String>(
  (ref, itemId) => ref.watch(uploadQueueProvider).watchForItem(itemId),
);
