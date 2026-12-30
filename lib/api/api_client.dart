import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import '../config.dart';

/// ⭐ HTTP-клиент на стандартном dart:io стеке (работает на ВСЕХ Android-устройствах,
///   включая Huawei/Xiaomi/Honor без Google Play Services).
///   Cronet убран — он требовал Google Play Services и ломался на многих девайсах.
class ApiClient {
  static http.Client? _client;
  static String? _clientType;

  static http.Client get client {
    if (_client != null) return _client!;

    final httpClient = HttpClient()
      ..connectionTimeout = const Duration(seconds: 30)
      ..idleTimeout = const Duration(seconds: 30)
      ..autoUncompress = false
      ..badCertificateCallback = (cert, host, port) => true;
    _client = IOClient(httpClient);
    _clientType = 'IOClient (dart:io)';
    debugPrint('API: IOClient (dart:io) initialized');

    return _client!;
  }

  static String? get clientType => _clientType;

  static const String _userAgent =
      'Mozilla/5.0 (Linux; Android 14; SM-G991B) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/130.0.0.0 Mobile Safari/537.36';

  static Future<Map<String, String>> _headers({bool withAuth = true}) async {
    final headers = <String, String>{
      'Accept': 'application/json, text/plain, */*',
      'Accept-Language': 'ru-RU,ru;q=0.9,en;q=0.8',
      'Accept-Encoding': 'identity',
      'User-Agent': _userAgent,
      'Origin': AppConfig.apiHost,
      'Referer': '${AppConfig.apiHost}/',
    };

    if (withAuth) {
      final cookie = await AppConfig.getSessionCookie();
      if (cookie != null && cookie.isNotEmpty) {
        headers['Cookie'] = cookie;
      }
      final token = await AppConfig.getJwtToken();
      if (token != null && token.isNotEmpty) {
        headers['Authorization'] = 'Bearer $token';
      }
    }

    return headers;
  }

  static Future<void> _saveCookiesFromResponse(http.Response response) async {
    final setCookie = response.headers['set-cookie'];
    if (setCookie == null || setCookie.isEmpty) return;

    final cookies = <String>[];
    for (final part in setCookie.split(',')) {
      final trimmed = part.trim();
      if (trimmed.isEmpty) continue;
      final semi = trimmed.indexOf(';');
      final pair = semi >= 0 ? trimmed.substring(0, semi) : trimmed;
      if (pair.contains('=')) cookies.add(pair);
    }
    if (cookies.isEmpty) return;

    final existing = await AppConfig.getSessionCookie() ?? '';
    final map = <String, String>{};
    for (final c in existing.split(';')) {
      final t = c.trim();
      if (t.isEmpty) continue;
      final idx = t.indexOf('=');
      if (idx > 0) map[t.substring(0, idx)] = t.substring(idx + 1);
    }
    for (final c in cookies) {
      final idx = c.indexOf('=');
      if (idx > 0) map[c.substring(0, idx)] = c.substring(idx + 1);
    }
    final merged = map.entries.map((e) => '${e.key}=${e.value}').join('; ');
    await AppConfig.saveSessionCookie(merged);
    debugPrint('API: cookie сохранена (${map.keys.join(", ")})');
  }

  static Uri _uri(String path, [Map<String, String>? query, String? overrideHost]) {
    final base = overrideHost ?? AppConfig.apiHost;
    if (base.isEmpty) {
      throw Exception('API host не установлен. Выберите город.');
    }
    final uri = Uri.parse('$base$path');
    if (query != null && query.isNotEmpty) {
      return uri.replace(queryParameters: {...uri.queryParameters, ...query});
    }
    return uri;
  }

  static Future<dynamic> get(
    String path, {
    Map<String, String>? query,
    bool withAuth = true,
  }) async {
    final headers = await _headers(withAuth: withAuth);
    try {
      final response = await client
          .get(_uri(path, query), headers: headers)
          .timeout(const Duration(seconds: 30));
      await _saveCookiesFromResponse(response);
      return _parse(response);
    } catch (e) {
      _logNetworkError(path, e);
      rethrow;
    }
  }

