import 'package:sitelog/core/models/common.dart';
import 'package:sitelog/core/network/api_client.dart';

/// Role in an event company (tenant).
enum CompanyRole {
  owner('owner', 'Owner'),
  admin('admin', 'Admin'),
  member('member', 'Member');

  const CompanyRole(this.api, this.label);

  final String api;
  final String label;

  static CompanyRole parse(Object? raw) => values.firstWhere((r) => r.api == raw, orElse: () => member);

  bool get canManage => this == owner || this == admin;
}

class Company {
  const Company({
    required this.id,
    required this.name,
    this.currency = '',
    this.phone = '',
    this.email = '',
    this.address = '',
    this.myRole,
  });

  factory Company.fromJson(Json j) => Company(
    id: j['id'] as String,
    name: (j['name'] as String?) ?? '',
    currency: (j['currency'] as String?) ?? '',
    phone: (j['phone'] as String?) ?? '',
    email: (j['email'] as String?) ?? '',
    address: (j['address'] as String?) ?? '',
    myRole: j['my_role'] == null ? null : CompanyRole.parse(j['my_role']),
  );

  final String id;
  final String name;
  final String currency;
  final String phone;
  final String email;
  final String address;
  final CompanyRole? myRole;
}

/// One of the signed-in user's own company memberships (from /auth/me/).
class MyMembership {
  const MyMembership({required this.company, required this.role, this.title = ''});

  factory MyMembership.fromJson(Json j) => MyMembership(
    company: Company.fromJson(j['tenant'] as Json),
    role: CompanyRole.parse(j['role']),
    title: (j['title'] as String?) ?? '',
  );

  final Company company;
  final CompanyRole role;
  final String title;
}

class Me {
  const Me({
    required this.id,
    required this.phone,
    required this.fullName,
    this.email = '',
    this.memberships = const [],
  });

  factory Me.fromJson(Json j) => Me(
    id: j['id'] as String,
    phone: (j['phone'] as String?) ?? '',
    fullName: (j['full_name'] as String?) ?? '',
    email: (j['email'] as String?) ?? '',
    memberships: [for (final m in (j['memberships'] as List? ?? const [])) MyMembership.fromJson(m as Json)],
  );

  final String id;
  final String phone;
  final String fullName;
  final String email;
  final List<MyMembership> memberships;

  bool get isStaff => memberships.isNotEmpty;

  UserMini get mini => UserMini(id: id, fullName: fullName, phone: phone);
}

/// A staff row of a company (owners/admins manage these).
class StaffMember {
  const StaffMember({
    required this.id,
    required this.user,
    required this.role,
    required this.isActive,
    this.title = '',
    this.disabledReason = '',
  });

  factory StaffMember.fromJson(Json j) => StaffMember(
    id: j['id'] as String,
    user: UserMini.fromJson(j['user'] as Json),
    role: CompanyRole.parse(j['role']),
    title: (j['title'] as String?) ?? '',
    isActive: (j['is_active'] as bool?) ?? true,
    disabledReason: (j['disabled_reason'] as String?) ?? '',
  );

  final String id;
  final UserMini user;
  final CompanyRole role;
  final String title;
  final bool isActive;
  final String disabledReason;
}
