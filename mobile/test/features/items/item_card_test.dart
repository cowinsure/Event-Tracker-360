import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitelog/core/models/common.dart';
import 'package:sitelog/core/theme/app_theme.dart';
import 'package:sitelog/features/items/data/item.dart';
import 'package:sitelog/features/items/ui/item_list_tab.dart';

Item make(
  String id,
  String name, {
  String? parent,
  WorkStatus status = WorkStatus.notStarted,
  ItemFlag flag = ItemFlag.none,
}) => Item(
  id: id,
  projectId: 'p',
  parentId: parent,
  name: name,
  workStatus: status,
  flag: flag,
  isActive: true,
  reportedProgress: 50,
  approvedProgress: 25,
  updatedAt: DateTime(2026),
  lastUpdateAt: DateTime.now(),
  childrenCount: parent == null ? 2 : 0,
  placement: 'Hall B',
);

Widget host(Widget child) => MaterialApp(
  theme: buildTheme(Brightness.light),
  home: Scaffold(body: child),
);

void main() {
  testWidgets('ItemCard shows status, flag and progress, and expands sub-items', (tester) async {
    Item? opened;
    final node = ItemNode(make('b', 'Photo booth', status: WorkStatus.inProgress, flag: ItemFlag.danger), [
      make('w', 'Board wall', parent: 'b', status: WorkStatus.completed),
      make('l', 'Lights', parent: 'b'),
    ]);
    await tester.pumpWidget(host(ItemCard(node: node, now: DateTime.now(), onOpen: (i) => opened = i)));

    expect(find.text('Photo booth'), findsOneWidget);
    expect(find.text('In progress'), findsOneWidget);
    expect(find.text('Danger'), findsOneWidget);
    expect(find.textContaining(RegExp(r'^25%')), findsOneWidget);
    expect(find.text('2 sub-items · 1 done'), findsOneWidget);
    expect(find.text('Lights'), findsNothing);

    await tester.tap(find.text('2 sub-items · 1 done'));
    await tester.pumpAndSettle();
    expect(find.text('Lights'), findsOneWidget);

    await tester.tap(find.text('Lights'));
    expect(opened?.id, 'l');
  });

  testWidgets('ItemCard is readable at 200% text size', (tester) async {
    final node = ItemNode(make('b', 'A very long item name for the main stage backdrop'), const []);
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.linear(2)),
        child: host(
          SingleChildScrollView(
            child: ItemCard(node: node, now: DateTime.now(), onOpen: (_) {}),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
  });
}
