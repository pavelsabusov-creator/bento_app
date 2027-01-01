import 'dart:async';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config.dart';
import 'local_notif_service.dart';
import 'order_service.dart';

class ReminderService {
  static const String _reviewPrefix = 'review_reminder_';
  static Future<void>? _reviewCheckFuture;
  static int _reviewRequestSeq = 0;
  static int _cityGeneration = 0;

  static Future<bool> _isAuthorized() async {
    return AppConfig.isAuthActive();
  }

  static Future<void> cancelAll() async {
    _cityGeneration++;
    _reviewRequestSeq++;
    _reviewCheckFuture = null;
    try {
      await LocalNotifService.cancelAll();
    } catch (e) {
      debugPrint('Reminder cancelAll error: $e');
    }
  }

  static Future<bool> _hasSelectedCity() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final id = prefs.get(AppConfig.prefsCityIdKey);
      return id != null && id.toString().trim().isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  static String _cityScope() {
    final host = AppConfig.apiHost.trim();
    if (host.isEmpty) return 'none';
    return host.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_');
  }

  static String _reviewPrefKey(int orderId) =>
      '$_reviewPrefix${_cityScope()}_$orderId';

  static int _stableHash(String value) {
    var hash = 0;
    for (final code in value.codeUnits) {
      hash = (hash * 31 + code) & 0x7fffffff;
    }
    return hash;
  }

  static Future<void> init() async {
    await LocalNotifService.init();
  }

  // ═══════ КОРЗИНА ═══════
  static Future<void> onCartChanged({required bool isEmpty}) async {
    try {
      debugPrint('[Reminder] onCartChanged isEmpty=$isEmpty');
      if (isEmpty || !await _isAuthorized() || !await _hasSelectedCity()) {
        await cancelCartReminder();
        return;
      }
      // Инициализация уведомлений должна завершиться до первого планирования
      await LocalNotifService.init();
      // Перепланируем каждый раз: снимаем старое и ставим заново через 20 минут
      await LocalNotifService.cancel(7001);
      final when = DateTime.now().add(const Duration(minutes: 20));
      debugPrint('[Reminder] cart schedule at $when');
      final ok = await LocalNotifService.schedule(
        id: 7001,
        title: 'Бэнто',
        body: '🍣 В корзине остались товары — продолжим оформление?',
        when: when,
        payload: 'cart',
      );
      if (!ok) debugPrint('[Reminder] cart schedule failed');
    } catch (e) {
      debugPrint('[Reminder] onCartChanged error: $e');
    }
  }

  static Future<void> cancelCartReminder() async {
    try {
      await LocalNotifService.cancel(7001);
    } catch (_) {}
  }

  // ═══════ ОТЗЫВ ═══════
  /// id локального уведомления-напоминания об отзыве для заказа
  /// (уникален для выбранного филиала, чтобы заказы разных городов не пересекались).
  static int reviewNotificationId(int orderId) {
    final hostHash = _stableHash(AppConfig.apiHost);
    final value = (hostHash ^ orderId) & 0x3fffffff;
    return 8000 + (value % 990000000);
  }

