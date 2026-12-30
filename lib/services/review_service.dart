import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../config.dart';

class ReviewService {
  /// Отправка отзыва. VPS читает request.form (multipart),
  /// поэтому шлём form-data даже без фото.
  static Future<Map<String, dynamic>> create({
    required int orderId,
    required int rating,
    required String sentiment,
    required String text,
  }) async {
    try {
      final base = AppConfig.apiHost;
      if (base.isEmpty) {
        return {'status': 'error', 'error': 'API host не установлен'};
      }

      final uri = Uri.parse('$base/api/reviews/create');
      final req = http.MultipartRequest('POST', uri);

      // ⭐ Авторизация: и JWT, и cookie-сессия (как у ApiClient) ⭐
      final token = await AppConfig.getJwtToken();
      final cookie = await AppConfig.getSessionCookie();

      if (token != null && token.isNotEmpty) {
        req.headers['Authorization'] = 'Bearer $token';
      }
      if (cookie != null && cookie.isNotEmpty) {
        req.headers['Cookie'] = cookie;
      }
      req.headers['Accept'] = 'application/json, text/plain, */*';
      req.headers['Origin'] = base;
      req.headers['Referer'] = '$base/';

      req.fields['order_id'] = orderId.toString();
      req.fields['rating'] = rating.toString();
      req.fields['sentiment'] = sentiment;
      req.fields['text'] = text;

      final streamed = await req.send().timeout(const Duration(seconds: 30));
      final body = await streamed.stream.bytesToString();

      dynamic json;
      try {
        json = body.isNotEmpty ? jsonDecode(body) : null;
      } catch (_) {
        json = null;
      }

      // ⭐ Временный лог для диагностики (убрать после проверки) ⭐
      if (streamed.statusCode != 200) {
        debugPrint('REVIEW ERROR ${streamed.statusCode}: $body');
      }

      if (streamed.statusCode >= 200 && streamed.statusCode < 300) {
        if (json is Map) return Map<String, dynamic>.from(json);
        return {'status': 'error', 'error': 'Неожиданный ответ'};
      }

      final msg = (json is Map && json['error'] != null)
          ? json['error'].toString()
          : 'HTTP ${streamed.statusCode}';
      return {'status': 'error', 'error': msg};
    } catch (e) {
      return {'status': 'error', 'error': e.toString()};
    }
  }

  static Future<Map<String, dynamic>> delete(int reviewId) async {
    try {
      final base = AppConfig.apiHost;
      final uri = Uri.parse('$base/api/reviews/delete');
      final token = await AppConfig.getJwtToken();

      final res = await http
          .post(
        uri,
        headers: {
          'Content-Type': 'application/json',
          'Accept': 'application/json',
          if (token != null && token.isNotEmpty)
            'Authorization': 'Bearer $token',
        },
        body: jsonEncode({'review_id': reviewId}),
      )
          .timeout(const Duration(seconds: 20));

      dynamic json;
      try {
        json = res.body.isNotEmpty ? jsonDecode(res.body) : null;
      } catch (_) {
        json = null;
      }

      if (res.statusCode >= 200 && res.statusCode < 300) {
        if (json is Map) return Map<String, dynamic>.from(json);
        return {'status': 'ok'};
      }
      final msg = (json is Map && json['error'] != null)
          ? json['error'].toString()
          : 'HTTP ${res.statusCode}';
      return {'status': 'error', 'error': msg};
    } catch (e) {
      return {'status': 'error', 'error': e.toString()};
    }
  }
}
