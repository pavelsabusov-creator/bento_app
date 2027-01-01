import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../config.dart';
import '../services/auth_state.dart';
import '../services/cart_service.dart';
import '../services/city_service.dart';
import '../services/notification_navigation.dart';
import '../services/site_status_service.dart';
import '../widgets/app_block_alert_dialog.dart';
import 'catalog/catalog_screen.dart';
import 'cart/cart_screen.dart';
import 'reviews/reviews_screen.dart';
import 'about/about_screen.dart';
import 'profile/profile_screen.dart';
import '../services/checkout_state.dart';

class MainShell extends StatefulWidget {
  const MainShell({super.key});

  /// ⭐ Глобальный ключ — чтобы из корзины переключать вкладку ⭐
  static final GlobalKey<MainShellState> shellKey =
      GlobalKey<MainShellState>();

  @override
  State<MainShell> createState() => MainShellState();
}

class MainShellState extends State<MainShell> {
  String? _lastCityId;
  int _index = 2;  // старт: Меню и акции
  int _profileTabIndex = 0;  // 0 — Заказы, 1 — Мои отзывы, 2 — Профиль

  // ⭐ Ключ IndexedStack — меняем при смене города, чтобы все вкладки пересоздались ⭐
  Key _screensKey = UniqueKey();

  @override
  void initState() {
    super.initState();
    NotificationNavigation.registerHandler(_handleNotificationTarget);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _showBlockModalAfterLogin();
    });
  }

  /// Предупреждение о закрытом заведении показываем только после входа.
  Future<void> _showBlockModalAfterLogin() async {
    if (!mounted) return;
    if (!context.read<AuthState>().isAuthenticated) return;
    if (AppConfig.getCurrentCity() == null) return;

    final status = context.read<SiteStatusService>();
    var attempts = 0;
    while (status.loading && attempts < 30 && mounted) {
      await Future.delayed(const Duration(milliseconds: 100));
      attempts++;
    }
    if (!mounted) return;
    final msg = status.consumeBlockModal();
    if (msg == null || msg.isEmpty) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => AppBlockAlertDialog(message: msg),
    );
  }

  @override
  void dispose() {
    NotificationNavigation.unregisterHandler();
    super.dispose();
  }

  /// ⭐ Переход по нажатию на уведомление ⭐
  void _handleNotificationTarget(String target) {
    if (!mounted) return;
    try {
      Navigator.of(context, rootNavigator: true)
          .popUntil((route) => route.isFirst);
    } catch (_) {}
    if (target == 'cart') {
      switchToCart();
    } else if (target == 'reviews' || target == 'orders') {
      // И отзыв, и статус заказа ведут в «История и профиль» → «Заказы».
      switchToProfile(profileTab: 0);
    }
  }

  /// ⭐ Переключить на вкладку «История и профиль» → «Профиль» ⭐
  void switchToProfile({int profileTab = 2}) {
    setState(() {
      _profileTabIndex = profileTab;
      _index = 4;
    });
  }

  /// ⭐ Переключить на вкладку «Оформление заказа» ⭐
  void switchToCart() {
    setState(() => _index = 3);
    // ⭐ Перезагружаем адреса (могли добавить в профиле) ⭐
    try {
      context.read<CheckoutState>().loadAddresses();
    } catch (_) {}
  }

  /// ⭐ Переключить на вкладку «Меню и акции» ⭐
  void switchToMenu() {
    setState(() => _index = 2);
  }

  late final List<Widget> _mainScreens = [
    AboutScreen(),
    ReviewsScreen(
      onOpenProfile: () => setState(() {
        _profileTabIndex = 0;
        _index = 4;
      }),
    ),
    CatalogScreen(),
    CartScreen(),
  ];

  @override
  Widget build(BuildContext context) {
    final cart = context.watch<CartService>();
    final city = context.watch<CityService>();
    final siteStatus = context.watch<SiteStatusService>();


    // ⭐ Смена города: сбрасываем флаг, чтобы модалка снова проверилась ⭐
        // ⭐ Смена города: модалка блокировки ТОЛЬКО после закрытия CityPickerModal ⭐
    if (_lastCityId != null && _lastCityId != city.currentCityId) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          setState(() {
            _index = 2;
            // ⭐ Пересоздаём вкладки (ReviewsScreen и т.д.) под новый город ⭐
            _screensKey = UniqueKey();
          });
        }
      });
    }
    _lastCityId = city.currentCityId;

    return Scaffold(
      body: _buildBody(),
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          color: Color(0xFFE8E8E8),
          border: Border(
            top: BorderSide(color: Color(0xFFD0D0D0), width: 1),
          ),
        ),
        child: SafeArea(
          top: false,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              _NavItem(
                icon: Icons.local_shipping_outlined,
                label1: 'Возврат',
                label2: 'и доставка',
                selected: _index == 0,
                onTap: () => setState(() => _index = 0),
              ),
              _NavItem(
                icon: Icons.rate_review_outlined,
                label1: 'Отзывы',
                label2: 'и оценки',
                selected: _index == 1,
                onTap: () => setState(() => _index = 1),
              ),
              _NavItem(
                icon: Icons.restaurant_menu,
                label1: 'Меню',
                label2: 'и акции',
                selected: _index == 2,
                onTap: () => setState(() => _index = 2),
              ),
              _NavItem(
                icon: Icons.shopping_cart_outlined,
                label1: 'Корзина',
                label2: 'заказа',
                selected: _index == 3,
                onTap: switchToCart,
                badgeCount: cart.totalCount,
              ),
              _NavItem(
                icon: Icons.person_outline,
                label1: 'История',
                label2: 'и профиль',
                selected: _index == 4,
                onTap: () => setState(() {
                  _profileTabIndex = 0;
                  _index = 4;
                }),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBody() {
    if (_index == 4) {
      return ProfileScreen(
        key: ValueKey('profile_' + _profileTabIndex.toString()),
        initialTabIndex: _profileTabIndex,
      );
    }
    return IndexedStack(
      key: _screensKey,
      index: _index.clamp(0, 3),
      children: _mainScreens,
    );
  }
}

class _NavItem extends StatelessWidget {
  final IconData icon;
  final String label1;
  final String label2;
  final bool selected;
  final VoidCallback onTap;
  final int badgeCount;

  const _NavItem({
    required this.icon,
    required this.label1,
    required this.label2,
    required this.selected,
    required this.onTap,
    this.badgeCount = 0,
  });

  @override
  Widget build(BuildContext context) {
    final color = selected ? const Color(0xFFFF9800) : const Color(0xFF666666);

    return Expanded(
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Icon(icon, size: 26, color: color),
                  if (badgeCount > 0)
                    Positioned(
                      right: -8,
                      top: -4,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                        decoration: BoxDecoration(
                          color: const Color(0xFFE74C3C),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        constraints: const BoxConstraints(minWidth: 16),
                        child: Text(
                          badgeCount > 99 ? '99+' : badgeCount.toString(),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 9,
                            fontWeight: FontWeight.bold,
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 3),
              Text(
                label1,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: selected ? FontWeight.bold : FontWeight.w500,
                  color: color,
                  height: 1.0,
                ),
                textAlign: TextAlign.center,
              ),
              Text(
                label2,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: selected ? FontWeight.bold : FontWeight.w500,
                  color: color,
                  height: 1.0,
                ),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }
}