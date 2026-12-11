// Renders the main screens with demo data to PNGs, for eyeballing the design
// without a device. Real fonts (Roboto + Material icons from the Flutter SDK).
//
//   flutter test test/preview --dart-define=PREVIEW=true
//
// Writes build/preview/<screen>_<light|dark>.png.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sitelog/app/router.dart';
import 'package:sitelog/core/config/app_config.dart';
import 'package:sitelog/core/models/common.dart';
import 'package:sitelog/core/theme/app_theme.dart';
import 'package:sitelog/core/ui/glass.dart';
import 'package:sitelog/features/account/data/account_models.dart';
import 'package:sitelog/features/account/state/account_providers.dart';
import 'package:sitelog/features/auth/state/auth_controller.dart';
import 'package:sitelog/features/items/data/item.dart';
import 'package:sitelog/features/items/state/item_providers.dart';
import 'package:sitelog/features/notifications/data/notifications.dart';
import 'package:sitelog/features/projects/data/project.dart';
import 'package:sitelog/features/projects/data/team.dart';
import 'package:sitelog/features/projects/state/project_providers.dart';
import 'package:sitelog/features/updates/data/upload_queue.dart';

const _enabled = bool.fromEnvironment('PREVIEW');

class _SignedIn extends AuthController {
  @override
  AuthState build() => const SignedIn(fullName: 'Tariq Leader');
}

class _SignedOut extends AuthController {
  @override
  AuthState build() => const SignedOut();
}

class _Inbox extends NotificationsController {
  @override
  Future<List<AppNotification>> build() async => _notifications;
}

final _now = DateTime.now();

Project _project(
  String id,
  String name,
  String status,
  double rep,
  double app, {
  String client = '',
  String venue = '',
  int startDays = 0,
}) => Project.fromJson({
  'id': id,
  'tenant': 'c1',
  'name': name,
  'status': status,
  'my_role': 'team_leader',
  'reported_progress': rep,
  'approved_progress': app,
  'client_organization_detail': client.isEmpty ? null : {'name': client},
  'venue_name': venue,
  'venue_access_notes': 'Loading bay at Gate 3 · passes from the organizer desk',
  'start_at': _now.add(Duration(days: startDays)).toIso8601String(),
  'end_at': _now.add(Duration(days: startDays + 3)).toIso8601String(),
});

final _projects = [
  _project('p1', 'Acme Pavilion – City Trade Fair', 'active', 62, 48, client: 'Acme Foods', venue: 'ICCB Hall 4'),
  _project(
    'p2',
    'Nova Mobile launch stage',
    'active',
    30,
    30,
    client: 'Nova Telecom',
    venue: 'Radisson Ballroom',
    startDays: 2,
  ),
  _project('p3', 'Green Expo booths', 'draft', 0, 0, client: 'GreenCo', venue: 'BICC', startDays: 12),
  _project('p4', 'Winter Fest arch & branding', 'on_hold', 20, 10, venue: 'Hatirjheel', startDays: -3),
  _project('p5', 'Bank Asia AGM backdrop', 'completed', 100, 100, client: 'Bank Asia', startDays: -20),
];

Item _item(
  String id,
  String name,
  WorkStatus s,
  double rep,
  double app, {
  String? parent,
  ItemFlag flag = ItemFlag.none,
  String placement = '',
  int kids = 0,
  int hoursAgo = 1,
}) => Item(
  id: id,
  projectId: 'p1',
  parentId: parent,
  name: name,
  workStatus: s,
  flag: flag,
  isActive: true,
  reportedProgress: rep,
  approvedProgress: app,
  updatedAt: _now,
  lastUpdateAt: _now.subtract(Duration(hours: hoursAgo)),
  childrenCount: kids,
  placement: placement,
  unit: 'set',
);

