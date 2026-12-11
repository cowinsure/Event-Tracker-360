import 'package:flutter_test/flutter_test.dart';
import 'package:sitelog/core/models/common.dart';
import 'package:sitelog/features/items/data/item.dart';
import 'package:sitelog/features/updates/ui/post_update_screen.dart';

Item leaf(WorkStatus status, {int children = 0}) => Item(
  id: 'i',
  projectId: 'p',
  name: 'Sofa',
  workStatus: status,
  flag: ItemFlag.none,
  isActive: true,
  reportedProgress: 0,
  approvedProgress: 0,
  updatedAt: DateTime(2026),
  childrenCount: children,
);

void main() {
  group('allowedStatusChoices mirrors the server rules', () {
    test('field agent cannot reopen a completed item or reset to not started', () {
      expect(allowedStatusChoices(leaf(WorkStatus.completed), ProjectRole.fieldAgent), [null]);
      expect(allowedStatusChoices(leaf(WorkStatus.inProgress), ProjectRole.fieldAgent), [null, WorkStatus.completed]);
    });

    test('team leader can reopen and reset', () {
      expect(allowedStatusChoices(leaf(WorkStatus.completed), ProjectRole.teamLeader), [
        null,
        WorkStatus.inProgress,
        WorkStatus.notStarted,
      ]);
    });

    test('master items with sub-items get no status choices', () {
      expect(allowedStatusChoices(leaf(WorkStatus.inProgress, children: 3), ProjectRole.admin), [null]);
    });
  });

  group('validatePost', () {
    test('empty post is refused', () {
      expect(validatePost(status: null, remark: ' ', photoCount: 0), isNotNull);
    });

    test('status change needs a remark; completion needs a photo', () {
      expect(validatePost(status: WorkStatus.inProgress, remark: '', photoCount: 2), contains('remark'));
      expect(validatePost(status: WorkStatus.completed, remark: 'done', photoCount: 0), contains('photo'));
      expect(validatePost(status: WorkStatus.completed, remark: 'done', photoCount: 1), isNull);
    });

    test('a photo alone is a valid hourly update', () {
      expect(validatePost(status: null, remark: '', photoCount: 1), isNull);
    });
  });
}
