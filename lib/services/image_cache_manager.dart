import 'package:flutter_cache_manager/flutter_cache_manager.dart';

/// Свой CacheManager — чтобы кеш картинок ЖИЛ ГОД и не очищался
/// системой при перезапуске приложения.
class ImageCacheManager {
  static const key = 'bentoImageCache';
  static CacheManager? _instance;

  static CacheManager get instance {
    _instance ??= CacheManager(
      Config(
        key,
        // ⭐ Хранить год ⭐
        stalePeriod: const Duration(days: 365),
        // ⭐ Максимум объектов ⭐
        maxNrOfCacheObjects: 2000,
        repo: JsonCacheInfoRepository(databaseName: key),
        fileService: HttpFileService(),
      ),
    );
    return _instance!;
  }
}