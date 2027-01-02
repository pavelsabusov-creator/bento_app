import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api/api_client.dart';
import '../config.dart';
import 'order_service.dart';
import 'time_service.dart';

/// Статус заведения, рабочие часы, техработы, плашка доставки.
class SiteStatusService extends ChangeNotifier {
  // ⭐ Синглтон: тот же объект, что в MultiProvider (main.dart) ⭐
  static SiteStatusService? _instance;
  static SiteStatusService get instance => _instance ??= SiteStatusService();
  // ═══════════════════════════════════════════════════════
  // Статус заведения
  // ═══════════════════════════════════════════════════════
  bool siteClosed = false;
  String siteClosedReason = '';
  bool kassaBlocked = false;

  // ⭐ Модалка блокировки: показываем 1 раз за сессию или при смене причины ⭐
  String? _pendingBlockModal;
  String? _lastShownBlockMessage;
  bool _blockModalShownInSession = false; // ⭐ окно блокировки показываем 1 раз за запуск приложения ⭐
  bool _autoTechWorks = false;

  static const String vpsAutoTechReason =
      'Технические работы. Позвоните нам!';

  /// Короткий текст для кнопки «Оформить» — оставляем как было.
  String? get currentBlockMessage {
    if (!isWorkingNow) {
      if (todayWorkingHours.isEmpty || todayWorkingHours == 'Режим работы не указан') {
        return 'Заведение не работает.\nЗаказ можно оформить в рабочее время.';
      }
      if (todayWorkingHours == 'Сегодня выходной') {
        return 'Сегодня выходной.\nЗаказ можно оформить в рабочий день.';
      }
      return 'Заведение не работает.\nЗаказ можно оформить в рабочее время $todayWorkingHours';
    }
    if (kassaBlocked) {
      return kassaReason.isNotEmpty ? kassaReason : 'Ведутся технические работы';
    }
    if (siteClosed) {
      return siteClosedReason.isNotEmpty ? siteClosedReason : 'Заведение закрыто';
    }
    return null;
  }

  /// Короткий текст именно для кнопки «Оформить».
  /// Нерабочее время показываем часами работы, а не заглушкой «Сайт временно не работает».
  String? get currentButtonBlockMessage {
    if (!isWorkingNow) {
      if (todayWorkingHours.isEmpty || todayWorkingHours == 'Режим работы не указан') {
        return 'Заведение не работает';
      }
      if (todayWorkingHours == 'Сегодня выходной') {
        return 'Сегодня выходной';
      }
      final m = RegExp(r'^(\d{1,2}):(\d{2})\s*-\s*(\d{1,2}):(\d{2})$')
          .firstMatch(todayWorkingHours.trim());
      if (m != null) {
        String fmt(String h, String min) {
          final hi = int.tryParse(h) ?? 0;
          return '${hi.toString().padLeft(2, '0')}:$min';
        }
        return 'Заведение работает с ${fmt(m.group(1)!, m.group(2)!)} до ${fmt(m.group(3)!, m.group(4)!)}';
      }
      return 'Заведение не работает';
    }
    if (kassaBlocked) {
      final reason = kassaReason.trim();
      if (_autoTechWorks || reason == vpsAutoTechReason) {
        return 'Ведутся технические работы';
      }
      return reason.isNotEmpty ? reason : 'Ведутся технические работы';
    }
    if (siteClosed) {
      final reason = siteClosedReason.trim();
      return reason.isNotEmpty ? reason : 'Заведение закрыто';
    }
    return null;
  }

  String? _notificationWithPhone(String reason) {
    final text = reason.trim();
    final p = phone.trim();
    if (p.isEmpty) return text;
    return '$text\n\n'
        'Сделать заказ или узнать статус заказа можно по телефону $p';
  }

