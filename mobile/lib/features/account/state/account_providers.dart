import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:sitelog/core/config/app_config.dart';
import 'package:sitelog/features/account/data/account_models.dart';
import 'package:sitelog/features/account/data/account_repository.dart';
import 'package:sitelog/features/auth/state/auth_controller.dart';

/// The signed-in user's profile and companies.
final meProvider = FutureProvider<Me?>((ref) async {
  final auth = ref.watch(authControllerProvider);
  if (auth is! SignedIn) return null;
  final me = await ref.watch(accountRepositoryProvider).me();
  await ref.read(currentCompanyIdProvider.notifier).ensureOneOf([for (final m in me.memberships) m.company.id]);
  return me;
});

/// The membership for the selected company, if any.
final currentMembershipProvider = Provider<MyMembership?>((ref) {
  final me = ref.watch(meProvider).asData?.value;
  final id = ref.watch(currentCompanyIdProvider);
  if (me == null || me.memberships.isEmpty) return null;
  return me.memberships.firstWhere((m) => m.company.id == id, orElse: () => me.memberships.first);
});

final staffProvider = FutureProvider.autoDispose<List<StaffMember>>((ref) {
  ref.watch(currentCompanyIdProvider);
  return ref.watch(accountRepositoryProvider).staff();
});
