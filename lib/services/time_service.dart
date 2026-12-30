import 'package:flutter/foundation.dart';

/// ⭐ Часовой пояс филиала ⭐
///
/// Приложение не должно использовать `DateTime.now()` (время устройства клиента),
/// иначе при заказе из другого часового пояса слоты и «сегодня» разъедутся
/// относительно времени филиала (кассы).
///
/// Вместо этого берём `tz_offset_minutes` из `/api/server_time` и считаем
/// «сейчас по времени филиала» через `TimeService.localNow()`.
class TimeService {
  static int _tzOffsetMinutes = 0; // смещение зоны филиала от UTC (мин)
  static int _clockSkewMs = 0;     // «время филиала» − «время устройства» (мс)

  static int get tzOffsetMinutes => _tzOffsetMinutes;

  /// Применяет ответ `/api/server_time` (server_datetime в UTC + tz_offset_minutes).
  static void applyServerTime(Map<String, dynamic> data) {
    try {
      final tzMin = (data['tz_offset_minutes'] is num)
          ? (data['tz_offset_minutes'] as num).toInt()
          : 0;
      final sdt = (data['server_datetime'] ?? '').toString().trim();
      if (sdt.isEmpty) return;

      // server_datetime — UTC (VPS живёт в UTC).
      final serverUtc = DateTime.tryParse('${sdt.replaceFirst(' ', 'T')}Z');
      if (serverUtc == null) return;

      // Время филиала по «настенным» часам = UTC + смещение.
      final branch = serverUtc.add(Duration(minutes: tzMin));

      // Собираем ЛОКАЛЬНЫЙ DateTime из компонентов времени филиала,
      // чтобы .hour/.day отдавали часы/дату филиала в любом поясе устройства.
      final localBranch = DateTime(
        branch.year, branch.month, branch.day,
        branch.hour, branch.minute, branch.second,
      );

      _clockSkewMs = localBranch.millisecondsSinceEpoch -
          DateTime.now().millisecondsSinceEpoch;
      _tzOffsetMinutes = tzMin;

      debugPrint('[TimeService] tz=$tzMin skewMs=$_clockSkewMs');
    } catch (e) {
      debugPrint('[TimeService] error: $e');
    }
  }

  /// «Сейчас» по времени филиала.
  static DateTime localNow() {
    return DateTime.now().add(Duration(milliseconds: _clockSkewMs));
  }
}
