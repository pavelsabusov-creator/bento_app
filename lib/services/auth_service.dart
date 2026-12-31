import 'package:flutter/foundation.dart';
import '../api/api_client.dart';
import '../config.dart';
import 'push_service.dart';   // ⬅️ ДОБАВЛЕНО

class AuthService {
  /// Отправить код. Как сайт: POST /api/auth/send_code {phone, method}.
  /// method: 'reverse_flash_call' | 'pass_call' | 'flash_call' | 'telegram_otp' | 'max_bot' | 'mts_id'
  static Future<Map<String, dynamic>> sendCode(
      String phone, {
        String method = 'flash_call',
      }) async {
    final data = await ApiClient.post(
      '/api/auth/send_code',
      body: {'phone': phone, 'method': method},
      withAuth: false,
    );
    return Map<String, dynamic>.from(data);
  }

  /// Поллинг статуса подтверждения (для reverse_flash_call / mts_id).
  static Future<Map<String, dynamic>> verifyStatus(String requestId) async {
    final data = await ApiClient.get(
      '/api/auth/verify_status/${Uri.encodeComponent(requestId)}',
      withAuth: false,
    );
    return Map<String, dynamic>.from(data);
  }

  /// Проверить код. Как сайт: {request_id, code, phone}.
  static Future<Map<String, dynamic>> verifyCode({
    required String phone,
    required String code,
    required String requestId,
  }) async {
    final data = await ApiClient.post(
      '/api/auth/verify_code',
      body: {
        'request_id': requestId,
        'code': code,
        'phone': phone,
      },
      withAuth: false,
    );
    final map = Map<String, dynamic>.from(data);
    if (map['status'] == 'ok') {
      await _persistAuth(map);
      PushService.refreshToken();   // ⬅️ ДОБАВЛЕНО
    }
    return map;
  }

  static Future<void> _persistAuth(Map<String, dynamic> map) async {
    if (map['token'] != null) {
      await AppConfig.saveJwtToken(map['token'].toString());
    }
    final client = map['client'];
    if (client is Map && client['phone'] != null) {
      await AppConfig.saveClientPhone(client['phone'].toString());
    } else if (map['phone'] != null) {
      await AppConfig.saveClientPhone(map['phone'].toString());
    }
  }

  static Future<Map<String, dynamic>> register({
    required String phone,
    required String name,
    required String birthday,
    required String street,
    required String house,
    required String entrance,
    required String floor,
    required String apartment,
    required String addressComment,
  }) async {
    final data = await ApiClient.post(
      '/api/auth/register',
      body: {
        'phone': phone,
        'name': name,
        'birthday': birthday,
        'street': street,
        'house': house,
        'entrance': entrance,
        'floor': floor,
        'apartment': apartment,
        'address_comment': addressComment,
      },
      withAuth: false,
    );
    final map = Map<String, dynamic>.from(data);
    if (map['status'] == 'ok') {
      await _persistAuth(map);
      PushService.refreshToken();   // ⬅️ ДОБАВЛЕНО
    }
    return map;
  }

  static Future<void> logout() async {
    try {
      await ApiClient.post('/api/auth/logout');
    } catch (_) {}
    await AppConfig.clearJwtToken();
    await AppConfig.clearSessionCookie();
  }

  static Future<Map<String, dynamic>?> checkMe() async {
    final hosts = <String>[];
    if (AppConfig.apiHost.isNotEmpty) hosts.add(AppConfig.apiHost);
    if (AppConfig.bootstrapHost.isNotEmpty &&
        !hosts.contains(AppConfig.bootstrapHost)) {
      hosts.add(AppConfig.bootstrapHost);
    }
    for (final h in AppConfig.getAllApiHosts()) {
      if (!hosts.contains(h)) hosts.add(h);
    }
    for (final host in hosts) {
      try {
        final data = await ApiClient.getOnHost('/api/auth/me', host, withAuth: true);
        if (data is Map && data['is_authenticated'] == true) {
          final client = data['client'];
          if (client is Map) {
            debugPrint('AUTH: авторизован через $host');
            return Map<String, dynamic>.from(client);
          }
        }
      } catch (_) {}
    }
    return null;
  }

  /// ⭐ Обновление профиля (имя/дата рождения). Лимиты — на сервере.
  static Future<Map<String, dynamic>> updateProfile({
    required String phone,
    String? name,
    String? birthday,
  }) async {
    final body = <String, dynamic>{'phone': phone};
    if (name != null) body['name'] = name;
    if (birthday != null) body['birthday'] = birthday;
    try {
      final data = await ApiClient.put('/api/client/profile', body: body);
      if (data is Map) return Map<String, dynamic>.from(data);
      return {'status': 'error', 'error': 'Неожиданный ответ'};
    } catch (e) {
      return {'status': 'error', 'error': e.toString()};
    }
  }

  static Future<bool> isTokenValid() async {
    final cookie = await AppConfig.getSessionCookie();
    if (cookie != null && cookie.isNotEmpty) return true;
    final token = await AppConfig.getJwtToken();
    return token != null && token.isNotEmpty;
  }

  static Future<List<Map<String, dynamic>>> getPublicReviews() async {
    try {
      final data = await ApiClient.get('/api/reviews/public', withAuth: false);
      if (data is Map && data['reviews'] is List) {
        return (data['reviews'] as List)
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      }
      return [];
    } catch (_) {
      return [];
    }
  }
}
