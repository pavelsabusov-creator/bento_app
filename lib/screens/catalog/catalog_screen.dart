import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config.dart';
import '../../models/banner_item.dart';
import '../../models/product.dart';
import '../../services/catalog_service.dart';
import '../../services/cart_service.dart';
import '../../services/city_service.dart';
import '../../services/image_memory_cache.dart';
import '../../services/photo_cache_service.dart';
import '../../services/street_service.dart';
import '../../services/ws_service.dart';
import '../../widgets/app_header.dart';
import '../../widgets/category_panel.dart';
import '../../widgets/city_picker_modal.dart';
import '../../widgets/no_refresh.dart';
import '../../widgets/product_image.dart';
import 'product_sheet.dart';
import 'promotions_sheet.dart';

class CatalogScreen extends StatefulWidget {
  const CatalogScreen({super.key});

  @override
  State<CatalogScreen> createState() => _CatalogScreenState();
}

class _CatalogScreenState extends State<CatalogScreen> {
  int? _selectedCategoryId;
  String _search = '';
  ScrollController _catalogScrollCtrl = ScrollController();
  bool _showBackToTop = false;
  StreamSubscription? _wsSub;
  CatalogService? _catalog;
  CityService? _cityService;
  String? _lastCityId;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _catalog = context.read<CatalogService>();
    final cs = context.read<CityService>();
    if (!identical(cs, _cityService)) {
      _cityService?.removeListener(_onCityChanged);
      _cityService = cs;
      _lastCityId = cs.currentCityId;
      cs.addListener(_onCityChanged);
    }
  }

  @override
  void initState() {
    super.initState();
    _catalogScrollCtrl.addListener(_onCatalogScroll);
    _wsSub = WsService.instance.events.listen((event) {
      final table = event['table'];
      if (table == 'products' ||
          table == 'categories' ||
          table == 'stop_list_products' ||
          table == 'stop_list_categories' ||
          table == 'banners' ||
          table == 'promotions' ||
          table == 'promotion_categories' ||
          table == 'promotion_products' ||
          table == 'promotion_cross_categories' ||
          table == 'coupons' ||
          table == 'catalog_reloaded') {
        debugPrint('WS: Обновление каталога ($table)');

        // Очищаем кэш фото при обновлении каталога
        if (table == 'product_photos') {
          final productId = event['product_id'];
          if (productId is int) {
            Product? found;
            for (final p in _catalog!.products) {
              if (p.id == productId) {
                found = p;
                break;
              }
            }
            if (found != null) {
              for (final fn in found.photos) {
                // Сбрасываем кэш фото для этого товара
                PhotoCacheService.instance.refreshPhoto(fn);
              }
            }
          }
          ImageMemoryCache.clear();
          ProductImage.clearCache();
        }

        if (mounted) {
          context.read<CatalogService>().refreshFromServer();
        }
      }
    });
  }

  @override
  void dispose() {
    _catalogScrollCtrl.removeListener(_onCatalogScroll);
    _wsSub?.cancel();
    _cityService?.removeListener(_onCityChanged);
    _catalogScrollCtrl.dispose();
    super.dispose();
  }

  void _onCatalogScroll() {
    if (!_catalogScrollCtrl.hasClients) return;
    final show = _catalogScrollCtrl.offset > 100;
    if (show != _showBackToTop && mounted) {
      setState(() => _showBackToTop = show);
    }
  }

  /// Смена города: сбрасываем выбранную категорию и поиск
  void _onCityChanged() {
    final cs = _cityService;
    if (cs == null) return;
    if (_lastCityId == cs.currentCityId) return;
    _lastCityId = cs.currentCityId;
    if (!mounted) return;
    setState(() {
      _selectedCategoryId = null;
      _search = '';
    });
    _scrollToTopAfterBuild();
  }

  Future<void> _openCityPicker() async {
    final changed = await CityPickerModal.show(context);
    if (!changed || !mounted) return;

    try { await CartService.instance.clear(); } catch (_) {}

    // Сбрасываем фильтры при смене города
    debugPrint('[openCityPicker] BEFORE reset: selCatId=$_selectedCategoryId search=$_search');
    setState(() {
      _selectedCategoryId = null;
      _search = '';
    });
    debugPrint('[openCityPicker] AFTER reset: selCatId=$_selectedCategoryId search=$_search');

    // Перезагружаем каталог для нового города (per-host кэш)
    await CatalogService.instance.reload();
    StreetService.instance.refresh(); // Обновляем улицы для нового города
  }

  @override
  Widget build(BuildContext context) {
    final cat = context.watch<CatalogService>();
    debugPrint('[CatalogScreen.build] host=${AppConfig.apiHost} products=${cat.products.length} tree=${cat.categoriesTree.length}');
    if (cat.categoriesTree.isNotEmpty) {
      debugPrint('[CatalogScreen.cats] ' + cat.categoriesTree.take(5).map((c) => c.name).join(' | '));
    }
    if (cat.products.isNotEmpty) {
      debugPrint('[CatalogScreen.prods] ' + cat.products.take(5).map((p) => p.name).join(' | '));
    }

    return Scaffold(
      body: Stack(
        children: [
          Column(
            children: [
              AppHeader(onCityTap: _openCityPicker),
              if (cat.categoriesTree.isNotEmpty)
                CategoryPanel(
                  key: ValueKey(AppConfig.apiHost),
                  tree: cat.categoriesTree,
                  selectedId: _selectedCategoryId,
                  onSelect: (id) {
                    setState(() {
                      _selectedCategoryId = id;
                      _search = '';
                    });
                    _scrollToTopAfterBuild();
                  },
                  onSearch: (q) {
                    setState(() {
                      _search = q;
                      _selectedCategoryId = null;
                    });
                    _scrollToTopAfterBuild();
                  },
                  search: _search,
                ),
              if (cat.error != null)
                Container(
                  width: double.infinity,
                  color: Colors.red.shade100,
                  padding: const EdgeInsets.all(8),
                  child: Text('Ошибка: ${cat.error}', style: const TextStyle(color: Colors.red)),
                ),
              if (cat.loading && cat.products.isNotEmpty)
                const LinearProgressIndicator(color: Color(0xFFFF9800), minHeight: 2),
              Expanded(
                child: cat.products.isEmpty && !cat.loading
                    ? Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const Icon(Icons.cloud_download, size: 80, color: Color(0xFFFF9800)),
                            const SizedBox(height: 16),
                            const Text('Нет связи с сервером', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
                            const SizedBox(height: 8),
                            const Text('Проверьте интернет и попробуйте снова', style: TextStyle(color: Colors.grey)),
                            const SizedBox(height: 20),
                            FilledButton.icon(
                              onPressed: () => context.read<CatalogService>().refreshFromServer(),
                              icon: const Icon(Icons.refresh),
                              label: const Text('Обновить меню'),
                              style: FilledButton.styleFrom(
                                backgroundColor: const Color(0xFFFF9800),
                                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
                              ),
                            ),
                          ],
                        ),
                      )
                    : NoRefresh(
                        onRefresh: () => context.read<CatalogService>().refreshFromServer(),
                        child: CustomScrollView(
                          controller: _catalogScrollCtrl,
                          slivers: [
                            if (cat.banners.isNotEmpty && _search.isEmpty && _selectedCategoryId == null)
                              SliverToBoxAdapter(child: _BannersCarousel(banners: cat.banners)),
                            if (cat.activePromotions.isNotEmpty || cat.activeCoupons.isNotEmpty)
                            SliverToBoxAdapter(
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
                                child: Material(
                                  color: const Color(0xFFFFF3E0),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                    side: const BorderSide(
                                        color: Color(0xFFFF9800), width: 2),
                                  ),
                                  clipBehavior: Clip.antiAlias,
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(12),
                                    onTap: () => showPromotionsSheet(context),
                                    child: const Padding(
                                      padding: EdgeInsets.symmetric(horizontal: 14, vertical: 3),
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        crossAxisAlignment: CrossAxisAlignment.center,
                                        children: [
                                          Row(
                                            mainAxisAlignment: MainAxisAlignment.center,
                                            children: [
                                              Text('🎁', style: TextStyle(fontSize: 14)),
                                              SizedBox(width: 6),
                                              Text('Акции, скидки, купоны',
                                                  textAlign: TextAlign.center,
                                                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.black87)),
                                            ],
                                          ),
                                          SizedBox(height: 1),
                                          Text('Нажмите для просмотра акций',
                                              textAlign: TextAlign.center,
                                              style: TextStyle(fontSize: 9, color: Colors.black)),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            SliverPadding(
                              padding: const EdgeInsets.all(6),
                              sliver: _ProductsGrid(products: _filterProducts(cat)),
                            ),
                          ],
                        ),
                      ),
              ),
            ],
          ),
          // Кнопка "Наверх"
          if (_showBackToTop)
            Positioned(
            left: 16,
            bottom: 56,
            child: Opacity(
              opacity: 0.7,
              child: FloatingActionButton(
                mini: false,
                heroTag: 'catalog_up',
                backgroundColor: const Color(0xFFFF9800),
                onPressed: () {
                  if (_catalogScrollCtrl.hasClients) {
                    _catalogScrollCtrl.animateTo(
                      0,
                      duration: const Duration(milliseconds: 400),
                      curve: Curves.easeOut,
                    );
                  }
                },
                child: const Icon(Icons.keyboard_arrow_up, size: 28, color: Colors.white),
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<Product> _filterProducts(CatalogService cat) {
    var list = cat.products;
    debugPrint('[filter] host=${AppConfig.apiHost} selCatId=$_selectedCategoryId search=$_search products=${cat.products.length}');
    // ⭐ Стоп-лист: скрываем остановленные товары и категории
    list = list.where((p) => !cat.isProductStopped(p)).toList();
    // Фильтрация: поиск по названию + категории (включая подкатегории)
    if (_search.isNotEmpty) {
      final q = _search.toLowerCase();
      return list.where((p) => p.name.toLowerCase().contains(q)).toList();
    }
    if (_selectedCategoryId != null) {
      final ids = cat.categoryIdsWithChildren(_selectedCategoryId!);
      list = list.where((p) => p.categoryId != null && ids.contains(p.categoryId)).toList();
    }
    return list;
  }

  /// Прокрутка вверх после перестроения UI
  void _scrollToTopAfterBuild() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_catalogScrollCtrl.hasClients) return;
      _catalogScrollCtrl.animateTo(
        0,
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeOut,
      );
    });
  }
}

class _BannersCarousel extends StatefulWidget {
  final List<BannerItem> banners;
  const _BannersCarousel({required this.banners});

  @override
  State<_BannersCarousel> createState() => _BannersCarouselState();
}

class _BannersCarouselState extends State<_BannersCarousel> {
  final _ctrl = PageController();
  int _index = 0;
  Timer? _autoTimer;

  @override
  void initState() {
    super.initState();
    _startAutoScroll();
  }

  void _startAutoScroll() {
    _autoTimer?.cancel();
    if (widget.banners.length <= 1) return;
    _autoTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (!_ctrl.hasClients) return;
      final next = (_index + 1) % widget.banners.length;
      _ctrl.animateToPage(
        next,
        duration: const Duration(milliseconds: 400),
        curve: Curves.easeInOut,
      );
    });
  }

  void _stopAutoScroll() {
    _autoTimer?.cancel();
  }

  @override
  void dispose() {
    _autoTimer?.cancel();
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.banners.isEmpty) return const SizedBox.shrink();
    return Column(
      children: [
        SizedBox(
          height: 180,
          child: NotificationListener<ScrollNotification>(
            onNotification: (notif) {
              if (notif is ScrollStartNotification) {
                _stopAutoScroll();
              } else if (notif is ScrollEndNotification) {
                Future.delayed(const Duration(seconds: 3), () {
                  if (mounted) _startAutoScroll();
                });
              }
              return false;
            },
            child: PageView.builder(
              controller: _ctrl,
              itemCount: widget.banners.length,
              onPageChanged: (i) => setState(() => _index = i),
              itemBuilder: (_, i) {
                final b = widget.banners[i];
                final url = '${AppConfig.apiHost}/static/banners/${b.imageFilename}';
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child: b.imageFilename.isNotEmpty
                        ? ProductImage(url: url, fit: BoxFit.cover, memCacheWidth: 800)
                        : Container(color: Colors.grey.shade200),
                  ),
                );
              },
            ),
          ),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: List.generate(widget.banners.length, (i) {
            return Container(
              margin: const EdgeInsets.symmetric(horizontal: 3, vertical: 4),
              width: _index == i ? 18 : 8,
              height: 8,
              decoration: BoxDecoration(
                color: _index == i ? const Color(0xFFFF9800) : Colors.grey.shade300,
                borderRadius: BorderRadius.circular(4),
              ),
            );
          }),
        ),
      ],
    );
  }
}

