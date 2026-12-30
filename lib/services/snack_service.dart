import 'package:flutter/material.dart';

/// Глобальное уведомление об ошибке через Overlay.
/// - Видно ПОВЕРХ всех модалок (bottom sheets, dialogs).
/// - Красный цвет, только для ошибок.
/// - Показывает ТОЛЬКО последнюю ошибку.
class SnackService {
  static final GlobalKey<NavigatorState> navigatorKey =
      GlobalKey<NavigatorState>();

  static OverlayEntry? _currentEntry;
  static int _currentId = 0;

  /// Показать ошибку (красный, поверх модалок).
  static void error(String message) {
    final overlay = navigatorKey.currentState?.overlay;
    if (overlay == null) {
      debugPrint('SNACK ERROR: $message');
      return;
    }

    try {
      _currentEntry?.remove();
    } catch (_) {}
    _currentEntry = null;
    final id = ++_currentId;

    final entry = OverlayEntry(
      builder: (context) => Positioned(
        left: 16,
        right: 16,
        bottom: 24,
        child: Material(
          color: Colors.transparent,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: Colors.red,
              borderRadius: BorderRadius.circular(12),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.25),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Row(
              children: [
                const Icon(Icons.error_outline, color: Colors.white, size: 22),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    message,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                      fontSize: 14,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    overlay.insert(entry);
    _currentEntry = entry;

    Future.delayed(const Duration(seconds: 3), () {
      if (id == _currentId && _currentEntry != null) {
        try {
          _currentEntry?.remove();
        } catch (_) {}
        _currentEntry = null;
      }
    });
  }

  /// Предупреждение в стиле приложения: по центру экрана, без автозакрытия, с кнопкой «Хорошо».
  static void warning(String message) {
    final overlay = navigatorKey.currentState?.overlay;
    if (overlay == null) {
      debugPrint('SNACK WARNING: $message');
      return;
    }

    try {
      _currentEntry?.remove();
    } catch (_) {}
    _currentEntry = null;
    final id = ++_currentId;

    final entry = OverlayEntry(
      builder: (context) => Positioned.fill(
        child: Material(
          color: Colors.black.withValues(alpha: 0.45),
          child: Center(
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 24),
              constraints: const BoxConstraints(maxWidth: 360),
              padding: const EdgeInsets.fromLTRB(22, 24, 22, 20),
              decoration: BoxDecoration(
                color: const Color(0xFFFFF3E0),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: const Color(0xFFFF9800), width: 2),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.22),
                    blurRadius: 18,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 56,
                    height: 56,
                    decoration: const BoxDecoration(
                      color: Color(0xFFFFE0B2),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.card_giftcard,
                      color: Color(0xFFFF9800),
                      size: 30,
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Акция изменилась',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Color(0xFFE65100),
                      fontWeight: FontWeight.w800,
                      fontSize: 17,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    message,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Color(0xFF2C3E50),
                      fontSize: 14,
                      height: 1.4,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 18),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: () {
                        if (id == _currentId) {
                          try {
                            _currentEntry?.remove();
                          } catch (_) {}
                          _currentEntry = null;
                        }
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFFF9800),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                        elevation: 0,
                      ),
                      child: const Text(
                        'Хорошо',
                        style: TextStyle(
                            fontSize: 15, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    overlay.insert(entry);
    _currentEntry = entry;
  }
}