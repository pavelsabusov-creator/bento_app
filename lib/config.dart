import 'package:shared_preferences/shared_preferences.dart';

class AppCity {
  final String id;      // branch_id с сервера
  final String name;    // название города (city)
  final String apiUrl;  // домен филиала
  final bool isSelf;    // это «свой» филиал (тот, чей домен = точка входа)

  const AppCity({
    required this.id,
    required this.name,
    required this.apiUrl,
    this.isSelf = false,
  });
}

/// ⭐ Динамический список филиалов.
/// Заполняется CityService.loadBranches() из /api/site/branches.
List<AppCity> APP_CITIES = [];

class AppConfig {
  /// ⭐ Точка входа: домен, с которого приложение тянет список филиалов.
  /// Дальше всё (меню, акции, баннеры) идёт с домена выбранного филиала.
  static const String bootstrapHost = 'https://aero51.ru';

  static String apiHost = bootstrapHost;

  static const String prefsApiHostKey = 'api_host';
  static const String prefsCityNameKey = 'city_name';
  static const String prefsCityIdKey = 'city_id';
  static const String prefsJwtTokenKey = 'jwt_token';
  static const String prefsClientPhoneKey = 'client_phone';
  static const String prefsFcmTokenKey = 'fcm_token';
  static const String prefsAuthActiveKey = 'auth_active';

  static Future<void> setAuthActive(bool active) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(prefsAuthActiveKey, active);
    } catch (_) {}
  }

  static Future<bool> isAuthActive() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(prefsAuthActiveKey) != true) return false;
      final cookie = prefs.getString(prefsSessionCookieKey) ?? '';
      final jwt = prefs.getString(prefsJwtTokenKey) ?? '';
      return cookie.isNotEmpty || jwt.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  static String get apiUrl => apiHost;

  static Future<bool> loadSavedCity() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(prefsApiHostKey);
    if (saved != null && saved.isNotEmpty) {
      apiHost = saved;
      return true;
    }
    apiHost = bootstrapHost;
    return false;
  }

  static Future<void> saveCity(AppCity city) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(prefsApiHostKey, city.apiUrl);
    await prefs.setString(prefsCityNameKey, city.name);
    await prefs.setString(prefsCityIdKey, city.id);
    apiHost = city.apiUrl;
  }

  static Future<void> clearCity() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(prefsApiHostKey);
    await prefs.remove(prefsCityNameKey);
    await prefs.remove(prefsCityIdKey);
    // НЕ обнуляем apiHost
  }

  static Future<String> getSavedCityName() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(prefsCityNameKey) ?? '';
  }

  static Future<String?> getJwtToken() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(prefsJwtTokenKey);
  }

  static Future<void> saveJwtToken(String token) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(prefsJwtTokenKey, token);
  }

  static Future<void> clearJwtToken() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(prefsJwtTokenKey);
    await prefs.remove(prefsClientPhoneKey);
    await prefs.remove(prefsFcmTokenKey);
  }

  static Future<String?> getClientPhone() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(prefsClientPhoneKey);
  }

  static Future<void> saveClientPhone(String phone) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(prefsClientPhoneKey, phone);
  }

  /// Все хосты API (все филиалы) — для FCM-токена на все VPS.
  static List<String> getAllApiHosts() {
    return APP_CITIES.map((c) => c.apiUrl).toList();
  }

  /// Текущий город (для UI).
  static AppCity? getCurrentCity() {
    for (final c in APP_CITIES) {
      if (c.apiUrl == apiHost) return c;
    }
    return null;
  }
  // ⭐ Cookie-сессия (как у браузера) — для авторизации через сайт
  static const String prefsSessionCookieKey = 'session_cookie';

  static Future<String?> getSessionCookie() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(prefsSessionCookieKey);
  }

  static Future<void> saveSessionCookie(String cookie) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(prefsSessionCookieKey, cookie);
  }

  static Future<void> clearSessionCookie() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(prefsSessionCookieKey);
  }
}