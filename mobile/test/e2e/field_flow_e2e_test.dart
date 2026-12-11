// End-to-end: the real app widget tree talking to a real backend over HTTP.
// Platform plugins (secure storage, file paths) are faked so it runs without
// a device. Skipped unless a server is given:
//
//   cd backend; python manage.py seed_demo; python manage.py runserver
//   cd mobile;  flutter test test/e2e --dart-define=E2E_SERVER=http://localhost:8000
//
// Uses the demo users created by `seed_demo` (local test data only).

import 'dart:io';

import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sitelog/core/config/app_config.dart';
import 'package:sitelog/core/db/app_database.dart';
import 'package:sitelog/main.dart';

const server = String.fromEnvironment('E2E_SERVER');
const demoPassword = 'demo-pass-123';
const projectName = 'Acme Pavilion – City Trade Fair';

class _FakePaths extends Fake with MockPlatformInterfaceMixin implements PathProviderPlatform {
  _FakePaths(this.root);

  final String root;

  @override
  Future<String?> getApplicationDocumentsPath() async => root;

  @override
  Future<String?> getTemporaryPath() async => root;

  @override
  Future<String?> getApplicationSupportPath() async => root;
}

/// Lets real network I/O progress between frames until [finder] matches.
Future<void> pumpUntil(WidgetTester tester, Finder finder, {bool gone = false, int seconds = 30}) async {
  for (var i = 0; i < seconds * 10; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pump(const Duration(milliseconds: 100));
    if (finder.evaluate().isEmpty == gone) return;
  }
  final onScreen = find.byType(Text).evaluate().map((e) => (e.widget as Text).data).whereType<String>();
  fail('${gone ? 'Still showing $finder' : 'Timed out waiting for $finder'}\nOn screen: ${onScreen.join(' | ')}');
}

Future<AppDatabase> startApp(WidgetTester tester, Directory tmp) async {
  FlutterSecureStorage.setMockInitialValues({});
  PathProviderPlatform.instance = _FakePaths(tmp.path);
  SharedPreferences.setMockInitialValues({'server_url': server});
  final prefs = await SharedPreferences.getInstance();
  final db = AppDatabase(DatabaseConnection(NativeDatabase.memory(), closeStreamsSynchronously: true));
  await tester.binding.setSurfaceSize(const Size(430, 1400));
  await tester.pumpWidget(
    ProviderScope(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs), databaseProvider.overrideWithValue(db)],
      child: const SiteLogApp(),
    ),
  );
  return db;
}

Future<void> signIn(WidgetTester tester, String phone) async {
  await pumpUntil(tester, find.text('Sign in'));
  await tester.enterText(find.widgetWithText(TextFormField, 'Phone or email'), phone);
  await tester.enterText(find.widgetWithText(TextFormField, 'Password'), demoPassword);
  await tester.tap(find.text('Sign in'));
  await pumpUntil(tester, find.text(projectName));
}

Future<void> openItem(WidgetTester tester, String name) async {
  await tester.tap(find.text(projectName));
  await pumpUntil(tester, find.text('Photo booth'));
  await tester.enterText(find.widgetWithText(TextField, 'Search items or placement'), name);
  await tester.pump();
  await tester.ensureVisible(find.text(name).last);
  await tester.pump();
  await tester.tap(find.text(name).last);
  await pumpUntil(tester, find.text('Activity'));
}

Future<void> stopApp(WidgetTester tester, AppDatabase db) async {
  await tester.pumpWidget(const SizedBox()); // disposes providers, timers, DB
  await tester.runAsync(db.close);
  // Let fake-time timers left by the HTTP client (idle connections) and snackbars expire.
  await tester.pump(const Duration(minutes: 2));
}

void main() {
  late Directory tmp;

  setUp(() {
    HttpOverrides.global = null; // flutter_test blocks real HTTP by default
    tmp = Directory.systemTemp.createTempSync('sitelog_e2e');
  });

  tearDown(() => tmp.deleteSync(recursive: true));

  testWidgets('field agent posts progress; it uploads and shows on the server timeline', skip: server.isEmpty, (
    tester,
  ) async {
    final db = await startApp(tester, tmp);
    await signIn(tester, '+1 555 000 0003'); // formatting is normalised by the server
    expect(find.textContaining('Field agent'), findsWidgets);

    await openItem(tester, 'Entrance arch');
    expect(find.text('Post progress'), findsOneWidget);
    await tester.tap(find.text('Post progress'));
    await pumpUntil(tester, find.text('Remark'));

    final remark = 'E2E check ${DateTime.now().millisecondsSinceEpoch}';
    await tester.enterText(find.widgetWithText(TextField, 'Remark'), remark);
    final status = find.text('In progress').evaluate().isNotEmpty ? 'In progress' : 'Mark complete';
    if (status == 'In progress') {
      await tester.tap(find.text('In progress'));
    }
    await tester.pump();
    await tester.tap(find.text('Post'));

    // Queued locally, uploaded by the outbox, then visible in the server's timeline.
    await pumpUntil(tester, find.text('Activity'));
    await pumpUntil(tester, find.textContaining('Waiting to upload'), gone: true);
    await pumpUntil(tester, find.text(remark));
    expect(await db.select(db.pendingUploads).get(), isEmpty);

    await stopApp(tester, db);
  });

  testWidgets('client sees the project but cannot post or manage items', skip: server.isEmpty, (tester) async {
    final db = await startApp(tester, tmp);
    await signIn(tester, '+15550000004');
    await openItem(tester, 'Entrance arch');
    expect(find.text('Post progress'), findsNothing);
    expect(find.byTooltip('Item actions'), findsNothing);
    await stopApp(tester, db);
  });
}