  /// Отменяет запланированное напоминание об отзыве и помечает заказ обработанным.
  static Future<void> cancelReviewReminder(int orderId) async {
    try {
      await LocalNotifService.cancel(reviewNotificationId(orderId));
      // Совместимость с напоминаниями старой версии без привязки к филиалу.
      await LocalNotifService.cancel(8000 + (orderId % 1000000));
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_reviewPrefKey(orderId), true);
    } catch (e) {
      debugPrint('Review reminder cancel error: $e');
    }
  }

  /// Смена города: отменяем все напоминания старого филиала и строим для нового.
  static Future<void> onCityChanged() async {
    _cityGeneration++;
    _reviewRequestSeq++;
    _reviewCheckFuture = null;
    try {
      await cancelCartReminder();
      await LocalNotifService.cancelByPayload('reviews');
    } catch (e) {
      debugPrint('Reminder onCityChanged cancel error: $e');
    }
    if (!await _isAuthorized()) {
      await cancelAll();
      return;
    }
    try {
      await checkReviewReminders();
    } catch (e) {
      debugPrint('Reminder onCityChanged check error: $e');
    }
  }

  /// Проверяет выполненные заказы без отзыва и планирует напоминание.
  /// Можно передать уже загруженный список заказов, чтобы не делать лишний запрос.
  static Future<void> checkReviewReminders({
    List<Map<String, dynamic>>? orders,
  }) {
    final running = _reviewCheckFuture;
    if (running != null) return running;
    final requestId = ++_reviewRequestSeq;
    final future = _checkReviewReminders(orders: orders);
    _reviewCheckFuture = future;
    unawaited(future.whenComplete(() {
      if (_reviewRequestSeq == requestId) _reviewCheckFuture = null;
    }));
    return future;
  }

  static Future<void> _checkReviewReminders({
    List<Map<String, dynamic>>? orders,
  }) async {
    final generation = _cityGeneration;
    try {
      if (!await _isAuthorized()) return;
      if (!await _hasSelectedCity()) return;
      final list = orders ?? await OrderService.getOrders(limit: 50);
      if (generation != _cityGeneration) return;
      final prefs = await SharedPreferences.getInstance();
      final now = DateTime.now();
      var dueOffsetMinutes = 1;

      for (final o in list) {
        if (generation != _cityGeneration) return;
        final rawId = o['id'];
        final oid = rawId is int ? rawId : int.tryParse('$rawId') ?? 0;
        if (oid == 0) continue;

        final status = (o['status'] ?? '').toString();
        final hasReview = o['has_review'] == true;
        final key = _reviewPrefKey(oid);
        if (status != 'Выполнен') continue;

        // Отзыв уже оставлен — снимаем ранее запланированное напоминание
        if (hasReview) {
          await cancelReviewReminder(oid);
          continue;
        }

        if (prefs.getBool(key) == true) continue;

        final completedAt = _parseDate(o['completed_at']) ?? now;

        // Слишком старые заказы не напоминаем (чтобы не было пачки уведомлений)
        if (now.difference(completedAt) > const Duration(days: 3)) {
          await prefs.setBool(key, true);
          continue;
        }

        // Дата и время заказа/выполнения для текста напоминания
        final orderTime = _parseDate(o['completed_at']) ??
            _parseDate(o['created_at']) ??
            completedAt;
        final orderTimeText = _formatDateTime(orderTime);
        final orderNo = o['order_number'] ?? oid;

        var remindAt = _nextDayRandom12to20(completedAt);
        if (!remindAt.isAfter(now)) {
          // Плановое время уже прошло — напомним при следующей возможности
          remindAt = now.add(Duration(minutes: dueOffsetMinutes));
          dueOffsetMinutes++;
        }

        final notificationId = reviewNotificationId(oid);
        final ok = await LocalNotifService.schedule(
          id: notificationId,
          title: 'Бэнто',
          body: '⭐ Заказ №$orderNo от $orderTimeText. Понравилось? Оставьте отзыв',
          when: remindAt,
          payload: 'reviews',
        );
        if (generation != _cityGeneration) {
          if (ok) await LocalNotifService.cancel(notificationId);
          return;
        }
        if (ok) {
          await prefs.setBool(key, true);
        }
      }
    } catch (e) {
      debugPrint('Review reminder error: $e');
    }
  }

  static String _formatDateTime(DateTime dt) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(dt.day)}.${two(dt.month)}.${dt.year} ${two(dt.hour)}:${two(dt.minute)}';
  }

  static DateTime _nextDayRandom12to20(DateTime completedAt) {
    final base = DateTime(completedAt.year, completedAt.month, completedAt.day)
        .add(const Duration(days: 1));
    final hour = 12 + Random().nextInt(8); // 12..19
    final minute = Random().nextInt(60);
    return DateTime(base.year, base.month, base.day, hour, minute);
  }

  static DateTime? _parseDate(dynamic v) {
    if (v == null) return null;
    final s = v.toString().trim();
    if (s.isEmpty) return null;
    return DateTime.tryParse(s.replaceFirst(' ', 'T'));
  }
}
