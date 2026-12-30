import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';

import '../config.dart';
import '../models/app_version.dart';

/// ⭐ Сервис проверки обновлений приложения ⭐
class UpdateService {
  /// ⭐ ЗАГЛУШКА: ссылка на приложение в магазине (по умолчанию RuStore).
  ///    Позже заменим на реальные ссылки (RuStore / AppGallery / Google Play).
  ///    Формат RuStore: https://apps.rustore.ru/app/<applicationId>
  static const String defaultStoreUrl =
      'https://apps.rustore.ru/app/ru.bento.bento_app';

  /// Возвращает ссылку на магазин, куда вести кнопку «Обновить».
  /// Если в version.json есть store_url — берём его, иначе RuStore по умолчанию.
  static String resolveStoreUrl(AppVersion remote) {
    if (remote.storeUrl.isNotEmpty) return remote.storeUrl;
    return defaultStoreUrl;
  }
  /// Возвращает `AppVersion`, если доступно обновление, иначе `null`.
  /// ⭐ ОБНОВЛЕНИЯ ОТКЛЮЧЕНЫ: распространение идёт через RuStore/Google Play и др.
  static Future<AppVersion?> checkForUpdate() async {
    return null;
    // ignore: dead_code
    try {
      // 1. Текущая версия приложения
      final info = await PackageInfo.fromPlatform();
      final currentVersion = info.version;
      final currentBuild = int.tryParse(info.buildNumber) ?? 0;

      debugPrint('[Update] current: $currentVersion+$currentBuild');

      // ⭐ ОБНОВЛЕНИЯ ОТКЛЮЧЕНЫ ⭐
      const updateUrl = '';
      final url = Uri.parse(updateUrl);
      debugPrint('[Update] fetch: $url');

      final resp = await http
          .get(url, headers: {
            'Accept': 'application/json',
            'User-Agent': 'BentoApp/${info.version}',
          })
          .timeout(const Duration(seconds: 10));

      if (resp.statusCode != 200) {
        debugPrint('[Update] HTTP ${resp.statusCode}');
        return null;
      }

      final body = utf8.decode(resp.bodyBytes);
      final Map<String, dynamic> json = jsonDecode(body);
      final remote = AppVersion.fromJson(json);
      debugPrint('[Update] remote: ${remote.version}+${remote.buildNumber}');

      // 3. Сравниваем версии
      final cmp = remote.compareTo(currentVersion);

      if (cmp > 0) {
        debugPrint('[Update] ✅ доступно обновление: ${remote.version}');
        return remote;
      }

      // Тот же version, но build_number больше
      if (cmp == 0 && remote.buildNumber > currentBuild) {
        debugPrint('[Update] ✅ обновление по сборке: '
            '$currentBuild → ${remote.buildNumber}');
        return remote;
      }

      debugPrint('[Update] обновлений нет');
      return null;
    } catch (e) {
      debugPrint('[Update] error: $e');
      return null;
    }
  }

  /// Принудительное ли обновление
  static Future<bool> shouldForceUpdate(AppVersion remote) async {
    if (remote.forceUpdate) return true;
    try {
      final info = await PackageInfo.fromPlatform();
      return _compareVersions(remote.minSupportedVersion, info.version) > 0;
    } catch (_) {
      return false;
    }
  }

  static int _compareVersions(String a, String b) {
    final aa = a.split('.').map((s) => int.tryParse(s) ?? 0).toList();
    final bb = b.split('.').map((s) => int.tryParse(s) ?? 0).toList();
    final len = aa.length > bb.length ? aa.length : bb.length;
    while (aa.length < len) aa.add(0);
    while (bb.length < len) bb.add(0);
    for (var i = 0; i < len; i++) {
      if (aa[i] < bb[i]) return -1;
      if (aa[i] > bb[i]) return 1;
    }
    return 0;
  }
}