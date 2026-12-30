import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../config.dart';

/// Кэш каталога в SharedPreferences.
/// ⭐ ПРИВЯЗАН К ХОСТУ (AppConfig.apiHost) — у каждого города свой кэш.
class CatalogCache {
  static String _suffix() {
    // Превращаем https://xn--90aydp7c.xn--p1ai в безопасный ключ
    final host = AppConfig.apiHost;
    final safe = host.replaceAll('https://', '').replaceAll('http://', '');
    return '__$safe';
  }

  static String get _keyTree => 'cache_categories_tree${_suffix()}';
  static String get _keyProducts => 'cache_products${_suffix()}';
  static String get _keyBanners => 'cache_banners${_suffix()}';
  static String get _keyTimestamp => 'cache_timestamp${_suffix()}';

  /// Сохранить каталог в кэш ТЕКУЩЕГО хоста
  static Future<void> save({
    required List<dynamic> categoriesTree,
    required List<dynamic> products,
    required List<dynamic> banners,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyTree, jsonEncode(categoriesTree));
    await prefs.setString(_keyProducts, jsonEncode(products));
    await prefs.setString(_keyBanners, jsonEncode(banners));
    await prefs.setInt(_keyTimestamp, DateTime.now().millisecondsSinceEpoch);
  }

  /// Загрузить каталог из кэша ТЕКУЩЕГО хоста
  static Future<Map<String, dynamic>?> load() async {
    final prefs = await SharedPreferences.getInstance();
    final tree = prefs.getString(_keyTree);
    final products = prefs.getString(_keyProducts);
    final banners = prefs.getString(_keyBanners);
    final ts = prefs.getInt(_keyTimestamp);

    if (tree == null || products == null) return null;

    try {
      return {
        'tree': jsonDecode(tree) as List<dynamic>,
        'products': jsonDecode(products) as List<dynamic>,
        'banners': banners != null ? jsonDecode(banners) as List<dynamic> : [],
        'timestamp': ts ?? 0,
      };
    } catch (e) {
      return null;
    }
  }

  static Future<int> getAgeMinutes() async {
    final prefs = await SharedPreferences.getInstance();
    final ts = prefs.getInt(_keyTimestamp);
    if (ts == null) return 999999;
    return (DateTime.now().millisecondsSinceEpoch - ts) ~/ 60000;
  }

  /// Очистить кэш ТЕКУЩЕГО хоста
  static Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_keyTree);
    await prefs.remove(_keyProducts);
    await prefs.remove(_keyBanners);
    await prefs.remove(_keyTimestamp);
  }
  /// Сохранить версию каталога (per-host).
  static Future<void> saveVersion(Map<String, String> version) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('cache_version${_suffix()}', jsonEncode(version));
  }

  /// Загрузить версию каталога (per-host).
  static Future<Map<String, String>?> loadVersion() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('cache_version${_suffix()}');
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return decoded.map((k, v) => MapEntry(k.toString(), v.toString()));
      }
      return null;
    } catch (_) {
      return null;
    }
  }
}