  String _techWorksNotification() {
    final p = phone.trim();
    final phoneLine = p.isEmpty
        ? ''
        : '\n\nСделать заказ или узнать статус заказа можно по телефону $p';
    return 'Ведутся технические работы!\n'
        'Приносим извинения за возможные неудобства!'
        '$phoneLine';
  }

  /// Полный текст для уведомлений (модалок), как на сайте.
  /// Ручной текст блокировки из CRM сохраняется полностью и дополняется телефоном.
  String? get currentNotificationMessage {
    if (!isWorkingNow) return currentBlockMessage;
    if (kassaBlocked) {
      final reason = kassaReason.trim();
      final isAutoTech = _autoTechWorks || reason == vpsAutoTechReason;
      if (isAutoTech) return _techWorksNotification();
      return _notificationWithPhone(
          reason.isNotEmpty ? reason : 'Ведутся технические работы');
    }
    if (siteClosed) {
      final reason = siteClosedReason.trim();
      return _notificationWithPhone(
          reason.isNotEmpty ? reason : 'Заведение закрыто');
    }
    return null;
  }

  String? consumeBlockModal({bool forceCurrent = false}) {
    // ⭐ При смене города показываем актуальное предупреждение даже если
    //    окно уже показывалось при запуске приложения ⭐
    final m = forceCurrent ? currentNotificationMessage : _pendingBlockModal;
    debugPrint('[SiteStatus] consumeBlockModal(force=$forceCurrent) → ${m != null ? "«$m»" : "null"}');
    _pendingBlockModal = null;
    if (m != null && m.isNotEmpty) {
      _blockModalShownInSession = true;
      _lastShownBlockMessage = m;
    }
    return m;
  }

  Future<void> refreshAndCheck() async {
    await load();
  }
  String kassaReason = '';

  // ═══════════════════════════════════════════════════════
  // Настройки сайта
  // ═══════════════════════════════════════════════════════
  String siteName = '';
  String phone = '';
  String logoFilename = '';
  String organizationName = '';
  String inn = '';
  Map<String, dynamic> address = {};
  Map<String, dynamic> socialLinks = {};
  Map<String, dynamic> workingHours = {};

  // ═══════════════════════════════════════════════════════
  // Рабочие часы на сегодня
  // ═══════════════════════════════════════════════════════
  String todayWorkingHours = ''; // '10:00 - 22:00' или 'выходной'
  bool isWorkingNow = true;

  // ═══════════════════════════════════════════════════════
  // Плашка доставки
  // ═══════════════════════════════════════════════════════
  int zonesCount = 0;
  double minDeliveryPrice = 0;
  double minFreeFrom = 0;
  int timeShift = 0;
  int timeShiftDelivery = 0;
  int deliveryLoad = 15;   // ⭐ НОВОЕ ⭐

  bool loading = false;
  bool initialized = false;