  static Future<dynamic> getOnHost(
    String path,
    String host, {
    Map<String, String>? query,
    bool withAuth = true,
  }) async {
    final headers = await _headers(withAuth: withAuth);
    try {
      final response = await client
          .get(_uri(path, query, host), headers: headers)
          .timeout(const Duration(seconds: 30));
      await _saveCookiesFromResponse(response);
      return _parse(response);
    } catch (e) {
      _logNetworkError('$host$path', e);
      rethrow;
    }
  }

  static Future<dynamic> post(
    String path, {
    Map<String, dynamic>? body,
    bool withAuth = true,
  }) async {
    final headers = await _headers(withAuth: withAuth);
    headers['Content-Type'] = 'application/json';
    try {
      final response = await client
          .post(
            _uri(path),
            headers: headers,
            body: body != null ? jsonEncode(body) : null,
          )
          .timeout(const Duration(seconds: 30));
      await _saveCookiesFromResponse(response);
      return _parse(response);
    } catch (e) {
      _logNetworkError(path, e);
      rethrow;
    }
  }

  static Future<dynamic> postOnHost(
    String path,
    String host, {
    Map<String, dynamic>? body,
    bool withAuth = true,
  }) async {
    final headers = await _headers(withAuth: withAuth);
    headers['Content-Type'] = 'application/json';
    try {
      final response = await client
          .post(
            _uri(path, null, host),
            headers: headers,
            body: body != null ? jsonEncode(body) : null,
          )
          .timeout(const Duration(seconds: 30));
      await _saveCookiesFromResponse(response);
      return _parse(response);
    } catch (e) {
      _logNetworkError('$host$path', e);
      rethrow;
    }
  }

  static Future<dynamic> put(
    String path, {
    Map<String, dynamic>? body,
    bool withAuth = true,
  }) async {
    final headers = await _headers(withAuth: withAuth);
    headers['Content-Type'] = 'application/json';
    try {
      final response = await client
          .put(
            _uri(path),
            headers: headers,
            body: body != null ? jsonEncode(body) : null,
          )
          .timeout(const Duration(seconds: 30));
      await _saveCookiesFromResponse(response);
      return _parse(response);
    } catch (e) {
      _logNetworkError(path, e);
      rethrow;
    }
  }

  static void _logNetworkError(String path, Object error) {
    final msg = error.toString();
    if (msg.contains('Connection reset')) {
      debugPrint('API [$path] CONNECTION RESET');
    } else if (msg.contains('HandshakeException')) {
      debugPrint('API [$path] TLS HANDSHAKE ERROR');
    } else if (msg.contains('SocketException')) {
      debugPrint('API [$path] SOCKET ERROR');
    } else if (msg.contains('TimeoutException') || msg.contains('Таймаут')) {
      debugPrint('API [$path] TIMEOUT');
    } else {
      debugPrint('API [$path] ERROR: $error');
    }
  }

  
  /// ⭐ GET байтов (для фото). Через тот же клиент (Cronet на Android).
  static Future<List<int>> getBytes(String url) async {
    final headers = await _headers(withAuth: false);
    try {
      final response = await client
          .get(Uri.parse(url), headers: headers)
          .timeout(const Duration(seconds: 30));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw ApiException(response.statusCode, 'HTTP ${response.statusCode}');
      }
      return response.bodyBytes;
    } catch (e) {
      _logNetworkError(url, e);
      rethrow;
    }
  }
static dynamic _parse(http.Response response) {
    final raw = response.body;
    dynamic json;
    try {
      json = raw.isNotEmpty ? jsonDecode(raw) : null;
    } catch (_) {
      json = raw;
    }
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return json;
    }
    final message = (json is Map && json['error'] != null)
        ? json['error'].toString()
        : 'HTTP ${response.statusCode}';
    throw ApiException(response.statusCode, message);
  }
}

class ApiException implements Exception {
  final int statusCode;
  final String message;
  ApiException(this.statusCode, this.message);

  @override
  String toString() => message;
}