class _ProductsGrid extends StatelessWidget {
  final List<Product> products;
  const _ProductsGrid({required this.products});

  @override
  Widget build(BuildContext context) {
    if (products.isEmpty) {
      return const SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsets.all(40),
          child: Center(child: Text('Товары не найдены', style: TextStyle(fontSize: 16, color: Colors.grey))),
        ),
      );
    }

    // Сетка по 2 товара в ряд
    final rowCount = (products.length + 1) ~/ 2;

    return SliverList(
      delegate: SliverChildBuilderDelegate(
        (ctx, rowIdx) {
          final leftIdx = rowIdx * 2;
          final rightIdx = leftIdx + 1;
          final left = products[leftIdx];
          final right = rightIdx < products.length ? products[rightIdx] : null;
          final isFirst = rowIdx == 0;

          return Padding(
            padding: EdgeInsets.fromLTRB(6, isFirst ? 6 : 0, 6, 6),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: _ProductCard(product: left)),
                  const SizedBox(width: 6),
                  Expanded(
                    child: right != null
                        ? _ProductCard(product: right)
                        : const SizedBox.shrink(),
                  ),
                ],
              ),
            ),
          );
        },
        childCount: rowCount,
      ),
    );
  }
}

class _ProductCard extends StatelessWidget {
  final Product product;
  const _ProductCard({required this.product});

