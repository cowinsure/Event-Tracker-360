import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sitelog/core/db/app_database.dart';
import 'package:sitelog/core/network/api_client.dart';
import 'package:sitelog/core/network/api_exception.dart';
import 'package:sitelog/features/items/data/item_repository.dart';

class MockApi extends Mock implements ApiClient {}

Json itemJson(String id, {String? parent, String updated = '2026-12-11T10:00:00Z', String status = 'not_started'}) => {
  'id': id,
  'project': 'p1',
  'parent': parent,
  'name': 'Item $id',
  'work_status': status,
  'flag': '',
  'is_active': true,
  'reported_progress': '0.00',
  'approved_progress': '0.00',
  'sort_order': 0,
  'updated_at': updated,
};

void main() {
  late AppDatabase db;
  late MockApi api;
  late ItemRepository repo;

  setUp(() {
    db = AppDatabase(DatabaseConnection(NativeDatabase.memory(), closeStreamsSynchronously: true));
    api = MockApi();
    repo = ItemRepository(api, db);
  });

  tearDown(() => db.close());

  test('first sync is full, later syncs ask only for changes since the newest item', () async {
    when(() => api.getAllPages('/items/', query: any(named: 'query')))
        .thenAnswer((_) async => [itemJson('a'), itemJson('b', parent: 'a', updated: '2026-12-11T11:30:00Z')]);

    expect(await repo.sync('p1'), 2);
    final first = verify(() => api.getAllPages('/items/', query: captureAny(named: 'query'))).captured.single as Map;
    expect(first['updated_since'], isNull);

    when(() => api.getAllPages('/items/', query: any(named: 'query')))
        .thenAnswer((_) async => [itemJson('a', status: 'completed', updated: '2026-12-11T12:00:00Z')]);
    await repo.sync('p1');
    final second = verify(() => api.getAllPages('/items/', query: captureAny(named: 'query'))).captured.single as Map;
    expect(DateTime.parse(second['updated_since'] as String).toUtc(), DateTime.utc(2026, 12, 11, 11, 29, 59));

    final items = await repo.watchProjectItems('p1').first;
    expect(items.map((i) => i.id), unorderedEquals(['a', 'b']));
    expect(items.firstWhere((i) => i.id == 'a').workStatus.api, 'completed');
    expect((await repo.watchChildren('a').first).single.id, 'b');
  });

  test('offline sync throws a NetworkException and keeps the cache', () async {
    when(() => api.getAllPages('/items/', query: any(named: 'query'))).thenAnswer((_) async => [itemJson('a')]);
    await repo.sync('p1');
    when(() => api.getAllPages('/items/', query: any(named: 'query'))).thenThrow(const NetworkException());

    await expectLater(repo.sync('p1'), throwsA(isA<NetworkException>()));
    expect(await repo.watchProjectItems('p1').first, hasLength(1));
  });
}