final _items = [
  _item('i1', 'Photo booth', WorkStatus.inProgress, 62, 37.5, placement: 'Hall B, stall 12', kids: 3),
  _item('i1a', 'Board wall 10x10 ft', WorkStatus.completed, 100, 100, parent: 'i1'),
  _item('i1b', 'PVC print', WorkStatus.submitted, 100, 0, parent: 'i1'),
  _item('i1c', 'Lights', WorkStatus.notStarted, 0, 0, parent: 'i1'),
  _item(
    'i2',
    'Main stage 40x20 ft',
    WorkStatus.inProgress,
    40,
    40,
    placement: 'Centre',
    flag: ItemFlag.warning,
    hoursAgo: 3,
  ),
  _item('i3', 'Entrance arch', WorkStatus.submitted, 100, 60, placement: 'Gate 1'),
  _item(
    'i4',
    'Street branding banners',
    WorkStatus.notStarted,
    0,
    0,
    placement: 'Approach road',
    flag: ItemFlag.highPriority,
  ),
  _item('i5', 'Brand cutouts', WorkStatus.completed, 100, 100, placement: 'Lobby'),
];

final _me = Me.fromJson({
  'id': 'u2',
  'phone': '+15550000002',
  'full_name': 'Tariq Leader',
  'email': 'tariq@example.com',
  'memberships': [
    {
      'tenant': {'id': 'c1', 'name': 'Demo Event Works', 'currency': 'BDT'},
      'role': 'admin',
      'title': 'Project manager',
    },
  ],
});

UserMini _u(String id, String name, String phone) => UserMini(id: id, fullName: name, phone: phone);

final _staff = [
  StaffMember(id: 's1', user: _u('u1', 'Olivia Owner', '+15550000001'), role: CompanyRole.owner, isActive: true),
  StaffMember(
    id: 's2',
    user: _u('u2', 'Tariq Leader', '+15550000002'),
    role: CompanyRole.admin,
    isActive: true,
    title: 'Project manager',
  ),
  StaffMember(
    id: 's3',
    user: _u('u3', 'Farah Field', '+15550000003'),
    role: CompanyRole.member,
    isActive: true,
    title: 'Site supervisor',
  ),
  StaffMember(
    id: 's4',
    user: _u('u5', 'Rafi Rigger', '+15550000005'),
    role: CompanyRole.member,
    isActive: true,
    title: 'Rigger',
  ),
  StaffMember(
    id: 's5',
    user: _u('u6', 'Sam Former', '+15550000006'),
    role: CompanyRole.member,
    isActive: false,
    disabledReason: 'Left the company',
  ),
];

final _members = [
  ProjectMember(id: 'm1', user: _u('u2', 'Tariq Leader', '+15550000002'), role: MemberRole.teamLeader, isActive: true),
  ProjectMember(id: 'm2', user: _u('u3', 'Farah Field', '+15550000003'), role: MemberRole.fieldAgent, isActive: true),
  ProjectMember(id: 'm3', user: _u('u5', 'Rafi Rigger', '+15550000005'), role: MemberRole.fieldAgent, isActive: true),
  ProjectMember(id: 'm4', user: _u('u4', 'Chris Client', '+15550000004'), role: MemberRole.client, isActive: true),
];

final _contacts = [
  const ProjectContact(
    id: 'k1',
    person: Person(id: 'x1', fullName: 'Farah Field', phone: '+15550000003', designation: 'Site supervisor'),
    side: ContactSide.executioner,
    roleLabel: 'Site lead',
    isPrimary: true,
  ),
  const ProjectContact(
    id: 'k2',
    person: Person(id: 'x2', fullName: 'Chris Client', phone: '+15550000004'),
    side: ContactSide.client,
    roleLabel: 'Brand manager',
  ),
  const ProjectContact(
    id: 'k3',
    person: Person(id: 'x3', fullName: 'Hall 4 Electric', phone: '+15550000010'),
    side: ContactSide.vendor,
    roleLabel: 'Electrician',
    visibleToClient: false,
  ),
];

