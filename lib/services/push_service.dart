import 'dart:async';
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

/// Чистая проверка принадлежности пуша выбранному филиалу.
bool pushDataMatchesCity(
  Map<String, dynamic> data, {
  required String currentCityId,
  required String currentCityName,
}) {
  final pushBranchId = (data['branch_id'] ?? '').toString().trim();
  if (pushBranchId.isNotEmpty) {
    return currentCityId.isNotEmpty && pushBranchId == currentCityId;
  }

  final pushCity = (data['city'] ?? '').toString().trim();
  if (pushCity.isNotEmpty) {
    return currentCityName.isNotEmpty && pushCity == currentCityName;
  }
  return true;
}

/// Проверяет, относится ли пуш к выбранному сейчас городу/филиалу.
/// Основной фильтр — branch_id; для старых серверов остаётся fallback по city.
Future<bool> isPushForCurrentCity(RemoteMessage message) async {
  try {
    final prefs = await SharedPreferences.getInstance();
    final currentId = (prefs.get(AppConfig.prefsCityIdKey) ?? '').toString().trim();
    final currentCity = (prefs.get(AppConfig.prefsCityNameKey) ?? '').toString().trim();
    return pushDataMatchesCity(
      message.data,
      currentCityId: currentId,
      currentCityName: currentCity,
    );
  } catch (_) {
    return true;
  }
}

Future<bool> _isPushAuthorized() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(AppConfig.prefsAuthActiveKey) != true) return false;
    final cookie = prefs.getString(AppConfig.prefsSessionCookieKey) ?? '';
    final jwt = prefs.getString(AppConfig.prefsJwtTokenKey) ?? '';
    return cookie.isNotEmpty || jwt.isNotEmpty;
  } catch (_) {
    return false;
  }
}