  @override
  Widget build(BuildContext context) {
    final cart = context.watch<CartService>();
    final qty = cart.quantityForProduct(product.id);
    final photoUrl = product.firstPhoto != null
        ? '${AppConfig.apiHost}/api/product-photo/${product.firstPhoto}'
        : null;
    final labels = product.labels.take(3).toList();
    final inCart = qty > 0;

    return Card(
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: inCart ? const Color(0xFF27AE60) : Colors.transparent,
          width: 2,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.max,
        children: [
          // ФОТО (AspectRatio 1:1)
          AspectRatio(
            aspectRatio: 1,
            child: Stack(
              children: [
                Positioned.fill(
                  child: photoUrl != null
                      ? _buildLocalOrNetworkImage(photoUrl, product.firstPhoto!)
                      : Container(
                          color: Colors.grey.shade100,
                          child: const Icon(Icons.image, size: 40, color: Colors.grey),
                        ),
                ),
                if (labels.isNotEmpty)
                  Positioned(
                    top: 6,
                    left: 0,
                    right: 0,
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (final label in labels)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 2),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                                decoration: BoxDecoration(
                                  color: _parseColor(label.color),
                                  borderRadius: BorderRadius.circular(10),
                                  boxShadow: const [
                                    BoxShadow(color: Colors.black26, blurRadius: 4),
                                  ],
                                ),
                                child: Text(
                                  label.name,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),

          // НАЗВАНИЕ: вес + описание
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: double.infinity,
                  child: Text(
                    product.displayName,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                ),
                if (product.description.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    product.description,
                    style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
                  ),
                ],
              ],
            ),
          ),

          // ПУСТОЕ МЕСТО (чтобы прижать цену к низу)
          const Spacer(),

          // ЦЕНА + КНОПКИ
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                // Вес
                if (product.weight > 0) ...[
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: Colors.grey.shade100,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '${product.weight} ${product.unit.isEmpty ? "" : product.unit}',
                      style: const TextStyle(fontSize: 10, color: Colors.black54),
                    ),
                  ),
                  const SizedBox(height: 6),
                ],

