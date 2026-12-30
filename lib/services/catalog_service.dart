import 'package:flutter/foundation.dart' hide Category;
import '../api/api_client.dart';
import '../config.dart';
import '../models/category.dart';
import '../models/product.dart';
import '../models/banner_item.dart';
import 'catalog_cache.dart';

class CatalogService extends ChangeNotifier {
  static final CatalogService instance = CatalogService._();
  CatalogService._();

  List<AppCategory> categoriesTree = [];
  List<Product> products = [];
  List<BannerItem> banners = [];
  List<Map<String, dynamic>> activePromotions = [];
  List<Map<String, dynamic>> activeCoupons = [];
  bool loading = false;
  bool fromCache = false;
  String? error;

  // ⭐ Стоп-лист (товары/категории, временно скрытые на сайте/кассе)
  Set<int> stopListProductIds = {};
  Set<int> stopListCategoryIds = {};

  /// ⭐ Загрузка при старте: кэш мгновенно + проверка версии на сервере.
  Future<void> loadWithCache() async {
    final cached = await CatalogCache.load();
    if (cached != null) {
      try {
        categoriesTree = (cached['tree'] as List)
            .map((e) => AppCategory.fromJson(e as Map<String, dynamic>))
            .toList();
        products = (cached['products'] as List)
            .map((e) => Product.fromJson(e as Map<String, dynamic>))
            .toList();
        banners = (cached['banners'] as List)
            .map((e) => BannerItem.fromJson(e as Map<String, dynamic>))
            .toList();
        fromCache = true;
        debugPrint('CATALOG: из кэша tree=${categoriesTree.length}, products=${products.length}, banners=${banners.length}');
        notifyListeners();
      } catch (e) {
        debugPrint('Cache parse error: $e');
      }
    }
    await _loadActivePromotions();
    await _loadActiveCoupons();
    await _checkVersionAndUpdate();
    await loadStopLists();
  }

  /// Загружает активные акции (для показа кнопки «Акции и скидки»).
  Future<void> _loadActivePromotions() async {
    try {
      final raw = await ApiClient.get('/api/promotions/active', withAuth: false);
      if (raw is List) {
        activePromotions = raw
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        debugPrint('CATALOG: activePromotions=${activePromotions.length}');
      } else {
        activePromotions = [];
      }
    } catch (e) {
      debugPrint('CATALOG: activePromotions error: $e');
    }
  }

  /// Загружает активные купоны (для показа кнопки и блока акций/купонов).
  Future<void> _loadActiveCoupons() async {
    try {
      final raw = await ApiClient.get('/api/coupons', withAuth: false);
      if (raw is List) {
        activeCoupons = raw
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        debugPrint('CATALOG: activeCoupons=${activeCoupons.length}');
      } else {
        activeCoupons = [];
      }
    } catch (e) {
      debugPrint('CATALOG: activeCoupons error: $e');
    }
  }

