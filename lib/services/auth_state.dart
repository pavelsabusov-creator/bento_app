import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';

import '../config.dart';
import 'auth_service.dart';
import 'snack_service.dart';
import '../screens/auth/login_screen.dart';
import 'push_service.dart';
import 'reminder_service.dart';

/// Глобальное состояние авторизации.
/// Хранит: авторизован ли клиент, данные клиента.
/// Уведомляет подписчиков при изменении — иконка профиля в шапке/меню
/// перерисовывается автоматически.
class AuthState extends ChangeNotifier {
  Map<String, dynamic>? client;
  bool loading = false;
  bool _initialized = false;
  Future<void>? _initFuture;

  bool get isAuthenticated => client != null;
  int get bonus => (client?['bonus'] is num) ? (client!['bonus'] as num).toInt() : 0;
  String get name => client?['name']?.toString() ?? '';
  String get phone => client?['phone']?.toString() ?? '';
  bool get isBlocked => (client?['is_blocked'] == 1);

  /// Первичная проверка (при старте приложения).
  /// Идемпотентна: повторный вызов дожидается уже запущенной проверки,
  /// а не делает второй запрос checkMe().
  Future<void> load() {
    if (_initFuture != null) return _initFuture!;
    _initialized = true;
    _initFuture = refresh();
    return _initFuture!;
  }

  Future<void> refresh() async {
    loading = true;
    notifyListeners();
    final wasActive = await AppConfig.isAuthActive();
    try {
      final me = await AuthService.checkMe();
      client = me;

      // ⭐ Пуши и напоминания — только для авторизованного клиента ⭐
      if (me != null) {
        await AppConfig.setAuthActive(true);
        PushService.refreshToken();
        ReminderService.checkReviewReminders();
      } else {
        await AppConfig.setAuthActive(false);
        await ReminderService.cancelAll();
        if (wasActive) await PushService.clearOnLogout();
      }
    } catch (_) {
      client = null;
      await AppConfig.setAuthActive(false);
      await ReminderService.cancelAll();
      if (wasActive) await PushService.clearOnLogout();
    } finally {
      loading = false;
      notifyListeners();
    }
  }


  /// ⭐ Тихое обновление при смене города — без мигания загрузки.
  /// Если на новом VPS клиент ещё не синхронизирован — НЕ сбрасываем
  /// текущего клиента (он валиден, просто база догонит).
  Future<void> onCityChanged() async {
    try {
      final me = await AuthService.checkMe();
      if (me != null) {
        client = me;
        notifyListeners();
      }
      // Если me == null — НЕ трогаем client, чтобы иконка не погасла
    } catch (_) {
      // сеть — тоже ничего не делаем
    }
  }

  /// Устанавливает клиента вручную (после логина/регистрации).
  Future<void> setClient(Map<String, dynamic>? c) async {
    client = c;
    notifyListeners();

    if (c != null) {
      await AppConfig.setAuthActive(true);
      // ⭐ Отправляем FCM-токен сразу после логина
      await PushService.refreshToken();
      await ReminderService.checkReviewReminders();
    } else {
      await AppConfig.setAuthActive(false);
      await ReminderService.cancelAll();
      await PushService.clearOnLogout();
    }
  }


  /// Выход.
  Future<void> logout() async {
    await AppConfig.setAuthActive(false);
    await ReminderService.cancelAll();
    try {
      await PushService.clearOnLogout();
    } catch (_) {}
    await AuthService.logout();
    client = null;
    notifyListeners();

    // ⭐ Принудительно открываем экран авторизации ⭐
    final nav = SnackService.navigatorKey.currentState;
    if (nav != null) {
      nav.pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const LoginScreen()),
        (route) => false,
      );
    }
  }
}