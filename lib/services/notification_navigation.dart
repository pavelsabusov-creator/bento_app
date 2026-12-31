import 'package:flutter/widgets.dart';

/// Маршрутизация по нажатию на уведомления.
/// MainShell регистрирует обработчик переключения вкладок; если уведомление
/// нажали до создания MainShell, цель запоминается и применяется после старта.
class NotificationNavigation {
  static void Function(String target)? _handler;
  static String? _pending;

  static void registerHandler(void Function(String target) handler) {
    _handler = handler;
    final pending = _pending;
    if (pending != null) {
      _pending = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final h = _handler;
        if (h != null) h(pending);
      });
    }
  }

  static void unregisterHandler() {
    _handler = null;
  }

  static void open(String? target) {
    if (target == null) return;
    final t = target.trim().toLowerCase();
    if (t != 'reviews' && t != 'orders' && t != 'cart') return;
    final h = _handler;
    if (h != null) {
      h(t);
    } else {
      _pending = t;
    }
  }
}
