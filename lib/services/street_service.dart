import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api/api_client.dart';
import '../config.dart';

/// Одна улица с информацией о зоне.
class StreetInfo {
  final int id;
  final String name;

  StreetInfo({required this.id, required this.name});

  factory StreetInfo.fromJson(Map<String, dynamic> j) {
    return StreetInfo(
      id: (j['id'] is num) ? (j['id'] as num).toInt() : 0,
      name: (j['name'] ?? '').toString(),
    );
  }

  Map<String, dynamic> toJson() => {'id': id, 'name': name};
}

/// Группа улиц одной зоны доставки.
class ZoneStreets {
  final int zoneId;
  final String zoneName;
  final double deliveryPrice;
  final double freeDeliveryFrom;
  final int? deliveryProductId;
  final List<StreetInfo> streets;

  ZoneStreets({
    required this.zoneId,
    required this.zoneName,
    required this.deliveryPrice,
    required this.freeDeliveryFrom,
    required this.deliveryProductId,
    required this.streets,
  });

  factory ZoneStreets.fromJson(Map<String, dynamic> j) {
    final rawStreets = (j['streets'] as List? ?? [])
        .whereType<Map>()
        .map((e) => StreetInfo.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    return ZoneStreets(
      zoneId: (j['zone_id'] is num) ? (j['zone_id'] as num).toInt() : 0,
      zoneName: (j['zone_name'] ?? '').toString(),
      deliveryPrice: (j['delivery_price'] is num)
          ? (j['delivery_price'] as num).toDouble()
          : 0.0,
      freeDeliveryFrom: (j['free_delivery_from'] is num)
          ? (j['free_delivery_from'] as num).toDouble()
          : 0.0,
      deliveryProductId: (j['delivery_product_id'] is num)
          ? (j['delivery_product_id'] as num).toInt()
          : null,
      streets: rawStreets,
    );
  }

  Map<String, dynamic> toJson() => {
        'zone_id': zoneId,
        'zone_name': zoneName,
        'delivery_price': deliveryPrice,
        'free_delivery_from': freeDeliveryFrom,
        'delivery_product_id': deliveryProductId,
        'streets': streets.map((s) => s.toJson()).toList(),
      };
}

/// Кэш зон с улицами по городу (per-host).
///
/// - При старте: loadSaved() из prefs (мгновенно) + refresh() в фоне.
/// - В модалке адреса: ensureLoaded() — если памяти нет, грузит.
/// - При WS city_streets: refresh() — обновляет.
class StreetService extends ChangeNotifier {
  static final StreetService instance = StreetService._();
  StreetService._();

  final Map<String, List<ZoneStreets>> _zonesByHost = {};
  final Map<String, int> _tsByHost = {};

  bool _loadedFromPrefs = false;

  String get _host => AppConfig.apiHost;
  String _keyZones(String host) => 'street_zones__$host';
  String _keyTs(String host) => 'street_ts__$host';

  /// Зоны текущего города (из памяти). null — ещё не загружено.
  List<ZoneStreets>? get zones => _zonesByHost[_host];

  bool get isLoaded => _zonesByHost.containsKey(_host);

  /// ⭐ Плоский список улиц (для обратной совместимости) ⭐
  List<String>? get streets {
    final z = _zonesByHost[_host];
    if (z == null) return null;
    final result = <String>[];
    for (final zone in z) {
      for (final s in zone.streets) {
        result.add(s.name);
      }
    }
    result.sort();
    return result;
  }

  /// ⭐ Найти улицу по имени (возвращает название зоны и цену) ⭐
  ZoneStreets? findZoneForStreet(String streetName) {
    final z = _zonesByHost[_host];
    if (z == null) return null;
    for (final zone in z) {
      if (zone.streets.any((s) => s.name == streetName)) {
        return zone;
      }
    }
    return null;
  }