final _notifications = [
  AppNotification(
    id: 'n1',
    kind: 'approval_requested',
    title: 'Farah Field posted PVC print: Completed',
    body: 'Board fixed and checked, needs approval',
    projectId: 'p1',
    itemId: 'i1b',
    createdAt: _now.subtract(const Duration(minutes: 12)),
  ),
  AppNotification(
    id: 'n2',
    kind: 'mention',
    title: 'Chris Client mentioned you',
    body: 'Can we get the logo higher?',
    projectId: 'p1',
    createdAt: _now.subtract(const Duration(hours: 1)),
  ),
  AppNotification(
    id: 'n3',
    kind: 'comment',
    title: 'New comment on Main stage',
    body: 'Truss arrives at 4 pm',
    projectId: 'p1',
    createdAt: _now.subtract(const Duration(hours: 3)),
  ),
  AppNotification(
    id: 'n4',
    kind: 'approved',
    title: 'Board wall approved',
    body: '',
    projectId: 'p1',
    createdAt: _now.subtract(const Duration(days: 1)),
    readAt: _now,
  ),
  AppNotification(
    id: 'n5',
    kind: 'rejected',
    title: 'Entrance arch: completion rejected',
    body: 'Left pillar paint is patchy',
    projectId: 'p1',
    createdAt: _now.subtract(const Duration(days: 2)),
    readAt: _now,
  ),
];

const _dashboard = ProjectDashboard(
  reported: 62,
  approved: 48,
  masterTotal: 5,
  byStatus: {WorkStatus.completed: 1, WorkStatus.inProgress: 2, WorkStatus.submitted: 1, WorkStatus.notStarted: 1},
  subTotal: 3,
  subCompleted: 1,
  flagged: {ItemFlag.warning: 1, ItemFlag.highPriority: 1},
  pendingApprovals: 2,
  inactiveItems: 0,
  staleMasterItems: 1,
);

Future<void> _loadFonts() async {
  // flutter_tester lives in <sdk>/bin/cache/artifacts/engine/<platform>/.
  final sdk =
      Platform.environment['FLUTTER_ROOT'] ??
      File(Platform.resolvedExecutable).parent.parent.parent.parent.parent.parent.path;
  final dir = '$sdk/bin/cache/artifacts/material_fonts';
  Future<ByteData> read(String f) async => ByteData.sublistView(await File('$dir/$f').readAsBytes());
  final roboto = FontLoader('Roboto');
  for (final f in ['roboto-regular.ttf', 'roboto-medium.ttf', 'roboto-bold.ttf', 'roboto-black.ttf']) {
    roboto.addFont(read(f));
  }
  await roboto.load();
  await (FontLoader('MaterialIcons')..addFont(read('materialicons-regular.otf'))).load();
}

