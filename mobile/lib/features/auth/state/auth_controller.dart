import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:sitelog/core/config/app_config.dart';
import 'package:sitelog/core/db/app_database.dart';
import 'package:sitelog/core/network/api_client.dart';
import 'package:sitelog/core/network/api_exception.dart';
import 'package:sitelog/core/storage/token_store.dart';

sealed class AuthState {
  const AuthState();
}

final class AuthRestoring extends AuthState {
  const AuthRestoring();
}

final class SignedOut extends AuthState {
  const SignedOut({this.sessionExpired = false});

  final bool sessionExpired;
}

final class SignedIn extends AuthState {
  const SignedIn({required this.fullName});

  final String fullName;
}

class AuthController extends Notifier<AuthState> {
  @override
  AuthState build() {
    ref.listen(sessionExpiryProvider, (_, _) => unawaited(_signOutLocally(expired: true)));
    unawaited(_restore());
    return const AuthRestoring();
  }

  TokenStore get _tokens => ref.read(tokenStoreProvider);

  Future<void> _restore() async {
    final tokens = await _tokens.read();
    if (tokens == null) {
      state = const SignedOut();
      return;
    }
    // Signed in from stored tokens even when offline: field work cannot wait for signal.
    state = SignedIn(fullName: await _tokens.readUserName() ?? '');
    try {
      await _loadProfile();
    } on ApiException {
      // Offline or server down: keep the stored session.
    }
  }

  Future<void> _loadProfile() async {
    final me = await ref.read(apiClientProvider).getJson('/auth/me/');
    final name = (me['full_name'] as String?) ?? '';
    await _tokens.saveUserName(name);
    if (state is SignedIn) state = SignedIn(fullName: name);
  }

  /// [identifier] is a phone number or an email address.
  Future<void> signIn(String identifier, String password) async {
    final api = ref.read(apiClientProvider);
    final Json data;
    try {
      data = await api.postJson('/auth/token/', {'phone': identifier.trim(), 'password': password});
    } on UnauthorizedException {
      throw const ValidationException('Wrong phone/email or password, or the account is disabled.');
    }
    await _tokens.save((access: data['access'] as String, refresh: data['refresh'] as String));
    state = const SignedIn(fullName: '');
    try {
      await _loadProfile();
    } on ApiException {
      // Name is cosmetic; it loads next time.
    }
  }

  /// Creates an account and signs straight in.
  Future<void> register({
    required String phone,
    required String fullName,
    required String password,
    String email = '',
  }) async {
    final data = await ref.read(apiClientProvider).postJson('/auth/register/', {
      'phone': phone.trim(),
      'full_name': fullName.trim(),
      'password': password,
      if (email.trim().isNotEmpty) 'email': email.trim(),
    });
    await _tokens.save((access: data['access'] as String, refresh: data['refresh'] as String));
    final name = ((data['user'] as Json?)?['full_name'] as String?) ?? fullName.trim();
    await _tokens.saveUserName(name);
    state = SignedIn(fullName: name);
  }

  /// Updates the stored name after the user edits their profile.
  Future<void> setDisplayName(String name) async {
    await _tokens.saveUserName(name);
    if (state is SignedIn) state = SignedIn(fullName: name);
  }

  Future<void> signOut() => _signOutLocally();

  Future<void> _signOutLocally({bool expired = false}) async {
    await _tokens.clear();
    // On expiry keep the local data: unsent photos must survive until the
    // user signs back in. A deliberate sign-out wipes it (the UI warns first).
    if (!expired) {
      await ref.read(databaseProvider).clearUserData();
      await ref.read(currentCompanyIdProvider.notifier).select(null);
    }
    state = SignedOut(sessionExpired: expired);
  }
}

final authControllerProvider = NotifierProvider<AuthController, AuthState>(AuthController.new);
