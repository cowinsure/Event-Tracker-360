import 'package:sitelog/core/models/common.dart';
import 'package:sitelog/core/network/api_client.dart';

class Project {
  const Project({
    required this.id,
    required this.name,
    required this.status,
    required this.myRole,
    required this.reportedProgress,
    required this.approvedProgress,
    required this.raw,
    this.tenantName = '',
    this.code = '',
    this.clientName,
    this.venueName = '',
    this.venueAddress = '',
    this.venueAccessNotes = '',
    this.startAt,
    this.endAt,
  });

  factory Project.fromJson(Json j) => Project(
    id: j['id'] as String,
    name: j['name'] as String,
    status: (j['status'] as String?) ?? 'draft',
    myRole: ProjectRole.parse(j['my_role']),
    reportedProgress: parseDecimal(j['reported_progress']),
    approvedProgress: parseDecimal(j['approved_progress']),
    tenantName: (j['tenant_name'] as String?) ?? '',
    code: (j['code'] as String?) ?? '',
    clientName: (j['client_organization_detail'] as Json?)?['name'] as String?,
    venueName: (j['venue_name'] as String?) ?? '',
    venueAddress: (j['venue_address'] as String?) ?? '',
    venueAccessNotes: (j['venue_access_notes'] as String?) ?? '',
    startAt: parseDate(j['start_at']),
    endAt: parseDate(j['end_at']),
    raw: j,
  );

  final String id;
  final String name;
  final String status;
  final ProjectRole myRole;
  final double reportedProgress;
  final double approvedProgress;
  final String tenantName;
  final String code;
  final String? clientName;
  final String venueName;
  final String venueAddress;
  final String venueAccessNotes;
  final DateTime? startAt;
  final DateTime? endAt;
  final Json raw;

  String get statusLabel => switch (status) {
    'draft' => 'Draft',
    'active' => 'Active',
    'on_hold' => 'On hold',
    'completed' => 'Completed',
    'cancelled' => 'Cancelled',
    _ => status,
  };
}

class ProjectDashboard {
  const ProjectDashboard({
    required this.reported,
    required this.approved,
    required this.masterTotal,
    required this.byStatus,
    required this.subTotal,
    required this.subCompleted,
    required this.flagged,
    required this.pendingApprovals,
    required this.inactiveItems,
    required this.staleMasterItems,
  });

  factory ProjectDashboard.fromJson(Json j) {
    final masters = j['master_items'] as Json;
    final subs = j['sub_items'] as Json;
    final flagged = (j['flagged'] as Json).map((k, v) => MapEntry(ItemFlag.parse(k), v as int));
    final progress = j['progress'] as Json;
    return ProjectDashboard(
      reported: parseDecimal(progress['reported']),
      approved: parseDecimal(progress['approved']),
      masterTotal: masters['total'] as int,
      byStatus: (masters['by_status'] as Json).map((k, v) => MapEntry(WorkStatus.parse(k), v as int)),
      subTotal: subs['total'] as int,
      subCompleted: subs['completed'] as int,
      flagged: flagged,
      pendingApprovals: j['pending_approvals'] as int,
      inactiveItems: j['inactive_items'] as int,
      staleMasterItems: j['stale_master_items'] as int?,
    );
  }

  final double reported;
  final double approved;
  final int masterTotal;
  final Map<WorkStatus, int> byStatus;
  final int subTotal;
  final int subCompleted;
  final Map<ItemFlag, int> flagged;
  final int pendingApprovals;
  final int inactiveItems;
  final int? staleMasterItems;

  int get flaggedTotal => flagged.values.fold(0, (a, b) => a + b);
}
