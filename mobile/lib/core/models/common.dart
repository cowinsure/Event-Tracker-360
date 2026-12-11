import 'package:sitelog/core/network/api_client.dart';

/// Roles a user can have on a project (see backend projects/access.py).
enum ProjectRole {
  admin('Admin'),
  teamLeader('Team leader'),
  fieldAgent('Field agent'),
  client('Client'),
  organizer('Organizer'),
  unknown('Viewer');

  const ProjectRole(this.label);

  final String label;

  static ProjectRole parse(Object? raw) => switch (raw) {
    'admin' => admin,
    'team_leader' => teamLeader,
    'field_agent' => fieldAgent,
    'client' => client,
    'organizer' => organizer,
    _ => unknown,
  };

  bool get canManage => this == admin || this == teamLeader;

  bool get isInternal => canManage || this == fieldAgent;

  bool get canComment => isInternal || this == client;
}

enum WorkStatus {
  notStarted('not_started', 'Not started'),
  inProgress('in_progress', 'In progress'),
  submitted('submitted', 'Awaiting approval'),
  completed('completed', 'Completed');

  const WorkStatus(this.api, this.label);

  final String api;
  final String label;

  static WorkStatus parse(Object? raw) => values.firstWhere((s) => s.api == raw, orElse: () => WorkStatus.notStarted);
}

enum ItemFlag {
  none('', 'No flag'),
  warning('warning', 'Warning'),
  danger('danger', 'Danger'),
  highPriority('high_priority', 'High priority');

  const ItemFlag(this.api, this.label);

  final String api;
  final String label;

  static ItemFlag parse(Object? raw) => values.firstWhere((f) => f.api == (raw ?? ''), orElse: () => none);
}

enum ContentVisibility {
  shared('shared'),
  internal('internal');

  const ContentVisibility(this.api);

  final String api;

  static ContentVisibility parse(Object? raw) => raw == 'internal' ? internal : shared;
}

class UserMini {
  const UserMini({required this.id, required this.fullName, this.avatar, this.phone});

  factory UserMini.fromJson(Json j) => UserMini(
    id: j['id'] as String,
    fullName: (j['full_name'] as String?) ?? '',
    avatar: j['avatar'] as String?,
    phone: j['phone'] as String?,
  );

  final String id;
  final String fullName;
  final String? avatar;
  final String? phone;

  String get initials {
    final parts = fullName.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    return (parts.first[0] + (parts.length > 1 ? parts.last[0] : '')).toUpperCase();
  }
}

double parseDecimal(Object? raw) => switch (raw) {
  final num n => n.toDouble(),
  final String s => double.tryParse(s) ?? 0,
  _ => 0,
};

double? parseDecimalOrNull(Object? raw) => raw == null ? null : parseDecimal(raw);

DateTime? parseDate(Object? raw) => raw is String ? DateTime.tryParse(raw)?.toLocal() : null;
