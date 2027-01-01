import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tz;
import 'package:timezone/timezone.dart' as tz;
import '../config.dart';
import 'notification_navigation.dart';

class LocalNotifService {
  static final FlutterLocalNotificationsPlugin _plugin =
  FlutterLocalNotificationsPlugin();
  static bool _initialized = false;
  static Future<void>? _initFuture;
  static int _notifCounter = 0;

  static const String channelId = 'bento_orders_v4';
  static const String channelName = 'Заказы (v4)';
  static const String channelDescription = 'Уведомления о статусе заказов';

  static Future<void> init() {
    if (_initialized) return Future.value();
    return _initFuture ??= _doInit();
  }

  static Future<void> _doInit() async {
    tz.initializeTimeZones();

    const android = AndroidInitializationSettings('ic_stat_bento');
    const ios = DarwinInitializationSettings(
      requestAlertPermission: true,
      requestBadgePermission: true,
      requestSoundPermission: true,
    );
    const settings = InitializationSettings(android: android, iOS: ios);

    await _plugin.initialize(
      settings,
      onDidReceiveNotificationResponse: (NotificationResponse response) {
        _handlePayload(response.payload);
      },
    );

    try {
      final launchDetails = await _plugin.getNotificationAppLaunchDetails();
      if (launchDetails?.didNotificationLaunchApp == true) {
        _handlePayload(launchDetails?.notificationResponse?.payload);
      }
    } catch (e) {
      debugPrint('[Notif] launch details error: $e');
    }

    const AndroidNotificationChannel channel = AndroidNotificationChannel(
      channelId,
      channelName,
      description: channelDescription,
      importance: Importance.max,
      playSound: true,
      enableVibration: true,
      showBadge: true,
    );

    final androidImpl = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();

    if (androidImpl != null) {
      await androidImpl.createNotificationChannel(channel);
      // ⭐ Запросы разрешений здесь НЕ делаем — они должны идти после runApp ⭐
    }

    _initialized = true;
    debugPrint('LocalNotifService initialized, channel=$channelId');
  }

  static void _handlePayload(String? payload) {
    final value = payload?.trim() ?? '';
    if (value.isEmpty) return;
    unawaited(_openPayloadIfAuthorized(value));
  }

  static Future<void> _openPayloadIfAuthorized(String payload) async {
    if (!await AppConfig.isAuthActive()) return;
    NotificationNavigation.open(payload);
  }

  /// Запрашивает разрешение на уведомления ПОСЛЕ первого кадра (не до runApp!).
  /// Разрешение на точные будильники не требуется: напоминания планируются
  /// через неточные будильники (inexactAllowWhileIdle).
  static Future<void> requestPermissions() async {
    if (!_initialized) await init();

    final androidImpl = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    if (androidImpl != null) {
      try {
        await androidImpl.requestNotificationsPermission();
      } catch (_) {}
    }

    final iosImpl = _plugin.resolvePlatformSpecificImplementation<
        IOSFlutterLocalNotificationsPlugin>();
    if (iosImpl != null) {
      try {
        await iosImpl.requestPermissions(
          alert: true,
          badge: true,
          sound: true,
        );
      } catch (_) {}
    }
  }

  static Future<void> show({
    required int id,
    required String title,
    required String body,
    String? payload,
  }) async {
    try {
      if (!await AppConfig.isAuthActive()) {
        debugPrint('[Notif] show skipped: не авторизован');
        return;
      }
      if (!_initialized) await init();

      _notifCounter++;
      final uniqueId = ((id % 1000000) * 1000 + (_notifCounter % 1000)).abs();

      const androidDetails = AndroidNotificationDetails(
        channelId,
        channelName,
        channelDescription: channelDescription,
        importance: Importance.max,
        priority: Priority.max,
        playSound: true,
        enableVibration: true,
        category: AndroidNotificationCategory.message,
        icon: 'ic_stat_bento',
        visibility: NotificationVisibility.public,
      );
      const iosDetails = DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
        presentBanner: true,
      );
      const details = NotificationDetails(android: androidDetails, iOS: iosDetails);

      await _plugin.show(uniqueId, title, body, details, payload: payload);
    } catch (e) {
      debugPrint('[Notif] show ERROR id=$id: $e');
    }
  }

  // ⭐ Отложенное уведомление (для напоминалок) ⭐
  // Возвращает true, если удалось запланировать.
  static Future<bool> schedule({
    required int id,
    required String title,
    required String body,
    required DateTime when,
    String? payload,
  }) async {
    try {
      if (!await AppConfig.isAuthActive()) {
        debugPrint('[Notif] schedule skipped: не авторизован');
        return false;
      }
      if (!_initialized) await init();

      const androidDetails = AndroidNotificationDetails(
        channelId,
        channelName,
        channelDescription: channelDescription,
        importance: Importance.max,
        priority: Priority.max,
        playSound: true,
        enableVibration: true,
        category: AndroidNotificationCategory.message,
        icon: 'ic_stat_bento',
        visibility: NotificationVisibility.public,
      );
      const iosDetails = DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
        presentBanner: true,
      );
      const details = NotificationDetails(android: androidDetails, iOS: iosDetails);

      // ⭐ Работаем без разрешения SCHEDULE_EXACT_ALARM: неточный будильник
      //    не требует отдельного разрешения и срабатывает с небольшой задержкой.
      await _plugin.zonedSchedule(
        id,
        title,
        body,
        tz.TZDateTime.from(when.toUtc(), tz.UTC),
        details,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        uiLocalNotificationDateInterpretation:
        UILocalNotificationDateInterpretation.absoluteTime,
        payload: payload,
      );
      debugPrint('[Notif] schedule OK id=$id when=$when');
      return true;
    } catch (e) {
      debugPrint('[Notif] schedule ERROR id=$id: $e');
      return false;
    }
  }

  static Future<void> cancel(int id) async {
    try {
      if (!_initialized) await init();
      await _plugin.cancel(id);
    } catch (e) {
      debugPrint('[Notif] cancel ERROR id=$id: $e');
    }
  }

  /// Отменяет все запланированные уведомления с указанным payload.
  /// Используется при смене города, чтобы напоминания старого филиала не сработали.
  static Future<void> cancelByPayload(String payload) async {
    try {
      if (!_initialized) await init();
      final pending = await _plugin.pendingNotificationRequests();
      for (final request in pending) {
        if ((request.payload ?? '') == payload) {
          await _plugin.cancel(request.id);
        }
      }
    } catch (e) {
      debugPrint('[Notif] cancelByPayload ERROR payload=$payload: $e');
    }
  }

  /// Отменяет все локальные уведомления (запланированные и показанные).
  static Future<void> cancelAll() async {
    try {
      if (!_initialized) await init();
      await _plugin.cancelAll();
    } catch (e) {
      debugPrint('[Notif] cancelAll ERROR: $e');
    }
  }
}
