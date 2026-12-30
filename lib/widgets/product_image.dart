import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../api/api_client.dart';
import '../services/photo_cache_service.dart';

/// Сетевой fallback для фото товара (без вечного дискового кэша).
///
/// Дисковый кэш — в PhotoCacheService (product_photos/<город>/<filename>).
/// ProductImage используется ТОЛЬКО когда локального файла нет
/// (например, фото ещё не синхронизировано) — качает в память и рисует.
///
/// ⭐ При загрузке сначала проверяем диск (getFile), и только если файла
/// нет — качаем из сети. Это убирает «качалось каждый запуск».
///
/// cacheKey — ключ для in-memory кэша (чтобы не перекачивать при rebuild).
/// Если фото удалили на сервере — ProductImage получит 404 и покажет placeholder.
class ProductImage extends StatefulWidget {
  final String url;
  final String? cacheKey;
  final BoxFit fit;
  final int? memCacheWidth;

  const ProductImage({
    super.key,
    required this.url,
    this.cacheKey,
    this.fit = BoxFit.cover,
    this.memCacheWidth,
  });

  /// Очистить кэш байтов изображений (например, после обновления фото).
  static void clearCache() {
    _BytesCache.clearCache();
  }

  @override
  State<ProductImage> createState() => _ProductImageState();
}

/// Глобальный in-memory кэш байтов (по url+cacheKey), чтобы не качать повторно.
class _BytesCache {
  static const int _maxEntries = 80;
  static final Map<String, Uint8List> _cache = {};
  static final Map<String, Future<Uint8List?>> _loading = {};

  static String _key(String url, String? cacheKey) =>
      cacheKey != null ? '$cacheKey|$url' : url;

  static void _put(String key, Uint8List bytes) {
    // Ограничиваем число байтов в памяти, чтобы не получить OOM при листании каталога.
    _cache.remove(key);
    _cache[key] = bytes;
    while (_cache.length > _maxEntries) {
      _cache.remove(_cache.keys.first);
    }
  }

  static Uint8List? getIfAvailable(String url, String? cacheKey) =>
      _cache[_key(url, cacheKey)];

  static Future<Uint8List?> get(String url, String? cacheKey) async {
    final k = _key(url, cacheKey);
    final existing = _cache.remove(k);
    if (existing != null) {
      _put(k, existing); // LRU: обновляем позицию
      return existing;
    }
    if (_loading.containsKey(k)) return _loading[k];

    final future = _load(url);
    _loading[k] = future;
    try {
      final bytes = await future;
      if (bytes != null) _put(k, bytes);
      return bytes;
    } finally {
      _loading.remove(k);
    }
  }

  static Future<Uint8List?> _load(String url) async {
    try {
      // filename из URL: site-rolls300-….png, review_….jpeg и т.д.
      final uri = Uri.parse(url);
      final filename = uri.pathSegments.isNotEmpty ? uri.pathSegments.last : '';

      // ⭐ Сначала ДИСК. Если файл уже в кэше — отдаём его, сеть не трогаем ⭐
      if (filename.isNotEmpty) {
        final cachedFile = await PhotoCacheService.instance.getFile(filename);
        if (cachedFile != null) {
          try {
            final cachedBytes = await cachedFile.readAsBytes();
            debugPrint('ProductImage: из дискового кэша $filename');
            return Uint8List.fromList(cachedBytes);
          } catch (e) {
            debugPrint('ProductImage read cache error: $e');
          }
        }
      }

      // В кэше нет — качаем из сети
      final raw = await ApiClient.getBytes(url);
      final bytes = Uint8List.fromList(raw);

      // Сохраняем на диск для следующих запусков
      if (filename.isNotEmpty) {
        try {
          await PhotoCacheService.instance.saveFromBytes(filename, raw);
        } catch (e) {
          debugPrint('ProductImage saveFromBytes: $e');
        }
      }

      return bytes;
    } catch (e) {
      debugPrint('ProductImage error: $e');
      return null;
    }
  }

  /// Очистить кэш байтов изображений.
  static void clearCache() {
    _BytesCache._cache.clear();
    _BytesCache._loading.clear();
  }

  /// Очистить кэш для URL (или весь, если url == null).
  static void invalidate(String? url) {
    if (url == null) {
      _BytesCache._cache.clear();
      _BytesCache._loading.clear();
      return;
    }
    _BytesCache._cache.removeWhere((k, _) => k == url || k.endsWith('|$url'));
  }
}

class _ProductImageState extends State<ProductImage> {
  Uint8List? _bytes;
  bool _loading = true;
  bool _error = false;

  @override
  void initState() {
    super.initState();
    final cached = _BytesCache.getIfAvailable(widget.url, widget.cacheKey);
    if (cached != null) {
      _bytes = cached;
      _loading = false;
    } else {
      _load();
    }
  }

  @override
  void didUpdateWidget(ProductImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url || oldWidget.cacheKey != widget.cacheKey) {
      _bytes = null;
      _error = false;
      _loading = true;
      final cached = _BytesCache.getIfAvailable(widget.url, widget.cacheKey);
      if (cached != null) {
        setState(() {
          _bytes = cached;
          _loading = false;
        });
      } else {
        _load();
      }
    }
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = false;
      _bytes = null;
    });

    final bytes = await _BytesCache.get(widget.url, widget.cacheKey);
    if (!mounted) return;
    if (bytes == null) {
      setState(() {
        _loading = false;
        _error = true;
      });
      return;
    }
    setState(() {
      _bytes = bytes;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_bytes != null) {
      return Image.memory(
        _bytes!,
        fit: widget.fit,
        cacheWidth: widget.memCacheWidth,
        errorBuilder: (ctx, err, stack) => _placeholder(),
      );
    }
    if (_loading) {
      return Container(
        color: Colors.grey.shade100,
        child: const Center(
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    }
    return _placeholder();
  }

  Widget _placeholder() {
    return Container(
      color: Colors.grey.shade100,
      child: const Icon(Icons.image, size: 40, color: Colors.grey),
    );
  }
}
