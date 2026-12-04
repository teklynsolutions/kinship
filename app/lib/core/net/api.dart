import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:dio/io.dart';

import '../config.dart';
import 'session_store.dart';

class ApiException implements Exception {
  ApiException(this.status, this.code, this.message, [this.details]);
  final int status;
  final String code;
  final String message;
  final Object? details;

  bool get isNetwork => status == 0;
  bool get needsUpgrade => code == 'upgrade_required';

  @override
  String toString() => message;
}

/// HTTP client with:
///  * access-token injection and single-flight refresh on 401
///  * optional certificate pinning
///  * a uniform [ApiException] for every failure
class Api {
  Api(this.session, {required this.onSessionEnded}) : dio = Dio(_options) {
    _configureTransport();
    dio.interceptors.add(QueuedInterceptorsWrapper(onRequest: _onRequest, onError: _onError));
  }

  final SessionStore session;
  final Dio dio;
  final void Function() onSessionEnded;
  Completer<bool>? _refreshing;

  static final _options = BaseOptions(
    baseUrl: AppConfig.apiBaseUrl,
    connectTimeout: const Duration(seconds: 10),
    receiveTimeout: const Duration(seconds: 20),
    sendTimeout: const Duration(seconds: 20),
    headers: {'accept': 'application/json'},
    contentType: 'application/json',
  );

  void _configureTransport() {
    final pins = AppConfig.pinnedCertSha256.split(',').map((s) => s.trim().toLowerCase()).where((s) => s.isNotEmpty).toSet();
    dio.httpClientAdapter = IOHttpClientAdapter(
      createHttpClient: () => HttpClient()..idleTimeout = const Duration(seconds: 15),
      validateCertificate: pins.isEmpty
          ? null
          : (X509Certificate? cert, String host, int port) =>
              cert != null && pins.contains(sha256.convert(cert.der).toString()),
    );
  }

  void _onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    final token = session.accessToken;
    if (token != null && options.extra['auth'] != false) options.headers['authorization'] = 'Bearer $token';
    handler.next(options);
  }

  Future<void> _onError(DioException err, ErrorInterceptorHandler handler) async {
    final res = err.response;
    final retried = err.requestOptions.extra['retried'] == true;
    if (res?.statusCode == 401 && err.requestOptions.extra['auth'] != false && !retried && session.hasSession) {
      if (await refresh()) {
        final opts = err.requestOptions..extra['retried'] = true;
        opts.headers['authorization'] = 'Bearer ${session.accessToken}';
        try {
          return handler.resolve(await dio.fetch(opts));
        } on DioException catch (e) {
          return handler.next(e);
        }
      }
    }
    handler.next(err);
  }

  /// Rotates the refresh token. Concurrent callers share one network call.
  Future<bool> refresh() async {
    if (_refreshing != null) return _refreshing!.future;
    final completer = _refreshing = Completer<bool>();
    try {
      final res = await Dio(_options).post<Map<String, dynamic>>('/v1/auth/refresh', data: {'refreshToken': session.refreshToken});
      final data = res.data!;
      await session.save(access: data['accessToken'] as String, refresh: data['refreshToken'] as String, user: data['userId'] as String);
      completer.complete(true);
    } on DioException catch (e) {
      final status = e.response?.statusCode;
      if (status == 401) {
        await session.clear();
        onSessionEnded();
      }
      completer.complete(false);
    } finally {
      _refreshing = null;
    }
    return completer.future;
  }

  Future<Map<String, dynamic>> get(String path, {Map<String, dynamic>? query}) =>
      _send(() => dio.get<Map<String, dynamic>>(path, queryParameters: query));

  Future<Map<String, dynamic>> post(String path, [Object? body, bool auth = true]) =>
      _send(() => dio.post<Map<String, dynamic>>(path, data: body ?? const {}, options: Options(extra: {'auth': auth})));

  Future<Map<String, dynamic>> put(String path, [Object? body]) => _send(() => dio.put<Map<String, dynamic>>(path, data: body ?? const {}));

  Future<Map<String, dynamic>> patch(String path, [Object? body]) => _send(() => dio.patch<Map<String, dynamic>>(path, data: body ?? const {}));

  Future<Map<String, dynamic>> delete(String path, [Object? body]) => _send(() => dio.delete<Map<String, dynamic>>(path, data: body));

  Future<Map<String, dynamic>> _send(Future<Response<Map<String, dynamic>>> Function() call) async {
    try {
      final res = await call();
      return res.data ?? const {};
    } on DioException catch (e) {
      final body = e.response?.data;
      if (body is Map && body['error'] is Map) {
        final err = body['error'] as Map;
        throw ApiException(e.response!.statusCode ?? 500, '${err['code']}', '${err['message']}', err['details']);
      }
      if (e.type == DioExceptionType.badCertificate) {
        throw ApiException(0, 'insecure_connection', 'We could not verify a secure connection. Check your network.');
      }
      if (e.response == null) throw ApiException(0, 'network', 'You appear to be offline. Check your connection.');
      throw ApiException(e.response!.statusCode ?? 500, 'unknown', 'Something went wrong. Please try again.');
    }
  }
}
