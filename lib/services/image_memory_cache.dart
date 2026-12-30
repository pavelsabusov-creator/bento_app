import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// Глобальное хранилище декодированных картинок в памяти.
/// Хранит ui.Image навсегда, пока жива программа.
/// Никакого повторного декодирования — RawImage рисует готовый ui.Image.
class ImageMemoryCache {
  static final Map<String, ui.Image> _cache = {};
  static final Map<String, Future<ui.Image?>> _loading = {};

  /// Получить ui.Image из памяти. Если нет — скачать и декодировать.
  static Future<ui.Image?> get(String url) async {
    // Уже в памяти
    if (_cache.containsKey(url)) return _cache[url];

    // Уже грузится — ждём тот же Future
    if (_loading.containsKey(url)) return _loading[url];

    final future = _load(url);
    _loading[url] = future;

    try {
      final img = await future;
      if (img != null) _cache[url] = img;
      return img;
    } finally {
      _loading.remove(url);
    }
  }

  static Future<ui.Image?> _load(String url) async {
    try {
      final resp = await http.get(Uri.parse(url));
      if (resp.statusCode != 200) {
        debugPrint('ImageMemoryCache: HTTP ${resp.statusCode} for $url');
        return null;
      }
      final bytes = resp.bodyBytes;
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      return frame.image;
    } catch (e) {
      debugPrint('ImageMemoryCache error: $e');
      return null;
    }
  }

  /// Уже в памяти? (без загрузки)
  static ui.Image? getIfAvailable(String url) => _cache[url];

  /// Очистить всю память (например, при выходе из приложения)
  static void clear() {
    for (final img in _cache.values) {
      img.dispose();
    }
    _cache.clear();
  }
}