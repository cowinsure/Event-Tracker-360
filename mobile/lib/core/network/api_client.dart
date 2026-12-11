import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:sitelog/core/config/app_config.dart';
import 'package:sitelog/core/network/api_exception.dart';
import 'package:sitelog/core/storage/token_store.dart';

/// Bumped when the refresh token is rejected; the auth controller listens and signs out.
class SessionExpiry extends Notifier<int> {
  @override
  int build() => 0;

  void expire() => state++;
}

final sessionExpiryProvider = NotifierProvider<SessionExpiry, int>(SessionExpiry.new);
typedef Json = Map<String, dynamic>;

/// Thin wrapper over Dio: base URL, JWT auth with one-at-a-time refresh,
/// and error mapping to [ApiException]. Never used from widgets directly.
class ApiClient {
  ApiClient({required this.baseUrl, required this.tokens, required this.onSessionExpired, this.companyId})
    : dio = Dio(
        BaseOptions(
          baseUrl: '$baseUrl/api',
          connectTimeout: const Duration(seconds: 15),
          receiveTimeout: const Duration(seconds: 30),
          sendTimeout: const Duration(minutes: 3),
          headers: {'Accept': 'application/json'},
        ),
      ) {
    dio.interceptors.add(_AuthInterceptor(this));
    if (kDebugMode) {
      dio.interceptors.add(LogInterceptor(responseBody: false, logPrint: (o) => debugPrint(o.toString())));
    }
  }

  final String baseUrl;
  final Dio dio;
  final TokenStore tokens;
  final void Function() onSessionExpired;

  /// The current company, sent as X-Tenant-ID (read per request, so switching needs no new client).
  final String? Function()? companyId;

  Future<Json> getJson(String path, {Map<String, Object?>? query, String? companyId}) =>
      _run(() => dio.get<Json>(path, queryParameters: _clean(query), options: _company(companyId)));

  /// For endpoints that return a bare JSON list (no pagination).
  Future<List<Json>> getList(String path, {Map<String, Object?>? query}) async {
    try {
      final response = await dio.get<List<dynamic>>(path, queryParameters: _clean(query));
      return (response.data ?? const []).cast<Json>();
    } on DioException catch (e) {
      throw ApiException.from(e);
    }
  }

  Future<Json> postJson(String path, [Object? body, String? companyId]) =>
      _run(() => dio.post<Json>(path, data: body ?? const {}, options: _company(companyId)));

  /// Acts for a specific company instead of the selected one.
  static Options? _company(String? id) => id == null ? null : Options(headers: {'X-Tenant-ID': id});

  Future<Json> patchJson(String path, Object body) => _run(() => dio.patch<Json>(path, data: body));

  Future<Json> postForm(String path, FormData form) => _run(() => dio.post<Json>(path, data: form));

  /// Follows DRF page-number pagination until every page is read.
  Future<List<Json>> getAllPages(String path, {Map<String, Object?>? query, int pageSize = 500}) async {
    final out = <Json>[];
    var page = 1;
    while (true) {
      final data = await getJson(path, query: {...?query, 'page': page, 'page_size': pageSize});
      out.addAll((data['results'] as List).cast<Json>());
      if (data['next'] == null) return out;
      page++;
    }
  }

  Future<Json> _run(Future<Response<Json>> Function() call) async {
    try {
      final response = await call();
      return response.data ?? const {};
    } on DioException catch (e) {
      throw ApiException.from(e);
    }
  }

  static Map<String, Object?>? _clean(Map<String, Object?>? q) =>
      q == null ? null : (Map.of(q)..removeWhere((_, v) => v == null || v == ''));

  // --- token refresh (serialised by QueuedInterceptor) -----------------------

  Future<bool> _refresh() async {
    final current = await tokens.read();
    if (current == null) return false;
    try {
      final res = await Dio(BaseOptions(baseUrl: dio.options.baseUrl, connectTimeout: const Duration(seconds: 15)))
          .post<Json>('/auth/token/refresh/', data: {'refresh': current.refresh});
      final data = res.data!;
      await tokens.save((access: data['access'] as String, refresh: (data['refresh'] as String?) ?? current.refresh));
      return true;
    } on DioException catch (e) {
      // Only a definite rejection ends the session; being offline must not log people out.
      if (e.response?.statusCode == 401 || e.response?.statusCode == 400) {
        await tokens.clear();
        onSessionExpired();
      }
      return false;
    }
  }
}

class _AuthInterceptor extends QueuedInterceptor {
  _AuthInterceptor(this.client);

  final ApiClient client;
  static const _retried = 'auth_retried';

  @override
  Future<void> onRequest(RequestOptions options, RequestInterceptorHandler handler) async {
    final tokens = await client.tokens.read();
    if (tokens != null && !options.path.startsWith('/auth/token')) {
      options.headers['Authorization'] = 'Bearer ${tokens.access}';
    }
    final company = client.companyId?.call();
    if (company != null && !options.path.startsWith('/auth/')) {
      options.headers.putIfAbsent('X-Tenant-ID', () => company);
    }
    handler.next(options);
  }

  @override
  Future<void> onError(DioException err, ErrorInterceptorHandler handler) async {
    final options = err.requestOptions;
    final isAuthCall = options.path.startsWith('/auth/token');
    if (err.response?.statusCode != 401 || isAuthCall || options.extra[_retried] == true) {
      return handler.next(err);
    }
    if (!await client._refresh()) return handler.next(err);
    final tokens = await client.tokens.read();
    options.extra[_retried] = true;
    options.headers['Authorization'] = 'Bearer ${tokens!.access}';
    try {
      // FormData streams can only be sent once; rebuild-safe requests are retried.
      if (options.data is FormData) {
        options.data = (options.data as FormData).clone();
      }
      handler.resolve(await client.dio.fetch<dynamic>(options));
    } on DioException catch (e) {
      handler.next(e);
    }
  }
}

final apiClientProvider = Provider<ApiClient>((ref) {
  return ApiClient(
    baseUrl: ref.watch(serverUrlProvider),
    tokens: ref.watch(tokenStoreProvider),
    onSessionExpired: () => ref.read(sessionExpiryProvider.notifier).expire(),
    companyId: () => ref.read(currentCompanyIdProvider),
  );
});
