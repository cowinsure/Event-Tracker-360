import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:sitelog/core/ui/glass.dart';
import 'package:sitelog/features/account/state/account_providers.dart';
import 'package:sitelog/features/notifications/data/notifications.dart';

/// Bottom navigation: Projects, Inbox, Company (staff only), Me.
class HomeShell extends ConsumerWidget {
  const HomeShell({super.key, required this.shell});

  final StatefulNavigationShell shell;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final unread = ref.watch(unreadCountProvider).asData?.value ?? 0;
    final isStaff = ref.watch(meProvider).asData?.value?.isStaff ?? false;
    // Branch order is fixed in the router; Company is hidden for clients/organizers.
    final branches = [0, 1, if (isStaff) 2, 3];
    final selected = branches.indexOf(shell.currentIndex).clamp(0, branches.length - 1);
    return Scaffold(
      extendBody: true,
      body: shell,
      bottomNavigationBar: GlassBlur(
        borderTop: true,
        child: SafeArea(
          top: false,
          child: NavigationBar(
            selectedIndex: selected,
            onDestinationSelected: (i) =>
                shell.goBranch(branches[i], initialLocation: branches[i] == shell.currentIndex),
            destinations: [
              const NavigationDestination(
                icon: Icon(Icons.dashboard_outlined),
                selectedIcon: Icon(Icons.dashboard_rounded),
                label: 'Projects',
              ),
              NavigationDestination(
                icon: Badge(
                  isLabelVisible: unread > 0,
                  label: Text(unread > 99 ? '99+' : '$unread'),
                  child: const Icon(Icons.notifications_none_rounded),
                ),
                selectedIcon: Badge(
                  isLabelVisible: unread > 0,
                  label: Text(unread > 99 ? '99+' : '$unread'),
                  child: const Icon(Icons.notifications_rounded),
                ),
                label: 'Inbox',
              ),
              if (isStaff)
                const NavigationDestination(
                  icon: Icon(Icons.apartment_outlined),
                  selectedIcon: Icon(Icons.apartment_rounded),
                  label: 'Company',
                ),
              const NavigationDestination(
                icon: Icon(Icons.person_outline_rounded),
                selectedIcon: Icon(Icons.person_rounded),
                label: 'Me',
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Bottom padding so list content can scroll clear of the glass nav bar.
/// (With extendBody the bar's height is already in the body's bottom padding.)
double navBarClearance(BuildContext context) => MediaQuery.paddingOf(context).bottom + 16;
