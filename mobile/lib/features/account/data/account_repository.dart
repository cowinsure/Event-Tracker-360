import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:sitelog/core/network/api_client.dart';
import 'package:sitelog/features/account/data/account_models.dart';

/// Profile, companies and company staff.
class AccountRepository {
  AccountRepository(this._api);

  final ApiClient _api;

  Future<Me> me() async => Me.fromJson(await _api.getJson('/auth/me/'));

  Future<Me> updateMe({required String fullName, required String email}) async =>
      Me.fromJson(await _api.patchJson('/auth/me/', {'full_name': fullName.trim(), 'email': email.trim()}));

  /// Creates a company; the server makes the caller its owner.
  Future<Company> createCompany({required String name, required String currency, String phone = ''}) async =>
      Company.fromJson(
        await _api.postJson('/tenants/', {
          'name': name.trim(),
          'currency': currency.trim().toUpperCase(),
          if (phone.trim().isNotEmpty) 'phone': phone.trim(),
        }),
      );

  Future<Company> updateCompany(String id, Json changes) async =>
      Company.fromJson(await _api.patchJson('/tenants/$id/', changes));

  /// Staff of the current company (X-Tenant-ID).
  Future<List<StaffMember>> staff() async {
    final rows = await _api.getAllPages('/memberships/', pageSize: 200);
    final list = rows.map(StaffMember.fromJson).toList()
      ..sort((a, b) {
        if (a.isActive != b.isActive) return a.isActive ? -1 : 1;
        final r = a.role.index.compareTo(b.role.index);
        return r != 0 ? r : a.user.fullName.toLowerCase().compareTo(b.user.fullName.toLowerCase());
      });
    return list;
  }

  /// Adds staff by phone; the server creates the login if the phone is new.
  Future<StaffMember> addStaff({
    required String phone,
    required String fullName,
    required CompanyRole role,
    String title = '',
    String password = '',
  }) async => StaffMember.fromJson(
    await _api.postJson('/memberships/', {
      'phone': phone.trim(),
      'full_name': fullName.trim(),
      'role': role.api,
      if (title.trim().isNotEmpty) 'title': title.trim(),
      if (password.isNotEmpty) 'password': password,
    }),
  );

  Future<StaffMember> updateStaff(String id, {required CompanyRole role, required String title}) async =>
      StaffMember.fromJson(await _api.patchJson('/memberships/$id/', {'role': role.api, 'title': title.trim()}));

  Future<StaffMember> disableStaff(String id, String reason) async =>
      StaffMember.fromJson(await _api.postJson('/memberships/$id/disable/', {'reason': reason}));

  Future<StaffMember> enableStaff(String id) async =>
      StaffMember.fromJson(await _api.postJson('/memberships/$id/enable/'));
}

final accountRepositoryProvider = Provider<AccountRepository>((ref) => AccountRepository(ref.watch(apiClientProvider)));
