import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config.dart';

/// Локальный кэш фото товаров.
///
/// 1. При старте — скачивает все фото с VPS в папку приложения
/// 2. Обрабатывает: ресайз до 600×600, сохраняет как JPG (качество 85)
/// 3. Дальше — Image.file с диска (мгновенно, без сети)
/// 4. При db_update: product_photos — перекачивает только это фото
///
/// Кэш разделён по городам: product_photos/<город>/<filename>,
/// чтобы одинаковые имена файлов из разных филиалов не пересекались.
class PhotoCacheService {
  static final PhotoCacheService instance = PhotoCacheService._();
  PhotoCacheService._();

  static const String _prefsKeyBase = 'photo_cache_versions_v1';
  static const int _maxSize = 600;
  static const int _jpgQuality = 85;

  Directory? _dir;
  String? _dirScope;         // город, для которого открыт _dir
  String? _versionsScope;    // город, для которого загружен _versions
  final Map<String, int> _versions = {};
  final Map<String, Future<File?>> _downloading = {};
  bool _initialized = false;

  bool get initialized => _initialized;

  /// Уникальный ключ города: имя города, иначе хост.
  String _cityScope() {
    final city = AppConfig.getCurrentCity();
    final name = (city?.name ?? '').trim();
    if (name.isNotEmpty) {
      return name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9а-яё]'), '_');
    }
    final host = Uri.tryParse(AppConfig.apiHost)?.host ?? '';
    return host.isNotEmpty ? host : 'default';
  }

  String _prefsKeyFor(String scope) => '${_prefsKeyBase}_$scope';

  Future<Directory> _getDir() async {
    final scope = _cityScope();
    if (_dir != null && _dirScope == scope) return _dir!;
    final base = await getApplicationDocumentsDirectory();
    final d = Directory('${base.path}/product_photos/$scope');
    if (!await d.exists()) {
      await d.create(recursive: true);
    }
    _dir = d;
    _dirScope = scope;
    return d;
  }

  /// Загрузить версии из SharedPreferences (для текущего города).
  Future<void> _loadVersions() async {
    final scope = _cityScope();
    if (_versionsScope != scope) {
      _versionsScope = scope;
      _versions.clear();   // город сменился — версии чужого города не подходят
    }
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefsKeyFor(scope));
    if (raw != null && raw.isNotEmpty) {
      final parts = raw.split('|');
      for (final p in parts) {
        final kv = p.split(':');
        if (kv.length == 2) {
          final v = int.tryParse(kv[1]);
          if (v != null) _versions[kv[0]] = v;
        }
      }
    }
  }

  /// ⭐ Инициализация кэша: загрузить версии из prefs + папку.
  /// ВЫЗЫВАТЬ ОДИН РАЗ ПРИ СТАРТЕ (main).
  Future<void> init() async {
    if (_initialized) return;
    await _getDir();
    await _loadVersions();
    _initialized = true;
    debugPrint('PhotoCache.init: versions=${_versions.length}, dir=${_dir?.path}');
  }

  Future<void> _saveVersions() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = _versions.entries.map((e) => '${e.key}:${e.value}').join('|');
    await prefs.setString(_prefsKeyFor(_versionsScope ?? _cityScope()), raw);
  }

  /// ⭐ Сохранить байты как файл в кэше (без ресайза, как есть).
  /// Используется ProductImage при первой загрузке фото.
  Future<File?> saveFromBytes(String filename, List<int> bytes) async {
    debugPrint('PhotoCache.saveFromBytes START: $filename (${bytes.length} bytes)');
    try {
      final dir = await _getDir();
      final file = File('${dir.path}/$filename');
      await file.writeAsBytes(bytes, flush: true);
      _versions[filename] = DateTime.now().millisecondsSinceEpoch;
      await _saveVersions();
      debugPrint('PhotoCache: savedFromBytes $filename (${bytes.length} bytes)');
      return file;
    } catch (e) {
      debugPrint('PhotoCache.saveFromBytes error: $e');
      return null;
    }
  }

  /// Скачать фото для конкретного города (по его baseUrl).
  Future<void> syncCity(
      String baseUrl,
      List<String> filenames, {
        void Function(int done, int total)? onProgress,
      }) async {
    await _loadVersions();
    final dir = await _getDir();

    final toDownload = <String>[];
    for (final fn in filenames) {
      final f = File('${dir.path}/$fn');
      if (!await f.exists()) {
        toDownload.add(fn);
      }
    }

    final total = toDownload.length;
    if (total == 0) return;

    int done = 0;
    const batchSize = 4;
    for (int i = 0; i < toDownload.length; i += batchSize) {
      final batch = toDownload.sublist(
        i,
        (i + batchSize > toDownload.length) ? toDownload.length : i + batchSize,
      );
      await Future.wait(batch.map((fn) async {
        await _downloadAndProcess(fn, baseUrl: baseUrl);
        done++;
        onProgress?.call(done, total);
      }));
    }
  }

  Future<void> syncAll(
      List<String> filenames, {
        void Function(int done, int total)? onProgress,
      }) async {
    await _loadVersions();
    final dir = await _getDir();

    final toDownload = <String>[];
    for (final fn in filenames) {
      final f = File('${dir.path}/$fn');
      if (!await f.exists()) {
        toDownload.add(fn);
      }
    }

    final total = toDownload.length;
    if (total == 0) {
      _initialized = true;
      return;
    }

    int done = 0;
    // Параллельно по 4 файла
    const batchSize = 4;
    for (int i = 0; i < toDownload.length; i += batchSize) {
      final batch = toDownload.sublist(
        i,
        (i + batchSize > toDownload.length) ? toDownload.length : i + batchSize,
      );
      await Future.wait(batch.map((fn) async {
        await _downloadAndProcess(fn);
        done++;
        onProgress?.call(done, total);
      }));
    }

    _initialized = true;
  }

  /// Сценарий B: при старте для каждого локального файла делаем HEAD-запрос,
  /// сравниваем ETag (приоритет) / Last-Modified. Если изменилось — перекачиваем.
  Future<void> syncVersions(
      List<String> filenames, {
        void Function(int done, int total)? onProgress,
      }) async {
    await _loadVersions();
    final dir = await _getDir();

    final toCheck = <String>[];
    for (final fn in filenames) {
      final f = File('${dir.path}/$fn');
      if (await f.exists()) {
        toCheck.add(fn);
      }
    }

    final total = toCheck.length;
    if (total == 0) return;

    int done = 0;
    const batchSize = 10;
    for (int i = 0; i < toCheck.length; i += batchSize) {
      final batch = toCheck.sublist(
        i,
        (i + batchSize > toCheck.length) ? toCheck.length : i + batchSize,
      );
      await Future.wait(batch.map((fn) async {
        await _checkAndRefresh(fn);
        done++;
        onProgress?.call(done, total);
      }));
    }
  }

  /// HEAD-запрос: сравнить ETag / Last-Modified с сохранённой версией.
  Future<void> _checkAndRefresh(String filename) async {
    try {
      final url = '${AppConfig.apiHost}/api/product-photo/$filename';
      final resp = await http.head(Uri.parse(url)).timeout(const Duration(seconds: 5));

      if (resp.statusCode != 200) return;

      final lastModified = resp.headers['last-modified'] ?? '';
      final etag = resp.headers['etag'] ?? '';

      // ⭐ Приоритет: ETag (надёжнее), потом Last-Modified ⭐
      final serverVersion = etag.isNotEmpty
          ? etag
          : (lastModified.isNotEmpty ? lastModified : '');

      if (serverVersion.isEmpty) return;

      final serverVersionInt = serverVersion.hashCode;

      final localVersion = _versions[filename];
      if (localVersion == null || localVersion != serverVersionInt) {
        debugPrint('PhotoCache: version changed for $filename');
        final dir = await _getDir();
        final f = File('${dir.path}/$filename');
        if (await f.exists()) {
          await f.delete();
        }
        await _downloadAndProcessWithVersion(filename, serverVersionInt);
      }
    } catch (e) {
      debugPrint('PhotoCache check error for $filename: $e');
    }
  }

  Future<File?> _downloadAndProcessWithVersion(String filename, int version) async {
    final file = await _downloadAndProcess(filename);
    if (file != null) {
      _versions[filename] = version;
      await _saveVersions();
    }
    return file;
  }

  /// Скачать одно фото, обработать, сохранить.
  Future<File?> _downloadAndProcess(String filename, {String? baseUrl}) async {
    if (_downloading.containsKey(filename)) {
      return _downloading[filename];
    }
    final future = _doDownload(filename, baseUrl: baseUrl);
    _downloading[filename] = future;
    try {
      return await future;
    } finally {
      _downloading.remove(filename);
    }
  }

  Future<File?> _doDownload(String filename, {String? baseUrl}) async {
    try {
      final dir = await _getDir();
      final file = File('${dir.path}/$filename');
      final url = '${baseUrl ?? AppConfig.apiHost}/api/product-photo/$filename';

      final resp = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 5));
      if (resp.statusCode != 200) {
        debugPrint('PhotoCache: HTTP ${resp.statusCode} for $filename');
        return null;
      }

      final rawBytes = resp.bodyBytes;

      // ⭐ Обрабатываем: ресайз до 600×600, качество 85 ⭐
      final decoded = img.decodeImage(rawBytes);
      if (decoded == null) {
        debugPrint('PhotoCache: decode failed for $filename');
        return null;
      }

      final resized = img.copyResize(
        decoded,
        width: decoded.width > _maxSize ? _maxSize : null,
        height: decoded.height > _maxSize ? _maxSize : null,
        maintainAspect: true,
        interpolation: img.Interpolation.average,
      );

      final processed = img.encodeJpg(resized, quality: _jpgQuality);

      await file.writeAsBytes(processed, flush: true);

      // ⭐ Обновляем версию — берём с сервера (ETag приоритет, потом Last-Modified) ⭐
      final etag = resp.headers['etag'] ?? '';
      final lastModified = resp.headers['last-modified'] ?? '';
      final serverVersion = etag.isNotEmpty ? etag : (lastModified.isNotEmpty ? lastModified : '');
      _versions[filename] = serverVersion.isNotEmpty
          ? serverVersion.hashCode
          : DateTime.now().millisecondsSinceEpoch;
      await _saveVersions();

      debugPrint('PhotoCache: saved $filename (${processed.length} bytes)');
      return file;
    } catch (e) {
      debugPrint('PhotoCache error: $e');
      return null;
    }
  }

  /// Получить File для filename. Если нет — null.
  Future<File?> getFile(String filename) async {
    final dir = await _getDir();
    final f = File('${dir.path}/$filename');
    if (await f.exists()) return f;
    return null;
  }

  /// Синхронно: есть ли файл локально (для build без await).
  String? getLocalPathSync(String filename) {
    final dir = _dir;
    if (dir == null) return null;
    final f = File('${dir.path}/$filename');
    if (f.existsSync()) return f.path;
    return null;
  }

  /// При db_update: product_photos — перекачать фото.
  Future<void> refreshPhoto(String filename) async {
    final dir = await _getDir();
    final f = File('${dir.path}/$filename');
    if (await f.exists()) {
      await f.delete();
    }
    _versions.remove(filename);
    await _saveVersions();
    await _downloadAndProcess(filename);
  }

  /// Удалить всё (для отладки). Чистит только текущий город.
  Future<void> clear() async {
    final dir = await _getDir();
    if (await dir.exists()) {
      await dir.delete(recursive: true);
    }
    _versions.clear();
    await _saveVersions();
    _dir = null;
    _dirScope = null;
    _versionsScope = null;
    _initialized = false;
  }
}
