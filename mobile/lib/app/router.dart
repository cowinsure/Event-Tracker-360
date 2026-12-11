import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:sitelog/app/home_shell.dart';
import 'package:sitelog/features/account/ui/company_screen.dart';
import 'package:sitelog/features/account/ui/me_screen.dart';
import 'package:sitelog/features/auth/state/auth_controller.dart';
import 'package:sitelog/features/auth/ui/login_screen.dart';
import 'package:sitelog/features/auth/ui/register_screen.dart';
import 'package:sitelog/features/items/ui/item_detail_screen.dart';
import 'package:sitelog/features/items/ui/item_form_screen.dart';
import 'package:sitelog/features/notifications/ui/inbox_screen.dart';
import 'package:sitelog/features/projects/ui/project_form_screen.dart';
import 'package:sitelog/features/projects/ui/project_list_screen.dart';
import 'package:sitelog/features/projects/ui/project_screen.dart';
import 'package:sitelog/features/updates/ui/post_update_screen.dart';
import 'package:sitelog/features/updates/ui/uploads_screen.dart';

final routerProvider = Provider<GoRouter>((ref) {
  final auth = ValueNotifier<AuthState>(ref.read(authControllerProvider));
  ref
    ..listen(authControllerProvider, (_, next) => auth.value = next)
    ..onDispose(auth.dispose);

  return GoRouter(
    initialLocation: '/splash',
    refreshListenable: auth,
    redirect: (context, state) {
      final loc = state.matchedLocation;
      return switch (auth.value) {
        AuthRestoring() => loc == '/splash' ? null : '/splash',
        SignedOut() => (loc == '/login' || loc == '/register') ? null : '/login',
        SignedIn() when loc == '/login' || loc == '/splash' || loc == '/register' =>
          // Right after sign-up, offer to create a company (once).
          ref.read(justRegisteredProvider) ? '/welcome' : '/projects',
        SignedIn() => null,
      };
    },
    routes: [
      GoRoute(path: '/splash', builder: (_, _) => const _Splash()),
      GoRoute(path: '/login', builder: (_, _) => const LoginScreen()),
      GoRoute(path: '/register', builder: (_, _) => const RegisterScreen()),
      GoRoute(
        path: '/welcome',
        builder: (_, _) => const CreateCompanyScreen(afterSignUp: true),
        onExit: (_, _) {
          ref.read(justRegisteredProvider.notifier).clear();
          return true;
        },
      ),
      GoRoute(path: '/uploads', builder: (_, _) => const UploadsScreen()),
      GoRoute(path: '/company/new', builder: (_, _) => const CreateCompanyScreen()),
      StatefulShellRoute.indexedStack(
        builder: (_, _, shell) => HomeShell(shell: shell),
        branches: [
          StatefulShellBranch(
            routes: [GoRoute(path: '/projects', builder: (_, _) => const ProjectListScreen())],
          ),
          StatefulShellBranch(
            routes: [GoRoute(path: '/inbox', builder: (_, _) => const InboxScreen())],
          ),
          StatefulShellBranch(
            routes: [GoRoute(path: '/company', builder: (_, _) => const CompanyScreen())],
          ),
          StatefulShellBranch(
            routes: [GoRoute(path: '/me', builder: (_, _) => const MeScreen())],
          ),
        ],
      ),
      // Project screens sit above the tab bar (full screen).
      GoRoute(path: '/projects/new', builder: (_, _) => const ProjectFormScreen()),
      GoRoute(
        path: '/projects/:pid',
        builder: (_, s) => ProjectScreen(projectId: s.pathParameters['pid']!),
        routes: [
          GoRoute(
            path: 'edit',
            builder: (_, s) => ProjectFormScreen(projectId: s.pathParameters['pid']),
          ),
          GoRoute(
            path: 'items/new',
            builder: (_, s) =>
                ItemFormScreen(projectId: s.pathParameters['pid']!, parentId: s.uri.queryParameters['parent']),
          ),
          GoRoute(
            path: 'items/:iid',
            builder: (_, s) => ItemDetailScreen(projectId: s.pathParameters['pid']!, itemId: s.pathParameters['iid']!),
            routes: [
              GoRoute(
                path: 'edit',
                builder: (_, s) =>
                    ItemFormScreen(projectId: s.pathParameters['pid']!, itemId: s.pathParameters['iid']!),
              ),
              GoRoute(
                path: 'post',
                builder: (_, s) =>
                    PostUpdateScreen(projectId: s.pathParameters['pid']!, itemId: s.pathParameters['iid']!),
              ),
            ],
          ),
        ],
      ),
    ],
  );
});

class _Splash extends StatelessWidget {
  const _Splash();

  @override
  Widget build(BuildContext context) => const Scaffold(body: Center(child: CircularProgressIndicator()));
}