  /// ⭐ Найти улицу по имени (полная информация) ⭐
  StreetInfo? findStreet(String streetName) {
    final z = _zonesByHost[_host];
    if (z == null) return null;
    for (final zone in z) {
      for (final s in zone.streets) {
        if (s.name == streetName) return s;
      }
    }
    return null;
  }

  /// Загрузить кэш из SharedPreferences (для всех хостов).
  Future<void> loadSaved() async {
    if (_loadedFromPrefs) return;
    _loadedFromPrefs = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      for (final city in APP_CITIES) {
        final raw = prefs.getString(_keyZones(city.apiUrl));
        if (raw != null && raw.isNotEmpty) {
          try {
            final list = (jsonDecode(raw) as List)
                .whereType<Map>()
                .map((e) => ZoneStreets.fromJson(Map<String, dynamic>.from(e)))
                .toList();
            _zonesByHost[city.apiUrl] = list;
            final count = list.fold<int>(
                0, (sum, z) => sum + z.streets.length);
            debugPrint(
                'StreetService.loadSaved: ${list.length} зон, $count улиц для ${city.apiUrl}');
          } catch (e) {
            debugPrint(
                'StreetService.loadSaved: parse error for ${city.apiUrl}: $e');
          }
        } else {
          debugPrint('StreetService.loadSaved: нет кэша для ${city.apiUrl}');
        }
        final ts = prefs.getInt(_keyTs(city.apiUrl));
        if (ts != null) _tsByHost[city.apiUrl] = ts;
      }
      notifyListeners();
    } catch (e) {
      debugPrint('StreetService.loadSaved error: $e');
    }
  }

  /// Загрузить зоны, если ещё нет. Ждёт загрузки.
  Future<List<ZoneStreets>> ensureLoaded() async {
    await loadSaved();
    if (isLoaded && (zones?.isNotEmpty ?? false)) {
      debugPrint('StreetService.ensureLoaded: ${zones!.length} зон из памяти');
      return zones!;
    }
    debugPrint('StreetService.ensureLoaded: нет в памяти, refresh()');
    return await refresh();
  }

  /// Принудительно обновить зоны текущего филиала с сервера.
  Future<List<ZoneStreets>> refresh() async {
    final host = _host;
    try {
      // ⭐ Зоны и улицы не зависят от города — грузим все активные зоны филиала ⭐
      debugPrint('StreetService.refresh: GET /api/delivery/zones');
      final data = await ApiClient.get('/api/delivery/zones');
      if (data is Map && data['zones'] is List) {
        final list = (data['zones'] as List)
            .whereType<Map>()
            .map((e) => ZoneStreets.fromJson(Map<String, dynamic>.from(e)))
            .toList();

        _zonesByHost[host] = list;
        _tsByHost[host] = DateTime.now().millisecondsSinceEpoch;

        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(
            _keyZones(host), jsonEncode(list.map((z) => z.toJson()).toList()));
        await prefs.setInt(_keyTs(host), _tsByHost[host]!);

        final totalStreets =
            list.fold<int>(0, (sum, z) => sum + z.streets.length);
        debugPrint(
            'StreetService.refresh: OK ${list.length} зон, $totalStreets улиц для $host');
        notifyListeners();
        return list;
      } else {
        debugPrint(
            'StreetService.refresh: ответ не Map с zones (${data.runtimeType})');
      }
    } catch (e) {
      debugPrint('StreetService.refresh error для $host: $e');
    }
    return zones ?? <ZoneStreets>[];
  }

  /// Возраст кэша (минуты), или null — если нет.
  int? ageMinutes() {
    final ts = _tsByHost[_host];
    if (ts == null) return null;
    return (DateTime.now().millisecondsSinceEpoch - ts) ~/ 60000;
  }

  /// Очистить кэш текущего города (для отладки).
  Future<void> clear() async {
    final host = _host;
    _zonesByHost.remove(host);
    _tsByHost.remove(host);
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_keyZones(host));
    await prefs.remove(_keyTs(host));
    debugPrint('StreetService.clear: очищен кэш для $host');
    notifyListeners();
  }
}