  /// ⭐ Проверить версию и скачать только изменившееся.
  Future<void> _checkVersionAndUpdate() async {
    try {
      final versionRaw = await ApiClient.get('/api/catalog/version', withAuth: false);
      if (versionRaw is! Map) {
        debugPrint('CATALOG: /api/catalog/version — не Map');
        return;
      }

      final serverVersion = <String, String>{
        'categories': versionRaw['categories']?.toString() ?? '',
        'products': versionRaw['products']?.toString() ?? '',
        'photos': versionRaw['photos']?.toString() ?? '',
        'banners': versionRaw['banners']?.toString() ?? '',
        'promotions': versionRaw['promotions']?.toString() ?? '',
      };

      final localVersion = await CatalogCache.loadVersion();

      final needCategories = localVersion == null ||
          localVersion['categories'] != serverVersion['categories'];
      final needProducts = localVersion == null ||
          localVersion['products'] != serverVersion['products'];
      final needPromotions = localVersion == null ||
          localVersion['promotions'] != serverVersion['promotions'];
      final needBanners = localVersion == null ||
          localVersion['banners'] != serverVersion['banners'] ||
          needPromotions;

      debugPrint('CATALOG version: categories=${needCategories ? "СБРОС" : "OK"}, '
          'products=${needProducts ? "СБРОС" : "OK"}, '
          'banners=${needBanners ? "СБРОС" : "OK"}, '
          'promotions=${needPromotions ? "СБРОС" : "OK"}');

      if (!needCategories && !needProducts && !needBanners && products.isNotEmpty) {
        debugPrint('CATALOG: всё совпало — ничего не качаем');
        fromCache = false;
        loading = false;
        notifyListeners();
        return;
      }

      loading = true;
      notifyListeners();

      // ⭐ Строго последовательно — не плодим параллельные соединения (эмулятор!)
      if (needCategories) {
        try {
          final raw = await ApiClient.get('/api/categories/tree');
          if (raw is List) {
            categoriesTree = raw
                .map((e) => AppCategory.fromJson(e as Map<String, dynamic>))
                .toList();
            debugPrint('CATALOG: tree=${categoriesTree.length}');
          }
        } catch (e) {
          debugPrint('CATALOG: categories error: $e');
        }
      }

      if (needProducts) {
        try {
          final raw = await ApiClient.get('/api/products');
          if (raw is List) {
            products = raw
                .map((e) => Product.fromJson(e as Map<String, dynamic>))
                .toList();
            debugPrint('CATALOG: products=${products.length}');
          }
        } catch (e) {
          debugPrint('CATALOG: products error: $e');
        }
      }

      if (needBanners) {
        try {
          final raw = await ApiClient.get('/api/banners');
          if (raw is List) {
            banners = raw
                .map((e) => BannerItem.fromJson(e as Map<String, dynamic>))
                .toList();
            debugPrint('CATALOG: banners=${banners.length}');
          }
        } catch (e) {
          debugPrint('CATALOG: banners error: $e');
        }
      }

      // Сохраняем кэш + версию
      try {
        await CatalogCache.save(
          categoriesTree: categoriesTree.map(_catToJson).toList(),
          products: products.map(_productToJson).toList(),
          banners: banners.map(_bannerToJson).toList(),
        );
        await CatalogCache.saveVersion(serverVersion);
      } catch (e) {
        debugPrint('CATALOG: cache save error: $e');
      }

      fromCache = false;
      loading = false;
      notifyListeners();
      debugPrint('CATALOG: обновление завершено');
    } catch (e) {
      debugPrint('CATALOG: version check error: $e');
      loading = false;
      notifyListeners();
    }
  }

  /// ⭐ Принудительная перезагрузка (при смене города).
  Future<void> reload() async {
    debugPrint('CATALOG: reload() для ${AppConfig.apiHost}');
    categoriesTree = [];
    products = [];
    banners = [];
    activePromotions = [];
    activeCoupons = [];
    fromCache = false;
    error = null;
    loading = true;
    notifyListeners();
    await loadWithCache();
  }