/// Фоновый обработчик (приложение свёрнуто/закрыто)
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  try {
    WidgetsFlutterBinding.ensureInitialized();
    if (!await _isPushAuthorized()) {
      debugPrint('PushService background: не авторизован — пуш пропущен');
      return;
    }

    final title = (message.data['title'] ?? '').toString();
    final body = (message.data['body'] ?? '').toString();

    if (!await isPushForCurrentCity(message)) {
      debugPrint('PushService background: пуш другого филиала — пропущен');
      return;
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
  static Future<void>? _refreshFuture;
  static Future<void>? _apnsRefreshFuture;
  static final Set<String> _sentTokenKeys = <String>{};
  static String? _nativeApnsTokenCache;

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
              // Только сохраняем токен. Повторный вызов refreshApnsToken()
              // отсюда создавал бесконечный цикл регистрации APNs.
              _nativeApnsTokenCache = token;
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
          if (!await _isPushAuthorized()) {
            debugPrint('PushService: не авторизован — пуш пропущен');
            return;
          }
          final title = (message.data['title'] ?? '').toString();
          final body = (message.data['body'] ?? '').toString();

          if (!await isPushForCurrentCity(message)) {
            debugPrint('PushService: пуш другого филиала — пропущен');
            return;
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
      FirebaseMessaging.onMessageOpenedApp.listen((RemoteMessage message) async {
        if (!await _isPushAuthorized()) return;
        final target = notificationTargetForMessage(message);
        if (target != null) NotificationNavigation.open(target);
      });

      // Запуск приложения по нажатию на FCM-пуш из закрытого состояния
      try {
        final initial = await FirebaseMessaging.instance.getInitialMessage();
        if (initial != null && await _isPushAuthorized()) {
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

  static Future<void> _sendTokenToHosts({
    required String phone,
    required String token,
    required bool isIos,
  }) async {
    final hosts = <String>{AppConfig.apiHost};
    for (final h in AppConfig.getAllApiHosts()) {
      if (h.isNotEmpty) hosts.add(h);
    }
    var sent = 0;
    for (final host in hosts) {
      final key = '$host|$phone|$token|${isIos ? 'ios' : 'android'}';
      if (_sentTokenKeys.contains(key)) continue;
      try {
        await ApiClient.postOnHost(
          '/api/client/fcm_token',
          host,
          body: {
            'phone': phone,
            'token': token,
            if (isIos) 'platform': 'ios',
          },
          withAuth: true,
        );
        _sentTokenKeys.add(key);
        sent++;
      } catch (_) {}
    }
    if (sent > 0) {
      debugPrint('PushService: токен отправлен на $sent хост(ов)');
    }
  }

  static Future<void> refreshToken() {
    if (Platform.isIOS) return refreshApnsToken();
    final running = _refreshFuture;
    if (running != null) return running;
    final future = _refreshAndroidToken().whenComplete(() {
      _refreshFuture = null;
    });
    _refreshFuture = future;
    return future;
  }

  static Future<void> _refreshAndroidToken() async {
    try {
      if (!await _isPushAuthorized()) {
        debugPrint('PushService: не авторизован — токен не отправляем');
        return;
      }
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

      await _sendTokenToHosts(phone: phone, token: token, isIos: false);
    } catch (e) {
      debugPrint('PushService: ошибка отправки токена: $e');
    }
  }

  static Future<void> refreshApnsToken() {
    if (!Platform.isIOS) return Future.value();
    final running = _apnsRefreshFuture;
    if (running != null) return running;
    final future = _refreshApnsTokenInternal().whenComplete(() {
      _apnsRefreshFuture = null;
    });
    _apnsRefreshFuture = future;
    return future;
  }

  /// Полностью снимает устройство с пуш-рассылок при выходе/потере авторизации.
  static Future<void> clearOnLogout() async {
    await AppConfig.setAuthActive(false);
    try {
      final phone = await AppConfig.getClientPhone();
      if (phone != null && phone.isNotEmpty) {
        final hosts = <String>{
          if (AppConfig.apiHost.isNotEmpty) AppConfig.apiHost,
          ...AppConfig.getAllApiHosts(),
        };
        for (final host in hosts) {
          try {
            await ApiClient.postOnHost(
              '/api/client/fcm_token',
              host,
              body: {'phone': phone, 'token': ''},
              withAuth: true,
            );
          } catch (_) {}
        }
      }
    } catch (e) {
      debugPrint('PushService: clear server token error: $e');
    }
    _sentTokenKeys.clear();
    _nativeApnsTokenCache = null;
    try {
      await FirebaseMessaging.instance.deleteToken();
    } catch (e) {
      debugPrint('PushService: deleteToken error: $e');
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(AppConfig.prefsFcmTokenKey);
    } catch (_) {}
  }

  static Future<void> _refreshApnsTokenInternal() async {
    try {
      if (!await _isPushAuthorized()) {
        debugPrint('PushService: не авторизован — APNs-токен не отправляем');
        return;
      }
      final phone = await AppConfig.getClientPhone();
      if (phone == null || phone.isEmpty) {
        debugPrint('PushService: нет телефона (не авторизован)');
        return;
      }

      // Сначала пробуем уже полученный нативный APNs-токен.
      String? apnsToken = _nativeApnsTokenCache;
      if (apnsToken == null || apnsToken.isEmpty) {
        apnsToken = await _nativeApnsToken(requestRegistration: true);
      }
      if (apnsToken == null || apnsToken.isEmpty) {
        try {
          apnsToken = await FirebaseMessaging.instance.getAPNSToken();
        } catch (_) {}
      }
      for (var i = 0; i < 20 && (apnsToken == null || apnsToken.isEmpty); i++) {
        await Future.delayed(const Duration(seconds: 1));
        apnsToken = _nativeApnsTokenCache;
        if (apnsToken == null || apnsToken.isEmpty) {
          apnsToken = await _nativeApnsToken();
        }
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
      _nativeApnsTokenCache = apnsToken;

      await _sendTokenToHosts(phone: phone, token: apnsToken, isIos: true);
    } catch (e) {
      debugPrint('PushService: ошибка отправки APNs-токена: $e');
    }
  }
}