void main() {
  final root = GlobalKey();

  Future<void> snap(WidgetTester tester, String name) async {
    // Tests draw shadows as hard outlines by default; paint them as a phone does.
    debugDisableShadows = false;
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    tester.binding.scheduleFrame();
    await tester.pump();
    await tester.runAsync(() async {
      final boundary = root.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 2);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      final file = File('build/preview/$name.png')..createSync(recursive: true);
      file.writeAsBytesSync(png!.buffer.asUint8List());
    });
    debugDisableShadows = true;
  }

  Future<GoRouter> start(WidgetTester tester, {required String theme, bool signedIn = true}) async {
    tester.view
      ..physicalSize = const Size(412 * 2.625, 892 * 2.625)
      ..devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({'theme_mode': theme, 'current_tenant_id': 'c1'});
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        authControllerProvider.overrideWith(signedIn ? _SignedIn.new : _SignedOut.new),
        projectsProvider.overrideWith((ref) => Stream.value(_projects)),
        projectsRefreshProvider.overrideWith((ref) async {}),
        projectProvider.overrideWith((ref, id) => Stream.value(_projects.firstWhere((p) => p.id == id))),
        dashboardProvider.overrideWith((ref, id) async => _dashboard),
        projectItemsProvider.overrideWith((ref, id) => Stream.value(_items)),
        itemSyncProvider.overrideWith((ref, id) async => 0),
        meProvider.overrideWith((ref) async => _me),
        staffProvider.overrideWith((ref) async => _staff),
        notificationsProvider.overrideWith(_Inbox.new),
        unreadCountProvider.overrideWith((ref) async => 3),
        pendingUploadsProvider.overrideWith((ref) => Stream.value(const [])),
        projectMembersProvider.overrideWith((ref, id) async => _members),
        projectContactsProvider.overrideWith((ref, id) async => _contacts),
      ],
    );
    addTearDown(container.dispose);
    final router = container.read(routerProvider);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: RepaintBoundary(
          key: root,
          child: Consumer(
            builder: (context, ref, _) => MaterialApp.router(
              debugShowCheckedModeBanner: false,
              theme: buildTheme(Brightness.light),
              darkTheme: buildTheme(Brightness.dark),
              themeMode: ref.watch(themeModeProvider),
              routerConfig: router,
              builder: (context, child) => AppBackground(child: child!),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    return router;
  }

  setUpAll(() async {
    if (_enabled) await _loadFonts();
  });

  for (final theme in ['light', 'dark']) {
    testWidgets('preview screens ($theme)', skip: !_enabled, (tester) async {
      final router = await start(tester, theme: theme);
      await snap(tester, 'projects_$theme');

      router.go('/inbox');
      await snap(tester, 'inbox_$theme');

      router.go('/company');
      await snap(tester, 'company_$theme');

      router.go('/me');
      await snap(tester, 'me_$theme');

      router.go('/projects');
      await tester.pump();
      unawaited(router.push('/projects/p1'));
      await snap(tester, 'project_$theme');

      await tester.tap(find.byWidgetPredicate((w) => w is Tab && w.text == 'Team'));
      await snap(tester, 'team_$theme');

      router.push('/projects/new').ignore();
      await snap(tester, 'project_form_$theme');
    });

    // Extra light-theme shots for the quick-start guide.
    if (theme == 'light') {
      testWidgets('guide screens', skip: !_enabled, (tester) async {
        Future<void> type(String label, String text) async {
          await tester.enterText(find.widgetWithText(TextFormField, label).first, text);
          FocusManager.instance.primaryFocus?.unfocus();
        }

        final router = await start(tester, theme: theme);
        router.go('/company/new');
        await tester.pump();
        await type('Company name', 'Demo Event Works');
        await snap(tester, 'guide_company');

        router.go('/projects');
        await tester.pump();
        router.push('/projects/new').ignore();
        await tester.pump(const Duration(milliseconds: 400));
        await type('Project name', 'Acme Pavilion – City Trade Fair');
        await type('Venue', 'ICCB Hall 4');
        await snap(tester, 'guide_project_form');

        router.go('/projects');
        await tester.pump();
        unawaited(router.push('/projects/p1'));
        await snap(tester, 'guide_project');

        unawaited(router.push('/projects/p1/items/new'));
        await tester.pump(const Duration(milliseconds: 400));
        await type('Name *', 'Photo booth');
        await type('Placement', 'Hall B, stall 12');
        await snap(tester, 'guide_item_form');

        router.pop();
        await tester.pump(const Duration(milliseconds: 400));
        await tester.tap(find.byWidgetPredicate((w) => w is Tab && w.text == 'Team'));
        await snap(tester, 'guide_team');

        await tester.tap(find.text('Add').last);
        await tester.pump(const Duration(milliseconds: 400));
        await type('Phone (with country code)', '+8801712345678');
        await type('Full name', 'Rafi Rigger');
        await type('Temporary password', 'site-2026');
        await snap(tester, 'guide_add_member');
      });

      testWidgets('guide sign-up', skip: !_enabled, (tester) async {
        final router = await start(tester, theme: theme, signedIn: false);
        router.go('/register');
        await tester.pump();
        await tester.enterText(find.widgetWithText(TextFormField, 'Full name'), 'Olivia Owner');
        await tester.enterText(find.widgetWithText(TextFormField, 'Phone (with country code)'), '+8801700000000');
        FocusManager.instance.primaryFocus?.unfocus();
        await snap(tester, 'guide_register');
      });
    }

    testWidgets('preview login ($theme)', skip: !_enabled, (tester) async {
      await start(tester, theme: theme, signedIn: false);
      await snap(tester, 'login_$theme');
    });
  }
}

void unawaited(Future<void> f) => f.ignore();
