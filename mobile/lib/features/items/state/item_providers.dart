import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:sitelog/features/items/data/item.dart';
import 'package:sitelog/features/items/data/item_repository.dart';

final projectItemsProvider = StreamProvider.family<List<Item>, String>(
  (ref, projectId) => ref.watch(itemRepositoryProvider).watchProjectItems(projectId),
);

final itemTreeProvider = Provider.family<AsyncValue<List<ItemNode>>, String>(
  (ref, projectId) => ref.watch(projectItemsProvider(projectId)).whenData(buildItemTree),
);

final itemProvider = StreamProvider.family<Item?, String>((ref, id) => ref.watch(itemRepositoryProvider).watchItem(id));

final itemChildrenProvider = StreamProvider.family<List<Item>, String>(
  (ref, id) => ref.watch(itemRepositoryProvider).watchChildren(id),
);

/// Incremental sync of a project's items. Error = offline, cached items still show.
final itemSyncProvider = FutureProvider.autoDispose.family<int, String>(
  (ref, projectId) => ref.watch(itemRepositoryProvider).sync(projectId),
);

/// Item list filter chosen on the Items tab.
enum ItemFilter { all, attention, open, awaiting, done }

class ItemListFilter {
  const ItemListFilter({this.filter = ItemFilter.all, this.query = '', this.showDisabled = false});

  final ItemFilter filter;
  final String query;
  final bool showDisabled;

  ItemListFilter copyWith({ItemFilter? filter, String? query, bool? showDisabled}) => ItemListFilter(
    filter: filter ?? this.filter,
    query: query ?? this.query,
    showDisabled: showDisabled ?? this.showDisabled,
  );
}
