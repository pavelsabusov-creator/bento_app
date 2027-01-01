import 'dart:convert';
import 'dart:io' show Platform;

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../config.dart';
import 'push_service.dart';

/// Сервис FCM.
/// ⭐ Токен отправляется на ВСЕ VPS (оба города),
///   чтобы пуш о заказе приходил независимо от выбранного города.
class FcmService {
  static final FirebaseMessaging _messaging = FirebaseMessaging.instance;
  static String? _currentToken;
  static String? _lastPhone;

  static String? get currentToken => _currentToken;

  static Future<void> init({required String phone}) async {
    if (!await AppConfig.isAuthActive()) {
      debugPrint('FcmService: не авторизован — инициализация отложена');
      return;
    }
    _lastPhone = phone;
    if (Platform.isIOS) {
      // На iOS храним именно APNs-токен в отдельной колонке apns_token.
      await PushService.refreshToken();
      return;
    }
    try {
      final settings = await _messaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );
      debugPrint('FCM permission: ${settings.authorizationStatus}');

      _currentToken = await _messaging.getToken();
      debugPrint('FCM token: $_currentToken');

      if (_currentToken != null && _currentToken!.isNotEmpty) {
        await _sendTokenToAllServers(phone: phone, token: _currentToken!);
        await _saveTokenLocally(_currentToken!);
      }

      _messaging.onTokenRefresh.listen((newToken) async {
        debugPrint('FCM token refreshed: $newToken');
        if (!await AppConfig.isAuthActive()) return;
        _currentToken = newToken;
        await _saveTokenLocally(newToken);
        if (_lastPhone != null) {
          await _sendTokenToAllServers(phone: _lastPhone!, token: newToken);
        }
      });

      FirebaseMessaging.onMessage.listen((RemoteMessage message) async {
        if (!await AppConfig.isAuthActive()) return;
        debugPrint('FCM onMessage: ${message.notification?.title} / ${message.notification?.body}');
        debugPrint('FCM data: ${message.data}');
      });

      FirebaseMessaging.onMessageOpenedApp.listen((RemoteMessage message) async {
        if (!await AppConfig.isAuthActive()) return;
        debugPrint('FCM opened from background: ${message.data}');
      });
    } catch (e) {
      debugPrint('FcmService.init error: $e');
    }
  }

  /// ⭐ Повторно отправить сохранённый токен на все VPS.
  /// Вызывать после смены города или при старте.
  static Future<void> resendToAllServers() async {
    if (!await AppConfig.isAuthActive()) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      _currentToken ??= prefs.getString(AppConfig.prefsFcmTokenKey);
      _lastPhone ??= prefs.getString(AppConfig.prefsClientPhoneKey);
    } catch (_) {}
    if (_currentToken != null && _lastPhone != null) {
      await _sendTokenToAllServers(phone: _lastPhone!, token: _currentToken!);
    }
  }

  static Future<void> _saveTokenLocally(String token) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(AppConfig.prefsFcmTokenKey, token);
    } catch (e) {
      debugPrint('FCM save token error: $e');
    }
  }

  static Future<void> _sendTokenToAllServers({
    required String phone,
    required String token,
  }) async {
    if (!await AppConfig.isAuthActive()) return;
    final hosts = <String>{};
    if (AppConfig.apiHost.isNotEmpty) hosts.add(AppConfig.apiHost);
    hosts.addAll(AppConfig.getAllApiHosts());

    for (final host in hosts) {
      await _sendTokenToOne(host: host, phone: phone, token: token);
    }
  }

  static Future<void> _sendTokenToOne({
    required String host,
    required String phone,
    required String token,
  }) async {
    try {
      final uri = Uri.parse('$host/api/client/fcm_token');
      final resp = await http
          .post(
            uri,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'phone': phone, 'token': token}),
          )
          .timeout(const Duration(seconds: 15));
      debugPrint('FCM token → $host: ${resp.statusCode}');
    } catch (e) {
      debugPrint('FCM token → $host error: $e');
    }
  }
}