import 'dart:io' show Platform;

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../api/api_client.dart';
import '../config.dart';
import 'local_notif_service.dart';
import 'notification_navigation.dart';

String? notificationTargetForMessage(RemoteMessage message) {
  final data = message.data;
  final type = (data['type'] ?? '').toString().toLowerCase();
  final action = (data['action'] ?? data['screen'] ?? '').toString().toLowerCase();
  if (action == 'cart' || type == 'cart' || type == 'cart_reminder') {
    return 'cart';
  }
  if (action == 'orders' || type == 'order_status' || data['order_id'] != null) {
    return 'orders';
  }
  if (action == 'reviews' || type == 'review' || type == 'review_reminder') {
    return 'reviews';
  }
  return null;
}

/// Фоновый обработчик (приложение свёрнуто/закрыто)
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  try {
    WidgetsFlutterBinding.ensureInitialized();

    final title = (message.data['title'] ?? '').toString();
    final body = (message.data['body'] ?? '').toString();
    final city = (message.data['city'] ?? '').toString().trim();

    if (city.isNotEmpty) {
      final prefs = await SharedPreferences.getInstance();
      final current = prefs.getString(AppConfig.prefsCityNameKey) ?? '';
      if (current.isNotEmpty && city != current) {
        return;
      }
    }

    if (title.isNotEmpty || body.isNotEmpty) {
      await LocalNotifService.show(
        id: message.hashCode,
        title: title.isNotEmpty ? title : 'Бэнто',
        body: body,
        payload: notificationTargetForMessage(message),
      );
    }
  } catch (e) {
    debugPrint('PushService background error: $e');
  }
}

class PushService {
  static const MethodChannel _apnsChannel = MethodChannel('ru.bento.app/apns');

  static Future<String?> _nativeApnsToken({bool requestRegistration = false}) async {
    if (!Platform.isIOS) return null;
    try {
      if (requestRegistration) {
        await _apnsChannel.invokeMethod('register');
      }
      final token = await _apnsChannel.invokeMethod<String>('getApnsToken');
      if (token != null && token.trim().isNotEmpty) {
        return token.trim();
      }
    } catch (e) {
      debugPrint('PushService: native APNs error: $e');
    }
    return null;
  }

  static Future<void> init() async {
    try {
      if (Platform.isIOS) {
        _apnsChannel.setMethodCallHandler((call) async {
          if (call.method == 'apnsToken') {
            final token = (call.arguments ?? '').toString().trim();
            if (token.isNotEmpty) {
              await refreshApnsToken();
            }
          }
          return null;
        });
      }
      final messaging = FirebaseMessaging.instance;

      // ⭐ Разрешение НЕ запрашиваем здесь — оно выдаётся через модалку в main.dart

      FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);

      await refreshToken();
      messaging.onTokenRefresh.listen((_) => refreshToken());

      FirebaseMessaging.onMessage.listen((RemoteMessage message) async {
        try {
          final title = (message.data['title'] ?? '').toString();
          final body = (message.data['body'] ?? '').toString();
          final city = (message.data['city'] ?? '').toString().trim();

          if (city.isNotEmpty) {
            final current = await AppConfig.getSavedCityName();
            if (current.isNotEmpty && city != current) {
              debugPrint('PushService: пуш чужого города — пропущен');
              return;
            }
          }

          if (title.isNotEmpty || body.isNotEmpty) {
            await LocalNotifService.show(
              id: message.hashCode,
              title: title.isNotEmpty ? title : 'Бэнто',
              body: body,
              payload: notificationTargetForMessage(message),
            );
          }
        } catch (e) {
          debugPrint('PushService onMessage error: $e');
        }
      });

      // Нажатие на системный FCM-пуш (если приложение было в фоне)
      FirebaseMessaging.onMessageOpenedApp.listen((RemoteMessage message) {
        final target = notificationTargetForMessage(message);
        if (target != null) NotificationNavigation.open(target);
      });

      // Запуск приложения по нажатию на FCM-пуш из закрытого состояния
      try {
        final initial = await FirebaseMessaging.instance.getInitialMessage();
        if (initial != null) {
          final target = notificationTargetForMessage(initial);
          if (target != null) NotificationNavigation.open(target);
        }
      } catch (e) {
        debugPrint('PushService initial message error: $e');
      }
    } catch (e) {
      debugPrint('PushService init error: $e');
    }
  }

  static Future<void> refreshToken() async {
    if (Platform.isIOS) {
      await refreshApnsToken();
      return;
    }
    try {
      final token = await FirebaseMessaging.instance.getToken();
      if (token == null || token.isEmpty) {
        debugPrint('PushService: токен пустой');
        return;
      }

      final phone = await AppConfig.getClientPhone();
      if (phone == null || phone.isEmpty) {
        debugPrint('PushService: нет телефона (не авторизован)');
        return;
      }

      final hosts = <String>{AppConfig.apiHost};
      for (final h in AppConfig.getAllApiHosts()) {
        if (h.isNotEmpty) hosts.add(h);
      }
      for (final host in hosts) {
        try {
          await ApiClient.postOnHost(
            '/api/client/fcm_token',
            host,
            body: {'phone': phone, 'token': token},
            withAuth: true,
          );
        } catch (_) {}
      }
      debugPrint('PushService: FCM-токен отправлен');
    } catch (e) {
      debugPrint('PushService: ошибка отправки токена: $e');
    }
  }

  static Future<void> refreshApnsToken() async {
    try {
      final phone = await AppConfig.getClientPhone();
      if (phone == null || phone.isEmpty) {
        debugPrint('PushService: нет телефона (не авторизован)');
        return;
      }

      // Сначала пробуем нативный APNs-токен, затем Firebase/FCM.
      String? apnsToken = await _nativeApnsToken(requestRegistration: true);
      try {
        await FirebaseMessaging.instance.getToken();
      } catch (_) {}
      if (apnsToken == null || apnsToken.isEmpty) {
        try {
          apnsToken = await FirebaseMessaging.instance.getAPNSToken();
        } catch (_) {}
      }
      for (var i = 0; i < 20 && (apnsToken == null || apnsToken.isEmpty); i++) {
        await Future.delayed(const Duration(seconds: 1));
        apnsToken = await _nativeApnsToken();
        if (apnsToken == null || apnsToken.isEmpty) {
          try {
            apnsToken = await FirebaseMessaging.instance.getAPNSToken();
          } catch (_) {}
        }
      }
      if (apnsToken == null || apnsToken.isEmpty) {
        debugPrint('PushService: APNs-токен пустой');
        return;
      }

      final hosts = <String>{AppConfig.apiHost};
      for (final h in AppConfig.getAllApiHosts()) {
        if (h.isNotEmpty) hosts.add(h);
      }
      for (final host in hosts) {
        try {
          await ApiClient.postOnHost(
            '/api/client/fcm_token',
            host,
            body: {
              'phone': phone,
              'token': apnsToken,
              'platform': 'ios',
            },
            withAuth: true,
          );
        } catch (_) {}
      }
      debugPrint('PushService: APNs-токен отправлен');
    } catch (e) {
      debugPrint('PushService: ошибка отправки APNs-токена: $e');
    }
  }
}
