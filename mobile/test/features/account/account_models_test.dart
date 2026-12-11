import 'package:flutter_test/flutter_test.dart';
import 'package:sitelog/features/account/data/account_models.dart';
import 'package:sitelog/features/notifications/data/notifications.dart';
import 'package:sitelog/features/projects/data/team.dart';

void main() {
  test('Me reads companies and roles from /auth/me/', () {
    final me = Me.fromJson({
      'id': 'u1',
      'phone': '+15550000001',
      'full_name': 'Olivia Owner',
      'email': null,
      'memberships': [
        {
          'id': 'm1',
          'tenant': {'id': 'c1', 'name': 'Demo Event Works', 'currency': 'BDT'},
          'role': 'owner',
          'title': '',
        },
      ],
    });
    expect(me.isStaff, isTrue);
    expect(me.email, '');
    expect(me.memberships.single.company.name, 'Demo Event Works');
    expect(me.memberships.single.role, CompanyRole.owner);
    expect(me.memberships.single.role.canManage, isTrue);
    expect(CompanyRole.parse('member').canManage, isFalse);
  });

  test('a user with no company is not staff', () {
    final me = Me.fromJson({'id': 'u4', 'phone': '+1', 'full_name': 'Chris Client', 'memberships': <Object>[]});
    expect(me.isStaff, isFalse);
  });

  test('notifications open the item, else the project', () {
    AppNotification n(Map<String, Object?> data, {String? project}) => AppNotification.fromJson({
      'id': 'n',
      'kind': 'approval_requested',
      'title': 't',
      'body': '',
      'project': project,
      'data': data,
      'read_at': null,
      'created_at': '2026-12-01T10:00:00Z',
    });
    expect(n({'item_id': 'i1'}, project: 'p1').route, '/projects/p1/items/i1');
    expect(n({}, project: 'p1').route, '/projects/p1');
    expect(n({}).route, isNull);
    expect(n({}).isUnread, isTrue);
    expect(n({}).markedRead().isUnread, isFalse);
  });

  test('project member and contact JSON', () {
    final m = ProjectMember.fromJson({
      'id': 'pm',
      'user': {'id': 'u3', 'full_name': 'Farah Field', 'phone': '+15550000003'},
      'role': 'field_agent',
      'is_active': false,
      'disabled_reason': 'Moved to another site',
    });
    expect(m.role, MemberRole.fieldAgent);
    expect(m.role.isExternal, isFalse);
    expect(m.isActive, isFalse);

    final c = ProjectContact.fromJson({
      'id': 'pc',
      'person': 'x',
      'person_detail': {'id': 'x', 'full_name': 'Hall 4 Electric', 'phone': '+1555', 'whatsapp_number': ''},
      'side': 'vendor',
      'role_label': 'Electrician',
      'is_primary': false,
      'visible_to_client': false,
    });
    expect(c.side, ContactSide.vendor);
    expect(c.visibleToClient, isFalse);
    expect(c.person.fullName, 'Hall 4 Electric');
  });
}
