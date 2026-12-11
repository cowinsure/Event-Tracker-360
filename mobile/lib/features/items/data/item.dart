import 'package:sitelog/core/models/common.dart';
import 'package:sitelog/core/network/api_client.dart';

class Item {
  const Item({
    required this.id,
    required this.projectId,
    required this.name,
    required this.workStatus,
    required this.flag,
    required this.isActive,
    required this.reportedProgress,
    required this.approvedProgress,
    required this.updatedAt,
    this.parentId,
    this.scope = '',
    this.description = '',
    this.designImage,
    this.estimatedHours,
    this.placement = '',
    this.quantity = 1,
    this.unit = 'pcs',
    this.weight = 1,
    this.cost,
    this.directions = '',
    this.sortOrder = 0,
    this.flagNote = '',
    this.disabledReason = '',
    this.lastUpdateAt,
    this.childrenCount = 0,
  });

  factory Item.fromJson(Json j) => Item(
    id: j['id'] as String,
    projectId: j['project'] as String,
    parentId: j['parent'] as String?,
    name: j['name'] as String,
    scope: (j['scope'] as String?) ?? '',
    description: (j['description'] as String?) ?? '',
    designImage: j['design_image'] as String?,
    estimatedHours: parseDecimalOrNull(j['estimated_hours']),
    placement: (j['placement'] as String?) ?? '',
    quantity: parseDecimal(j['quantity']),
    unit: (j['unit'] as String?) ?? '',
    weight: parseDecimal(j['weight']),
    cost: parseDecimalOrNull(j['cost']),
    directions: (j['directions'] as String?) ?? '',
    sortOrder: (j['sort_order'] as int?) ?? 0,
    workStatus: WorkStatus.parse(j['work_status']),
    flag: ItemFlag.parse(j['flag']),
    flagNote: (j['flag_note'] as String?) ?? '',
    isActive: (j['is_active'] as bool?) ?? true,
    disabledReason: (j['disabled_reason'] as String?) ?? '',
    reportedProgress: parseDecimal(j['reported_progress']),
    approvedProgress: parseDecimal(j['approved_progress']),
    lastUpdateAt: parseDate(j['last_update_at']),
    childrenCount: (j['children_count'] as int?) ?? 0,
    updatedAt: parseDate(j['updated_at']) ?? DateTime.now(),
  );

  final String id;
  final String projectId;
  final String? parentId;
  final String name;
  final String scope;
  final String description;
  final String? designImage;
  final double? estimatedHours;
  final String placement;
  final double quantity;
  final String unit;
  final double weight;
  final double? cost;
  final String directions;
  final int sortOrder;
  final WorkStatus workStatus;
  final ItemFlag flag;
  final String flagNote;
  final bool isActive;
  final String disabledReason;
  final double reportedProgress;
  final double approvedProgress;
  final DateTime? lastUpdateAt;
  final int childrenCount;
  final DateTime updatedAt;

  bool get isMaster => parentId == null;

  /// A master item with active sub-items: its status is derived, not set.
  bool get statusIsDerived => isMaster && childrenCount > 0;

  /// No update for [threshold] while work is open: the team leader should chase it.
  bool isStale(DateTime now, {Duration threshold = const Duration(hours: 2)}) {
    if (!isActive || workStatus == WorkStatus.completed || statusIsDerived) return false;
    final last = lastUpdateAt;
    return last == null || now.difference(last) > threshold;
  }
}

/// A master item with its sub-items, as shown in the item list.
class ItemNode {
  const ItemNode(this.item, this.children);

  final Item item;
  final List<Item> children;
}

/// Groups a flat item list into master items with their sub-items, preserving order.
List<ItemNode> buildItemTree(List<Item> items) {
  final byParent = <String, List<Item>>{};
  final masters = <Item>[];
  for (final item in items) {
    final parent = item.parentId;
    if (parent == null) {
      masters.add(item);
    } else {
      (byParent[parent] ??= []).add(item);
    }
  }
  int order(Item a, Item b) {
    final active = (a.isActive ? 0 : 1).compareTo(b.isActive ? 0 : 1);
    return active != 0 ? active : a.sortOrder.compareTo(b.sortOrder);
  }

  masters.sort(order);
  return [for (final m in masters) ItemNode(m, (byParent[m.id] ?? <Item>[])..sort(order))];
}
