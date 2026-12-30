import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api/api_client.dart';
import '../config.dart';

/// ⭐ Хранилище адресов клиента ⭐
/// Адреса хранятся на VPS (client_addresses, НЕ синхронизируются с кассой).
/// Локально — только кэш для оффлайн-показа.
class AddressService {
  static final AddressService instance = AddressService._();
  AddressService._();

  static const String _prefsKey = 'client_addresses_v1';

  List<Map<String, dynamic>> _addresses = [];
  bool _loaded = false;

  Future<void> _load() async {
    if (_loaded) return;
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefsKey);
    if (raw != null && raw.isNotEmpty) {
      try {
        final list = jsonDecode(raw) as List<dynamic>;
        _addresses = list
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      } catch (e) {
        debugPrint('AddressService load error: $e');
        _addresses = [];
      }
    }
    _loaded = true;
  }

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefsKey, jsonEncode(_addresses));
  }

  Future<String> _phone() async {
    return await AppConfig.getClientPhone() ?? '';
  }

  /// ⭐ Все адреса (с сервера, с кэшем) ⭐
  Future<List<Map<String, dynamic>>> getAll() async {
    await _load();
    try {
      final data = await ApiClient.get('/api/client/addresses', withAuth: true);
      if (data is Map && data['addresses'] is List) {
        _addresses = (data['addresses'] as List)
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        await _save(); // обновляем кэш
      }
    } catch (e) {
      debugPrint('AddressService getAll error: $e');
      // оффлайн — оставляем кэш
    }
    return List.unmodifiable(_addresses);
  }

  /// ⭐ Адреса только для указанного города ⭐
  Future<List<Map<String, dynamic>>> getForCity(String cityName) async {
    final all = await getAll();
    if (cityName.trim().isEmpty) return all;
    final city = cityName.trim().toLowerCase();
    return List.unmodifiable(
      all.where((a) {
        final c = (a['city'] ?? '').toString().trim().toLowerCase();
        return c == city;
      }),
    );
  }

  /// ⭐ Добавить адрес (на сервер) ⭐
  Future<int> add(Map<String, dynamic> data) async {
    final phone = await _phone();
    final body = {
      'phone': phone,
      'city': data['city'] ?? '',
      'label': data['label'] ?? '',
      'street': data['street'] ?? '',
      'house': data['house'] ?? '',
      'entrance': data['entrance'] ?? '',
      'floor': data['floor'] ?? '',
      'apartment': data['apartment'] ?? '',
      'address_comment': data['address_comment'] ?? '',
    };
    final resp = await ApiClient.post('/api/client/addresses/add', body: body);
    final id = (resp is Map && resp['id'] != null)
        ? (resp['id'] as num).toInt()
        : 0;

    if (id > 0) {
      final addr = Map<String, dynamic>.from(data);
      addr['id'] = id;
      addr['is_default'] = 0;
      addr['is_editable'] = true;
      addr['is_deletable'] = true;
      _addresses.add(addr);
      await _save();
    }
    return id;
  }

  /// ⭐ Обновить адрес (на сервере) ⭐
  Future<void> update(int id, Map<String, dynamic> data) async {
    final phone = await _phone();
    final body = {
      'id': id,
      'phone': phone,
      'city': data['city'] ?? '',
      'label': data['label'] ?? '',
      'street': data['street'] ?? '',
      'house': data['house'] ?? '',
      'entrance': data['entrance'] ?? '',
      'floor': data['floor'] ?? '',
      'apartment': data['apartment'] ?? '',
      'address_comment': data['address_comment'] ?? '',
    };
    await ApiClient.post('/api/client/addresses/update', body: body);

    final idx = _addresses.indexWhere((a) => (a['id'] as num?)?.toInt() == id);
    if (idx != -1) {
      final addr = Map<String, dynamic>.from(_addresses[idx]);
      addr.addAll(data);
      addr['id'] = id;
      _addresses[idx] = addr;
      await _save();
    }
  }

  /// ⭐ Удалить адрес (на сервере) ⭐
  Future<void> remove(int id) async {
    final phone = await _phone();
    await ApiClient.post('/api/client/addresses/delete',
        body: {'id': id, 'phone': phone});
    _addresses.removeWhere((a) => (a['id'] as num?)?.toInt() == id);
    await _save();
  }

  /// ⭐ Очистить локальный кэш (при logout) ⭐
  Future<void> clear() async {
    _addresses = [];
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_prefsKey);
    _loaded = true;
  }
}