  // ═══════════════════════════════════════════════════════
  // Загрузка
  // ═══════════════════════════════════════════════════════
  Future<void> load() async {
loading = true;

    // Очищаем старое сообщение при старте load()
    notifyListeners();

    try {
      // 1. Настройки сайта
      try {
        final settings = await ApiClient.get('/api/site_settings', withAuth: false);
        if (settings is Map) {
          siteName = settings['site_name']?.toString() ?? '';
          phone = settings['phone']?.toString() ?? '';
          debugPrint('🎁 [SiteStatus] phone из сервера: $phone, apiHost=${AppConfig.apiHost}');
          // ⭐ Кэш телефона для offline-режима ⭐
          if (phone.isNotEmpty) {
            try {
              final prefs = await SharedPreferences.getInstance();
              await prefs.setString('phone_${AppConfig.apiHost}', phone);
            } catch (_) {}
          }
          logoFilename = settings['logo_filename']?.toString() ?? '';
          // ⭐ Данные организации (название + ИНН) для «О нас» ⭐
          final org = settings['organization'];
          if (org is Map) {
            organizationName = org['organization_name']?.toString() ?? '';
            inn = org['inn']?.toString() ?? '';
          }
          timeShift = (settings['time_shift'] is num)
              ? (settings['time_shift'] as num).toInt()
              : 0;
          timeShiftDelivery = (settings['time_shift_delivery'] is num)
              ? (settings['time_shift_delivery'] as num).toInt()
              : 0;   // ⭐ НОВОЕ ⭐
          deliveryLoad = (settings['delivery_load'] is num)
              ? (settings['delivery_load'] as num).toInt()
              : 15;

          // ⭐ Если phone не пришёл — читаем из кэша ⭐
          if (phone.isEmpty) {
            try {
              final prefs = await SharedPreferences.getInstance();
              phone = prefs.getString('phone_${AppConfig.apiHost}') ?? '';
            } catch (_) {}
          }

          address = _parseJson(settings['address']);

          // ⭐ Сохраняем город из базы (для фильтра пушей), только если город выбран ⭐
          final serverCity = (address['city'] ?? '').toString().trim();
          if (serverCity.isNotEmpty) {
            try {
              final prefs = await SharedPreferences.getInstance();
              final cityId = (prefs.get(AppConfig.prefsCityIdKey) ?? '').toString().trim();
              if (cityId.isNotEmpty) {
                await prefs.setString(AppConfig.prefsCityNameKey, serverCity);
              }
            } catch (_) {}
          }

          socialLinks = _parseJson(settings['social_links']);
          workingHours = _parseJson(settings['working_hours']);

        }
      } catch (e) {
        debugPrint('SiteStatus: settings error: $e');
      }

      // 2. Статус заведения
      try {
        final status = await ApiClient.get('/api/status', withAuth: false);
        if (status is Map) {
          final isOpen = status['is_open'] != false;
          final reason = status['reason']?.toString() ?? '';
          final siteStatus = status['site_status']?.toString() ?? '';

          // Как на сайте: стандартное уведомление о техработах — только
          // для авто-причины VPS или статусов unknown/error.
          // Любой произвольный текст из CRM сохраняем полностью.
          final isTechWork = reason == vpsAutoTechReason ||
              siteStatus == 'unknown' ||
              siteStatus == 'error';

          if (!isOpen && isTechWork) {
            kassaBlocked = true;
            kassaReason = reason.isNotEmpty ? reason : 'Ведутся технические работы';
            siteClosed = false;
            siteClosedReason = '';
            _autoTechWorks = true;
          } else if (!isOpen) {
            siteClosed = true;
            siteClosedReason = reason.isNotEmpty ? reason : 'Заведение закрыто';
            kassaBlocked = false;
            kassaReason = '';
            _autoTechWorks = false;
          } else {
            siteClosed = false;
            siteClosedReason = '';
            kassaBlocked = false;
            kassaReason = '';
            _autoTechWorks = false;
          }
        }
      } catch (e) {
        debugPrint('SiteStatus: status error: $e');
      }

      // 3. Плашка доставки
      try {
        final zones = await ApiClient.get('/api/delivery/zones/summary', withAuth: false);
        if (zones is Map) {
          zonesCount = (zones['zones_count'] is num)
              ? (zones['zones_count'] as num).toInt()
              : 0;
          minDeliveryPrice = (zones['min_delivery_price'] is num)
              ? (zones['min_delivery_price'] as num).toDouble()
              : 0;
          minFreeFrom = (zones['min_free_delivery_from'] is num)
              ? (zones['min_free_delivery_from'] as num).toDouble()
              : 0;
        }
      } catch (e) {
        debugPrint('SiteStatus: zones error: $e');
      }

      // 3.5. Время сервера (часовой пояс филиала)
      try {
        final st = await OrderService.getServerTime();
        TimeService.applyServerTime(st);
      } catch (e) {
        debugPrint('SiteStatus: server_time error: $e');
      }

      // 4. Рабочие часы на сегодня
      _computeWorkingHours();

      initialized = true;
    } finally {
      final msg = currentNotificationMessage;
      debugPrint('DEBUG load(): siteClosed=$siteClosed kassaBlocked=$kassaBlocked isWorkingNow=$isWorkingNow todayWorkingHours=$todayWorkingHours msg=$msg');
      if (msg != null) {
      debugPrint('[SiteStatus] load() msg=«$msg» last=«$_lastShownBlockMessage»');
        if (!_blockModalShownInSession && _pendingBlockModal == null) {
          _pendingBlockModal = msg;
          _lastShownBlockMessage = msg;
        }
      }
      loading = false;
      notifyListeners();
    }
  }

