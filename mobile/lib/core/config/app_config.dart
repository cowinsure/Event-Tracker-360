import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Overridden in main() with the instance loaded before runApp.
final sharedPreferencesProvider = Provider<SharedPreferences>(
  (ref) => throw UnimplementedError('sharedPreferencesProvider must be overridden'),
);

const _serverKey = 'server_url';
const _definedServer = String.fromEnvironment('API_BASE_URL');

/// The hosted SiteLog server. Local development: build with
/// --dart-define=API_BASE_URL=http://10.0.2.2:8000 (Android emulator → this PC).
const productionServerUrl = 'http://217.217.249.227:8000';

String defaultServerUrl() => _definedServer.isNotEmpty ? _definedServer : productionServerUrl;

String normalizeServerUrl(String raw) {
  var url = raw.trim();
  if (url.isEmpty) return defaultServerUrl();
  if (!url.startsWith('http://') && !url.startsWith('https://')) url = 'http://$url';
  while (url.endsWith('/')) {
    url = url.substring(0, url.length - 1);
  }
  return url;
}

/// The backend address. Field teams may point the app at a LAN server on site.
class ServerUrlController extends Notifier<String> {
  @override
  String build() => ref.read(sharedPreferencesProvider).getString(_serverKey) ?? defaultServerUrl();

  Future<void> set(String raw) async {
    final url = normalizeServerUrl(raw);
    await ref.read(sharedPreferencesProvider).setString(_serverKey, url);
    state = url;
  }
}

final serverUrlProvider = NotifierProvider<ServerUrlController, String>(ServerUrlController.new);

const _companyKey = 'current_tenant_id';

/// The company the user works in. Sent to the server as X-Tenant-ID for
/// company-wide calls (staff, people, new projects).
class CurrentCompanyId extends Notifier<String?> {
  @override
  String? build() => ref.read(sharedPreferencesProvider).getString(_companyKey);

  Future<void> select(String? id) async {
    state = id;
    final prefs = ref.read(sharedPreferencesProvider);
    if (id == null) {
      await prefs.remove(_companyKey);
    } else {
      await prefs.setString(_companyKey, id);
    }
  }

  /// Keeps the choice valid when the user's companies change.
  Future<void> ensureOneOf(List<String> ids) async {
    if (state != null && ids.contains(state)) return;
    await select(ids.isEmpty ? null : ids.first);
  }
}

final currentCompanyIdProvider = NotifierProvider<CurrentCompanyId, String?>(CurrentCompanyId.new);

/// Turns a media path from the API into a full URL.
String resolveMediaUrl(String serverUrl, String url) {
  if (url.startsWith('http://') || url.startsWith('https://')) return url;
  return '$serverUrl${url.startsWith('/') ? '' : '/'}$url';
}
