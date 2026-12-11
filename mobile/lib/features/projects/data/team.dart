import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:sitelog/core/models/common.dart';
import 'package:sitelog/core/network/api_client.dart';

/// Roles that can be given on a project (backend ProjectRole).
enum MemberRole {
  teamLeader('team_leader', 'Team leader'),
  fieldAgent('field_agent', 'Field agent (BP)'),
  client('client', 'Client'),
  organizer('organizer', 'Event organizer');

  const MemberRole(this.api, this.label);

  final String api;
  final String label;

  static MemberRole parse(Object? raw) => values.firstWhere((r) => r.api == raw, orElse: () => fieldAgent);

  bool get isExternal => this == client || this == organizer;
}

class ProjectMember {
  const ProjectMember({
    required this.id,
    required this.user,
    required this.role,
    required this.isActive,
    this.disabledReason = '',
  });

  factory ProjectMember.fromJson(Json j) => ProjectMember(
    id: j['id'] as String,
    user: UserMini.fromJson(j['user'] as Json),
    role: MemberRole.parse(j['role']),
    isActive: (j['is_active'] as bool?) ?? true,
    disabledReason: (j['disabled_reason'] as String?) ?? '',
  );

  final String id;
  final UserMini user;
  final MemberRole role;
  final bool isActive;
  final String disabledReason;
}

enum ContactSide {
  executioner('executioner', 'Our team'),
  client('client', 'Client'),
  organizer('organizer', 'Organizer'),
  vendor('vendor', 'Vendor');

  const ContactSide(this.api, this.label);

  final String api;
  final String label;

  static ContactSide parse(Object? raw) => values.firstWhere((s) => s.api == raw, orElse: () => vendor);
}

/// A person from the company directory.
class Person {
  const Person({required this.id, required this.fullName, this.phone = '', this.whatsapp = '', this.designation = ''});

  factory Person.fromJson(Json j) => Person(
    id: j['id'] as String,
    fullName: (j['full_name'] as String?) ?? '',
    phone: (j['phone'] as String?) ?? '',
    whatsapp: (j['whatsapp_number'] as String?) ?? '',
    designation: (j['designation'] as String?) ?? '',
  );

  final String id;
  final String fullName;
  final String phone;
  final String whatsapp;
  final String designation;

  UserMini get mini => UserMini(id: id, fullName: fullName, phone: phone);
}

class ProjectContact {
  const ProjectContact({
    required this.id,
    required this.person,
    required this.side,
    this.roleLabel = '',
    this.isPrimary = false,
    this.visibleToClient = true,
  });

  factory ProjectContact.fromJson(Json j) => ProjectContact(
    id: j['id'] as String,
    person: Person.fromJson(j['person_detail'] as Json),
    side: ContactSide.parse(j['side']),
    roleLabel: (j['role_label'] as String?) ?? '',
    isPrimary: (j['is_primary'] as bool?) ?? false,
    visibleToClient: (j['visible_to_client'] as bool?) ?? true,
  );

  final String id;
  final Person person;
  final ContactSide side;
  final String roleLabel;
  final bool isPrimary;
  final bool visibleToClient;
}

class TeamRepository {
  TeamRepository(this._api);

  final ApiClient _api;

  Future<List<ProjectMember>> members(String projectId) async {
    final list = (await _api.getList('/projects/$projectId/members/')).map(ProjectMember.fromJson).toList()
      ..sort((a, b) {
        if (a.isActive != b.isActive) return a.isActive ? -1 : 1;
        final r = a.role.index.compareTo(b.role.index);
        return r != 0 ? r : a.user.fullName.toLowerCase().compareTo(b.user.fullName.toLowerCase());
      });
    return list;
  }

  /// Invite by phone. New phones need a temporary password.
  Future<void> addMember(
    String projectId, {
    required String phone,
    required String fullName,
    required MemberRole role,
    String password = '',
  }) => _api.postJson('/projects/$projectId/members/', {
    'phone': phone.trim(),
    'full_name': fullName.trim(),
    'role': role.api,
    if (password.isNotEmpty) 'password': password,
  });

  Future<void> setMemberActive(String projectId, String membershipId, {required bool active, String reason = ''}) =>
      _api.postJson(
        '/projects/$projectId/members/$membershipId/${active ? 'enable' : 'disable'}/',
        active ? null : {'reason': reason},
      );

  Future<List<ProjectContact>> contacts(String projectId) async {
    return (await _api.getList('/projects/$projectId/contacts/')).map(ProjectContact.fromJson).toList();
  }

  Future<void> addContact(
    String projectId, {
    required String personId,
    required ContactSide side,
    String roleLabel = '',
    bool visibleToClient = true,
  }) => _api.postJson('/projects/$projectId/contacts/', {
    'person': personId,
    'side': side.api,
    'role_label': roleLabel.trim(),
    'visible_to_client': visibleToClient,
  });

  Future<void> removeContact(String projectId, String contactId) =>
      _api.postJson('/projects/$projectId/contacts/$contactId/remove/');

  /// [companyId]: the project's company (its directory), not necessarily the selected one.
  Future<List<Person>> people({String search = '', String? companyId}) async {
    final j = await _api.getJson('/people/', query: {'search': search, 'page_size': 50}, companyId: companyId);
    return [for (final p in (j['results'] as List)) Person.fromJson(p as Json)];
  }

  Future<Person> addPerson({
    required String fullName,
    String phone = '',
    String designation = '',
    String? companyId,
  }) async => Person.fromJson(
    await _api.postJson('/people/', {
      'full_name': fullName.trim(),
      if (phone.trim().isNotEmpty) 'phone': phone.trim(),
      if (designation.trim().isNotEmpty) 'designation': designation.trim(),
    }, companyId),
  );
}

final teamRepositoryProvider = Provider<TeamRepository>((ref) => TeamRepository(ref.watch(apiClientProvider)));

final projectMembersProvider = FutureProvider.autoDispose.family<List<ProjectMember>, String>(
  (ref, projectId) => ref.watch(teamRepositoryProvider).members(projectId),
);

final projectContactsProvider = FutureProvider.autoDispose.family<List<ProjectContact>, String>(
  (ref, projectId) => ref.watch(teamRepositoryProvider).contacts(projectId),
);