  /// Старый метод — фоновое обновление (для совместимости).
  Future<void> refreshFromServer() async {
    loading = true;
    error = null;
    notifyListeners();
    try {
      // Строго последовательно
      final treeRaw = await ApiClient.get('/api/categories/tree') as List<dynamic>? ?? [];
      final productsRaw = await ApiClient.get('/api/products') as List<dynamic>? ?? [];
      final bannersRaw = await ApiClient.get('/api/banners') as List<dynamic>? ?? [];
      await _loadActivePromotions();
      await _loadActiveCoupons();

      categoriesTree = treeRaw
          .map((e) => AppCategory.fromJson(e as Map<String, dynamic>))
          .toList();
      products = productsRaw
          .map((e) => Product.fromJson(e as Map<String, dynamic>))
          .toList();
      banners = bannersRaw
          .map((e) => BannerItem.fromJson(e as Map<String, dynamic>))
          .toList();
      fromCache = false;

      await CatalogCache.save(
        categoriesTree: treeRaw,
        products: productsRaw,
        banners: bannersRaw,
      );
      debugPrint('CATALOG: сервер tree=${treeRaw.length}, products=${productsRaw.length}, banners=${bannersRaw.length}');
      await loadStopLists();
    } catch (e) {
      error = e.toString();
      debugPrint('CatalogService error: $e');
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  Product? findProduct(int id) {
    try {
      return products.firstWhere((p) => p.id == id);
    } catch (_) {
      return null;
    }
  }

  /// ⭐ Стоп-лист: загружает остановленные товары/категории с VPS.
  Future<void> loadStopLists() async {
    try {
      final p = await ApiClient.get('/api/stop_list_products', withAuth: false);
      final c = await ApiClient.get('/api/stop_list_categories', withAuth: false);
      final prodIds = <int>{};
      if (p is List) {
        for (final x in p) {
          if (x is Map) {
            final id = x['product_id'] ?? x['id'];
            if (id is num) prodIds.add(id.toInt());
          }
        }
      }
      final catIds = <int>{};
      if (c is List) {
        for (final x in c) {
          if (x is Map) {
            final id = x['category_id'] ?? x['id'];
            if (id is num) catIds.add(id.toInt());
          }
        }
      }
      stopListProductIds = prodIds;
      stopListCategoryIds = catIds;
      debugPrint('STOPLIST: products=${prodIds.length} categories=${catIds.length}');
      notifyListeners();
    } catch (e) {
      debugPrint('STOPLIST error: $e');
    }
  }

  /// Товар скрыт стоп-листом (сам товар или его категория)?
  bool isProductStopped(Product p) {
    if (stopListProductIds.contains(p.id)) return true;
    if (p.categoryId != null && stopListCategoryIds.contains(p.categoryId)) return true;
    return false;
  }

  List<int> categoryIdsWithChildren(int catId) {
    final cat = findCategory(catId);
    if (cat == null) return [catId];
    return cat.getAllIds();
  }

  AppCategory? findCategory(int id) {
    AppCategory? search(List<AppCategory> list) {
      for (final c in list) {
        if (c.id == id) return c;
        final found = search(c.children);
        if (found != null) return found;
      }
      return null;
    }
    return search(categoriesTree);
  }

  // ⭐ Сериализация для кэша — только то, что нужно для fromJson.
  // (Проще сохранять исходные JSON, но у нас уже объекты в памяти.
  //  Если у моделей есть toJson — используем; иначе вручную.)

  Map<String, dynamic> _catToJson(AppCategory c) {
    return {
      'id': c.id,
      'name': c.name,
      'parent_id': c.parentId,
      'sort_order': c.sortOrder,
      'products_count': c.productsCount,
      'total_products_count': c.totalProductsCount,
      'children': c.children.map(_catToJson).toList(),
    };
  }

  Map<String, dynamic> _productToJson(Product p) {
    return {
      'id': p.id,
      'category_id': p.categoryId,
      'name': p.name,
      'price': p.price,
      'description': p.description,
      'weight': p.weight,
      'unit': p.unit,
      'photos': p.photos,
      'labels': p.labels
          .map((l) => {'id': l.id, 'name': l.name, 'color': l.color})
          .toList(),
      'modifier_groups': p.modifierGroups
          .map((g) => {
                'id': g.id,
                'name': g.name,
                'min_select': g.minSelect,
                'max_select': g.maxSelect,
                'modifiers': g.modifiers
                    .map((m) => {
                          'id': m.id,
                          'name': m.name,
                          'price': m.price,
                        })
                    .toList(),
              })
          .toList(),
    };
  }

  Map<String, dynamic> _bannerToJson(BannerItem b) {
    return {
      'id': b.id,
      'name': b.name,
      'image_filename': b.imageFilename,
    };
  }
}