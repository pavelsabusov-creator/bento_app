import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api/api_client.dart';
import '../config.dart';

/// Текущий город и список городов (филиалов).
/// Список филиалов загружается динамически с сервера (/api/site/branches),
/// поэтому новые филиалы появляются без пересборки приложения.
class CityService extends ChangeNotifier {
  String currentCityId = '';       // branch_id
  String currentCityName = '';
  String currentCityApiUrl = '';

  static const String _prefsCityIdKey = 'city_id';
  static const String _prefsCityNameKey = 'city_name';
  static const String _prefsBranchesKey = 'branches_cache';

  /// Колбэки, которые вызываются после смены города.
  static final List<Future<void> Function()> _onCityChangedCallbacks = [];

  /// ⭐ Зарегистрировать колбэк, который вызовется после смены города.
  static void addOnCityChanged(Future<void> Function() callback) {
    _onCityChangedCallbacks.add(callback);
  }

  /// ⭐ Загрузить список филиалов с сервера и построить APP_CITIES.
  /// Кэширует в SharedPreferences (для offline).
  Future<void> loadBranches() async {
    final prefs = await SharedPreferences.getInstance();
    try {
      // ⭐ Список филиалов всегда берём с точки входа (bootstrap),
      // а не с текущего домена — она знает все филиалы сети.
      final data = await ApiClient.getOnHost(
        '/api/site/branches', AppConfig.bootstrapHost, withAuth: false);
      if (data is List && data.isNotEmpty) {
        final list = <AppCity>[];
        for (final b in data) {
          if (b is! Map) continue;
          final branchId = (b['branch_id'] ?? '').toString();
          final name = (b['city'] ?? b['name'] ?? '').toString();
          final domain = (b['domain'] ?? '').toString().trim();
          final isSelf = (b['is_self'] == 1 || b['is_self'] == true);
          // ⭐ Свой филиал с пустым доменом → точка входа (bootstrap)
          final apiUrl = domain.isNotEmpty
              ? domain
              : (isSelf ? AppConfig.bootstrapHost : '');
          // Филиал без домена и не «свой» — на него некуда переключаться, пропускаем
          if (apiUrl.isEmpty) continue;
          list.add(AppCity(
            id: branchId.isEmpty ? (isSelf ? 'self' : apiUrl) : branchId,
            name: name.isEmpty ? 'Филиал' : name,
            apiUrl: apiUrl,
            isSelf: isSelf,
          ));
        }
        if (list.isNotEmpty) {
          APP_CITIES
            ..clear()
            ..addAll(list);
          await prefs.setString(
            _prefsBranchesKey,
            jsonEncode(list.map((c) => {
              'id': c.id,
              'name': c.name,
              'apiUrl': c.apiUrl,
              'isSelf': c.isSelf,
            }).toList()),
          );
          debugPrint('CityService.loadBranches: ${list.length} филиалов');
          // ⭐ Пересчитываем текущий город (список мог измениться) ⭐
          await _resolveCurrentCity();
        }
      }
    } catch (e) {
      debugPrint('CityService.loadBranches error: $e');
    }
  }

  /// Безопасно читает строковое значение: старые версии могли хранить id как int.
  static String _readString(SharedPreferences prefs, String key) {
    final value = prefs.get(key);
    if (value == null) return '';
    return value is String ? value : value.toString();
  }

  /// Восстановить список филиалов из кэша (offline).
  Future<void> loadBranchesFromCache() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = _readString(prefs, _prefsBranchesKey);
    if (raw.isEmpty) return;
    try {
      final list = (jsonDecode(raw) as List)
          .whereType<Map>()
          .map((e) => AppCity(
                id: (e['id'] ?? '').toString(),
                name: (e['name'] ?? '').toString(),
                apiUrl: (e['apiUrl'] ?? '').toString(),
                isSelf: e['isSelf'] == true,
              ))
          .toList();
      if (list.isNotEmpty) {
        APP_CITIES
          ..clear()
          ..addAll(list);
      }
    } catch (e) {
      debugPrint('CityService.loadBranchesFromCache error: $e');
    }
  }

  Future<void> loadSaved() async {
    await loadBranchesFromCache();
    await _resolveCurrentCity();
  }

  /// ⭐ Определяет текущий город только по сохранённому id.
  /// На первом запуске город НЕ выбирается автоматически — его выбирает клиент.
  /// Обновляет поля и apiHost, уведомляет подписчиков.
  Future<void> _resolveCurrentCity() async {
    final prefs = await SharedPreferences.getInstance();
    final savedCityId = _readString(prefs, _prefsCityIdKey);

    AppCity? current;
    if (savedCityId.isNotEmpty) {
      try {
        current = APP_CITIES.firstWhere((c) => c.id == savedCityId);
      } catch (_) {}
    }

    if (current != null) {
      currentCityId = current.id;
      currentCityName = current.name;
      currentCityApiUrl = current.apiUrl;
      if (current.apiUrl.isNotEmpty) {
        AppConfig.apiHost = current.apiUrl;
        await prefs.setString(AppConfig.prefsApiHostKey, current.apiUrl);
      }
      await prefs.setString(_prefsCityIdKey, current.id);
      await prefs.setString(_prefsCityNameKey, current.name);
      debugPrint('CityService._resolveCurrentCity: город=${current.name} host=${AppConfig.apiHost}');
    } else {
      currentCityId = '';
      currentCityName = '';
      currentCityApiUrl = '';
      AppConfig.apiHost = AppConfig.bootstrapHost;
      debugPrint('CityService._resolveCurrentCity: город не выбран');
    }

    notifyListeners();
  }

  /// Список всех городов приложения (динамический, с сервера).
  List<AppCity> get cities => APP_CITIES;

  /// Текущий город (или null, если не выбран).
  AppCity? get currentCity {
    if (currentCityId.isEmpty) return null;
    try {
      return APP_CITIES.firstWhere((c) => c.id == currentCityId);
    } catch (_) {
      return null;
    }
  }

  Future<void> _persistCitySelection(AppCity city) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsCityIdKey, city.id);
      await prefs.setString(_prefsCityNameKey, city.name);
      await prefs.setString(AppConfig.prefsApiHostKey, city.apiUrl);
    } catch (e) {
      debugPrint('CityService._persistCitySelection error: $e');
    }
  }

  /// Выбрать город. Сохраняет в SharedPreferences.
  /// Возвращает true, если город реально сменился.
  ///
  /// Важно: состояние и apiHost меняются сразу, сохранение и сетевые
  /// перезагрузки идут после этого — модалка может закрываться мгновенно.
  Future<bool> selectCity(AppCity city) async {
    if (city.id == currentCityId) return false;

    currentCityId = city.id;
    currentCityName = city.name;
    currentCityApiUrl = city.apiUrl;
    AppConfig.apiHost = city.apiUrl;

    notifyListeners();
    unawaited(_persistCitySelection(city));

    // ⭐ Вызываем все зарегистрированные колбэки
    for (final cb in List<Future<void> Function()>.of(_onCityChangedCallbacks)) {
      try {
        await cb();
      } catch (e) {
        debugPrint('CityService.onCityChanged callback error: $e');
      }
    }

    return true;
  }
}