  Map<String, dynamic> _parseJson(dynamic v) {
    if (v == null) return {};
    if (v is Map) return Map<String, dynamic>.from(v);
    if (v is String && v.isNotEmpty) {
      try {
        final decoded = jsonDecode(v);
        if (decoded is Map) return Map<String, dynamic>.from(decoded);
      } catch (_) {}
    }
    return {};
  }
  void _computeWorkingHours() {
    debugPrint('DEBUG computeWorkingHours: workingHours=$workingHours');
    if (workingHours.isEmpty) {
      todayWorkingHours = 'Режим работы не указан';
      isWorkingNow = true;
      return;
    }

    final now = TimeService.localNow();
    const days = [
      'sunday', 'monday', 'tuesday', 'wednesday',
      'thursday', 'friday', 'saturday'
    ];
    final today = days[now.weekday % 7];
    final dayData = workingHours[today];
    debugPrint('DEBUG computeWorkingHours: today=$today dayData=$dayData');

    if (dayData == null || dayData is! Map || dayData['active'] != true) {
      todayWorkingHours = 'Сегодня выходной';
      isWorkingNow = false;
      return;
    }

    final startHour = (dayData['start_hour'] is num) ? (dayData['start_hour'] as num).toInt() : 0;
    final startMinute = (dayData['start_minute'] is num) ? (dayData['start_minute'] as num).toInt() : 0;
    final endHour = (dayData['end_hour'] is num) ? (dayData['end_hour'] as num).toInt() : 23;
    final endMinute = (dayData['end_minute'] is num) ? (dayData['end_minute'] as num).toInt() : 59;

    todayWorkingHours =
        '${startHour.toString().padLeft(2, '0')}:${startMinute.toString().padLeft(2, '0')} - '
        '${endHour.toString().padLeft(2, '0')}:${endMinute.toString().padLeft(2, '0')}';

    final currentMinutes = now.hour * 60 + now.minute;
    final startMinutes = startHour * 60 + startMinute;
    final endMinutes = endHour * 60 + endMinute;
    isWorkingNow = currentMinutes >= startMinutes && currentMinutes <= endMinutes;
    debugPrint('DEBUG computeWorkingHours: now=${now.hour}:${now.minute.toString().padLeft(2, '0')} currentMinutes=$currentMinutes startMinutes=$startMinutes endMinutes=$endMinutes isWorkingNow=$isWorkingNow');
  }

  /// ⭐ Загрузка телефонов ВСЕХ городов (для offline-режима) ⭐
  Future<void> loadAllCitiesPhones() async {
    debugPrint('🎁 [AllCities] СТАРТ');
    final prefs = await SharedPreferences.getInstance();
    for (final city in APP_CITIES) {
      try {
        final data = await ApiClient.getOnHost('/api/site_settings', city.apiUrl, withAuth: false);
        if (data is Map) {
          final p = data['phone']?.toString() ?? '';
          if (p.isNotEmpty) {
            await prefs.setString('phone_${city.apiUrl}', p);
            debugPrint('🎁 [AllCities] ${city.name}: phone=$p сохранён');
          }
        }
      } catch (e) {
        debugPrint('🎁 [AllCities] ${city.name}: error $e');
      }
    }
  }
  /// Строка «Позвоните нам» с телефоном
  String get phoneHtml => phone.isNotEmpty ? phone : '';
}
