import 'package:flutter_test/flutter_test.dart';
import 'package:sitelog/core/models/common.dart';
import 'package:sitelog/features/items/data/item.dart';
import 'package:sitelog/features/items/state/item_providers.dart';
import 'package:sitelog/features/items/ui/item_list_tab.dart';

Item item(
  String id, {
  String? parent,
  WorkStatus status = WorkStatus.notStarted,
  ItemFlag flag = ItemFlag.none,
  bool active = true,
  int order = 0,
  int children = 0,
  DateTime? lastUpdate,
  String placement = '',
}) => Item(
  id: id,
  projectId: 'p',
  parentId: parent,
  name: 'Item $id',
  workStatus: status,
  flag: flag,
  isActive: active,
  reportedProgress: 0,
  approvedProgress: 0,
  updatedAt: DateTime(2026),
  sortOrder: order,
  childrenCount: children,
  lastUpdateAt: lastUpdate,
  placement: placement,
);

void main() {
  final now = DateTime(2026, 12, 11, 12);

  test('Item.fromJson reads DRF decimals and nulls', () {
    final i = Item.fromJson({
      'id': 'a',
      'project': 'p',
      'parent': null,
      'name': 'Stage',
      'quantity': '12.50',
      'weight': '3.00',
      'cost': null,
      'work_status': 'submitted',
      'flag': 'high_priority',
      'is_active': true,
      'reported_progress': '100.00',
      'approved_progress': '0.00',
      'children_count': 2,
      'updated_at': '2026-12-11T10:00:00Z',
    });
    expect(i.quantity, 12.5);
    expect(i.weight, 3);
    expect(i.cost, isNull);
    expect(i.workStatus, WorkStatus.submitted);
    expect(i.flag, ItemFlag.highPriority);
    expect(i.statusIsDerived, isTrue);
  });

  test('buildItemTree nests sub-items and puts disabled items last', () {
    final tree = buildItemTree([
      item('b', order: 1),
      item('a', order: 2),
      item('x', active: false),
      item('a2', parent: 'a', order: 2),
      item('a1', parent: 'a', order: 1),
    ]);
    expect(tree.map((n) => n.item.id), ['b', 'a', 'x']);
    expect(tree[1].children.map((c) => c.id), ['a1', 'a2']);
  });

  test('stale = open leaf with no update for 2 hours', () {
    expect(
      item('a', status: WorkStatus.inProgress, lastUpdate: now.subtract(const Duration(hours: 3))).isStale(now),
      isTrue,
    );
    expect(
      item('a', status: WorkStatus.inProgress, lastUpdate: now.subtract(const Duration(minutes: 30))).isStale(now),
      isFalse,
    );
    expect(item('a', status: WorkStatus.completed).isStale(now), isFalse);
    expect(item('a', children: 2).isStale(now), isFalse, reason: 'master status is derived');
  });

  group('filterItemTree', () {
    final tree = buildItemTree([
      item('booth', status: WorkStatus.inProgress, children: 2, lastUpdate: now, placement: 'Hall B'),
      item('wall', parent: 'booth', status: WorkStatus.submitted, lastUpdate: now),
      item('lights', parent: 'booth', flag: ItemFlag.danger, lastUpdate: now),
      item('stage', status: WorkStatus.completed),
      item('old', active: false),
    ]);

    List<String> ids(ItemListFilter f) => filterItemTree(tree, f, now).map((n) => n.item.id).toList();

    test('hides disabled items unless asked', () {
      expect(ids(const ItemListFilter()), ['booth', 'stage']);
      expect(ids(const ItemListFilter(showDisabled: true)), ['booth', 'stage', 'old']);
    });

    test('attention and awaiting look into sub-items', () {
      expect(ids(const ItemListFilter(filter: ItemFilter.attention)), ['booth']);
      expect(ids(const ItemListFilter(filter: ItemFilter.awaiting)), ['booth']);
      expect(ids(const ItemListFilter(filter: ItemFilter.done)), ['stage']);
    });

    test('search matches names, placement and sub-items', () {
      expect(ids(const ItemListFilter(query: 'hall b')), ['booth']);
      expect(ids(const ItemListFilter(query: 'lights')), ['booth']);
      expect(ids(const ItemListFilter(query: 'nothing')), isEmpty);
    });
  });
}