                // Цена + Кнопка
                SizedBox(
                  height: 34,
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      const priceStyle = TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFFFF9800),
                      );
                      final priceText = '${product.price.toStringAsFixed(0)} ₽';
                      final available = constraints.maxWidth;
                      final priceWidth =
                          _measureTextWidth(context, priceText, priceStyle);

                      if (inCart && product.hasModifiers) {
                        const labelStyle = TextStyle(fontSize: 11, color: Colors.grey);
                        final labelText = 'В корзине: $qty';
                        final labelWidth =
                            _measureTextWidth(context, labelText, labelStyle);
                        const addSize = 32.0;
                        const gap = 6.0;
                        final fixedWidth = addSize + gap + gap;
                        final textWidth = priceWidth + labelWidth;
                        final freeForText = available - fixedWidth;
                        final scale = textWidth > 0 && freeForText < textWidth
                            ? (freeForText / textWidth).clamp(0.35, 1.0)
                            : 1.0;
                        return Row(
                          children: [
                            Text(
                              priceText,
                              maxLines: 1,
                              softWrap: false,
                              style: priceStyle.copyWith(fontSize: 16 * scale),
                            ),
                            const Spacer(),
                            Text(
                              labelText,
                              maxLines: 1,
                              softWrap: false,
                              style: labelStyle.copyWith(fontSize: 11 * scale),
                            ),
                            const SizedBox(width: gap),
                            _addBtn(context, green: true),
                          ],
                        );
                      }

                      if (inCart && !product.hasModifiers) {
                        const qtyStyle =
                            TextStyle(fontWeight: FontWeight.bold, fontSize: 14);
                        final qtyWidth =
                            _measureTextWidth(context, '$qty', qtyStyle);
                        final controlsWidth = 28.0 + 12.0 + qtyWidth + 28.0;
                        final freeForPrice = available - 6.0 - controlsWidth;
                        final scale = priceWidth > 0 && freeForPrice < priceWidth
                            ? (freeForPrice / priceWidth).clamp(0.35, 1.0)
                            : 1.0;
                        return Row(
                          children: [
                            Text(
                              priceText,
                              maxLines: 1,
                              softWrap: false,
                              style: priceStyle.copyWith(fontSize: 16 * scale),
                            ),
                            const Spacer(),
                            Row(
                              children: [
                                _qtyBtn(
                                  icon: Icons.remove,
                                  onTap: () => cart.changeQuantity('${product.id}', -1),
                                ),
                                Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 6),
                                  child: Text(
                                    '$qty',
                                    style: qtyStyle,
                                  ),
                                ),
                                _qtyBtn(
                                  icon: Icons.add,
                                  onTap: () => cart.changeQuantity('${product.id}', 1),
                                ),
                              ],
                            ),
                          ],
                        );
                      }

                      final freeForPrice = available - 6.0 - 32.0;
                      final scale = priceWidth > 0 && freeForPrice < priceWidth
                          ? (freeForPrice / priceWidth).clamp(0.35, 1.0)
                          : 1.0;
                      return Row(
                        children: [
                          Text(
                            priceText,
                            maxLines: 1,
                            softWrap: false,
                            style: priceStyle.copyWith(fontSize: 16 * scale),
                          ),
                          const Spacer(),
                          _addBtn(context, green: false),
                        ],
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  double _measureTextWidth(BuildContext context, String text, TextStyle style) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: Directionality.of(context),
      maxLines: 1,
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    return painter.width;
  }

  Widget _addBtn(BuildContext context, {required bool green}) {
    return GestureDetector(
      onTap: () {
        if (product.hasModifiers) {
          showDialog(
            context: context,
            barrierDismissible: false,
            builder: (_) => ProductSheet(product: product),
          );
        } else {
          context.read<CartService>().addSimple(product);
        }
      },
      child: Container(
        width: 32,
        height: 32,
        decoration: BoxDecoration(
          color: green ? const Color(0xFF27AE60) : const Color(0xFFFF9800),
          shape: BoxShape.circle,
        ),
        child: const Icon(Icons.add, color: Colors.white, size: 20),
      ),
    );
  }

  Widget _qtyBtn({required IconData icon, required VoidCallback onTap}) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 28,
        height: 28,
        decoration: const BoxDecoration(
          color: Color(0xFFFF9800),
          shape: BoxShape.circle,
        ),
        child: Icon(icon, color: Colors.white, size: 16),
      ),
    );
  }

  Widget _buildLocalOrNetworkImage(String url, String filename) {
    final localPath = PhotoCacheService.instance.getLocalPathSync(filename);
    if (localPath != null) {
      return Image.file(
        File(localPath),
        fit: BoxFit.cover,
        cacheWidth: 600,
        errorBuilder: (ctx, err, stack) => _networkFallback(url),
      );
    }
    return _networkFallback(url);
  }

  Widget _networkFallback(String url) {
    return ProductImage(
      url: url,
      fit: BoxFit.cover,
      memCacheWidth: 600,
    );
  }

  Color _parseColor(String hex) {
    try {
    final h = hex.replaceAll('#', '');
      if (h.length == 6) return Color(int.parse('FF$h', radix: 16));
      if (h.length == 8) return Color(int.parse(h, radix: 16));
    } catch (_) {}
    return Colors.blueGrey;
  }
}