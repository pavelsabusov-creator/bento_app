import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../api/api_client.dart';
import '../../services/street_service.dart';
import '../../config.dart';
import '../../services/auth_service.dart';
import '../../widgets/no_refresh.dart';
import '../../widgets/product_image.dart';
import '../../widgets/photo_viewer.dart';
import '../../services/cart_service.dart';
import '../../services/auth_state.dart';
import '../../services/snack_service.dart';
import '../../services/local_notif_service.dart';
import '../../services/order_service.dart';
import '../../services/reminder_service.dart';
import '../../services/site_status_service.dart';
import '../../services/ws_service.dart';
import 'bonus_history_screen.dart';
import 'review_form_screen.dart';
import '../cart/cart_screen.dart';
import '../main_shell.dart';
import '../../services/address_service.dart';
import '../../services/city_service.dart';
import '../../widgets/app_dialog_close.dart';

class ProfileScreen extends StatefulWidget {
  /// Индекс вкладки при открытии:
  ///   0 — Заказы
  ///   1 — Отзывы
  ///   2 — Профиль
  final int initialTabIndex;

  const ProfileScreen({super.key, this.initialTabIndex = 0});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen>
    with SingleTickerProviderStateMixin {
  Map<String, dynamic>? _client;
  List<Map<String, dynamic>> _orders = [];
  List<Map<String, dynamic>> _addresses = [];
  List<Map<String, dynamic>> _reviews = [];
  bool _loading = true;
  bool _noConnection = false;

  late TabController _tabController;
  StreamSubscription? _wsSub;
  final Map<int, String> _lastStatus = {};
  int _wsReqSeq = 0;   // ⭐ страховка от гонки (фолбэк-обновления)

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 3,
      vsync: this,
      initialIndex: widget.initialTabIndex.clamp(0, 2),
    );
    _load();
    _initWs();
  }

  void _initWs() {
    _wsSub = WsService.instance.events.listen((event) {
      if (!mounted) return;
      final table = event['table'];
      if (table == 'orders') {
        _handleOrderEvent(event);
      } else if (table == 'clients') {
        _load();
      }
    });
  }

  Future<void> _handleOrderEvent(Map<String, dynamic> event) async {
    final recordId = event['record_id'];
    final evStatus = (event['status'] ?? '').toString();
    final evDelivery = (event['delivery_type'] ?? '').toString();

    // Если статуса в событии нет (старый формат) — полное обновление
    if (recordId == null || evStatus.isEmpty) {
      await _reloadOrders();
      return;
    }

    int oid;
    try {
      oid = recordId is int ? recordId : int.parse('$recordId');
    } catch (_) {
      await _reloadOrders();
      return;
    }

    int idx = _orders.indexWhere((o) {
      final id = o['id'];
      final oid2 = id is int ? id : int.tryParse('$id') ?? 0;
      return oid2 == oid;
    });

    // Новый заказ (или ещё не загружен) — просто перечитываем список
    if (idx < 0) {
      await _reloadOrders();
      return;
    }

    final order = _orders[idx];
    final oldStatus = (order['status'] ?? '').toString();

    // ⭐ Обновляем статус в списке (пуш идёт через FCM, здесь только UI) ⭐
    if (oldStatus != evStatus) {
      final updated = Map<String, dynamic>.from(order);
      updated['status'] = evStatus;
      if (evDelivery.isNotEmpty) updated['delivery_type'] = evDelivery;
      setState(() {
        _orders[idx] = updated;
      });
    }
  }

  Future<void> _reloadOrders() async {
    final req = ++_wsReqSeq;
    try {
      final orders = await OrderService.getOrders(limit: 50);
      if (!mounted || req != _wsReqSeq) return;
      setState(() => _orders = orders);
      unawaited(ReminderService.checkReviewReminders(orders: orders));
      for (final o in orders) {
        final oid = (o['id'] is int)
            ? o['id'] as int
            : int.tryParse('${o['id']}') ?? 0;
        _lastStatus[oid] = (o['status'] ?? '').toString();
      }
    } catch (e) {
      debugPrint('WS orders reload error: $e');
    }
  }

  @override
  void dispose() {
    _wsSub?.cancel();
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      // ⭐ Проверка сети ⭐
      final hasInternet = await _checkInternet();
      if (!mounted) return;
      if (!hasInternet) {
        setState(() {
          _noConnection = true;
          _loading = false;
        });
        return;
      }
      _noConnection = false;
      setState(() {});

      final me = await AuthService.checkMe();
      final orders = await OrderService.getOrders(limit: 50);
      final addresses = await _fetchAddresses();
      final reviews = await _fetchReviews();
      if (!mounted) return;
      setState(() {
        _client = me;
        _orders = orders;
        _addresses = addresses;
        _reviews = reviews;
      });
      unawaited(ReminderService.checkReviewReminders(orders: orders));

      for (final o in orders) {
        final oid = (o['id'] is int)
            ? o['id'] as int
            : int.tryParse('${o['id']}') ?? 0;
        _lastStatus[oid] = (o['status'] ?? '').toString();
      }
    } catch (e) {
      debugPrint('Profile error: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<bool> _checkInternet() async {
    try {
      await ApiClient.get('/api/catalog/version', withAuth: false)
          .timeout(const Duration(seconds: 5));
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<List<Map<String, dynamic>>> _fetchAddresses() async {
    try {
      final city = context.read<CityService>().currentCityName;
      final list = await AddressService.instance.getForCity(city);
      return list.where((a) => a['is_default'] != 1).toList();
    } catch (_) {
      return [];
    }
  }

  Future<List<Map<String, dynamic>>> _fetchReviews() async {
    try {
      final data = await ApiClient.get('/api/reviews/my');
      if (data is Map && data['reviews'] is List) {
        return (data['reviews'] as List)
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      }
    } catch (_) {}
    return [];
  }

  Future<void> _logout() async {
    if (!mounted) return;
    context.read<CartService>().clear();
    await AddressService.instance.clear();   // ⭐ очищаем адреса ⭐
    await context.read<AuthState>().logout();
  }

  void _openBonusHistory() {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const BonusHistoryScreen()),
    );
  }

  Future<void> _repeatOrder(int orderId) async {
    final cart = context.read<CartService>();
    final hasExisting = cart.items.isNotEmpty;

    if (hasExisting) {
      final ok = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => AppAlertDialog(
          title: const Text('Повторить заказ'),
          content: const Text(
            'В корзине уже есть товары.\n\n'
                'При повторении заказа текущая корзина будет заменена '
                'на товары из этого заказа.\n\n'
                'Продолжить?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Отмена'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              style: TextButton.styleFrom(foregroundColor: Colors.red),
              child: const Text('Заменить'),
            ),
          ],
        ),
      );
      if (ok != true) return;
    }

    final res = await OrderService.repeatOrder(orderId);
    if (!mounted) return;

    if (res['status'] != 'ok') {
      SnackService.error(res['error']?.toString() ?? 'Ошибка повтора');
      return;
    }

    final products = (res['products'] as List<dynamic>? ?? [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();

    if (products.isEmpty) {
      SnackService.error('В заказе нет товаров');
      return;
    }

    await cart.clear();
    for (final p in products) {
      await cart.addFromOrderItem(p);
    }

    if (!mounted) return;
    final shell = MainShell.shellKey.currentState;
    if (shell != null) {
      shell.switchToCart();
    } else {
      Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => const CartScreen()),
      );
    }
  }

  bool _isOnlinePaidOrder(Map<String, dynamic> order) {
    final pm = (order['payment_method'] ?? '').toString().trim().toLowerCase();
    final rawPaid = order['is_paid'];
    final paid = rawPaid == true || rawPaid == 1 || rawPaid == '1' || rawPaid == 'true';
    return pm == 'online' && paid;
  }

  Future<void> _cancelOrder(Map<String, dynamic> order) async {
    if (_isOnlinePaidOrder(order)) {
      SnackService.error('Оплаченный онлайн-заказ нельзя отменить. Позвоните оператору.');
      return;
    }
    final orderId = order['id'] is int
        ? order['id'] as int
        : int.tryParse(order['id']?.toString() ?? '') ?? 0;
    final orderNumber =
        order['order_number']?.toString() ?? orderId.toString();

    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => AppAlertDialog(
        title: const Text('Отмена заказа'),
        content: Text('Точно отменить заказ №$orderNumber?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Нет'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: const Text('Да, отменить'),
          ),
        ],
      ),
    );
    if (ok != true) return;

    final res = await OrderService.cancelOrder(orderId);
    if (!mounted) return;

    if (res['status'] != 'ok') {
      SnackService.error(res['error']?.toString() ?? 'Ошибка отмены');
      return;
    }

    await _load();
  }

  Future<void> _openReviewForm(Map<String, dynamic> order) async {
    final orderId = order['id'] is int
        ? order['id'] as int
        : int.tryParse(order['id']?.toString() ?? '') ?? 0;
    final orderNumber =
        order['order_number']?.toString() ?? orderId.toString();

    final result = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => ReviewFormScreen(
          orderId: orderId,
          orderNumber: orderNumber,
        ),
      ),
    );

    if (result == true) {
      await _load();
    }
  }

  Future<void> _deleteProfile() async {
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => AppAlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Удаление профиля'),
        content: const Text(
          'ВНИМАНИЕ! Это действие необратимо.\n\n'
              'Все данные (имя, адреса, бонусы) будут удалены. '
              'Останется только номер телефона.\n\n'
              'Продолжить?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Отмена'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: const Text('Удалить'),
          ),
        ],
      ),
    );
    if (ok != true) return;

    try {
      await ApiClient.post('/api/client/profile/delete');
      await context.read<AuthState>().logout();
      if (!mounted) return;
      SnackService.error('Профиль удалён. Остался только номер телефона.');
    } catch (e) {
      if (!mounted) return;
      SnackService.error('Ошибка: $e');
    }
  }

  Future<void> _addAddress() async {
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const _AddressModal(),
    );
    if (result == null) return;

    // ⭐ Привязываем адрес к текущему городу ⭐
    final city = context.read<CityService>().currentCityName;
    if (city.isNotEmpty) {
      result['city'] = city;
    }

    try {
      await AddressService.instance.add(result);
      await _load();
    } catch (e) {
      if (!mounted) return;
      SnackService.error('Ошибка: $e');
    }
  }

  Future<void> _editAddress(Map<String, dynamic> address) async {
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _AddressModal(initial: address),
    );
    if (result == null) return;
    final id = address['id'];
    final intId = (id is int) ? id : (id is num ? id.toInt() : 0);
    if (intId == 0) return;

    // ⭐ Сохраняем город (не меняем при редактировании) ⭐
    final oldCity = address['city']?.toString() ?? '';
    if (oldCity.isNotEmpty && !result.containsKey('city')) {
      result['city'] = oldCity;
    }

    try {
      await AddressService.instance.update(intId, result);
      await _load();
    } catch (e) {
      if (!mounted) return;
      SnackService.error('Ошибка: $e');
    }
  }

  Future<void> _deleteAddress(Map<String, dynamic> address) async {
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => AppAlertDialog(
        title: const Text('Удалить адрес?'),
        content: Text('Адрес «${_addressLine(address)}» будет удалён.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Отмена'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: const Text('Удалить'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final id = address['id'];
    final intId = (id is int) ? id : (id is num ? id.toInt() : 0);
    if (intId == 0) return;
    try {
      await AddressService.instance.remove(intId);
      await _load();
    } catch (e) {
      if (!mounted) return;
      SnackService.error('Ошибка: $e');
    }
  }

  String _addressLine(Map<String, dynamic> a) {
    final parts = [
      a['street']?.toString() ?? '',
      (a['house']?.toString().isNotEmpty ?? false) ? 'д. ${a['house']}' : '',
      (a['entrance']?.toString().isNotEmpty ?? false) ? 'под. ${a['entrance']}' : '',
      (a['floor']?.toString().isNotEmpty ?? false) ? 'эт. ${a['floor']}' : '',
      (a['apartment']?.toString().isNotEmpty ?? false) ? 'кв. ${a['apartment']}' : '',
    ].where((e) => e.isNotEmpty).join(', ');
    return parts;
  }

  Future<void> _deleteReview(Map<String, dynamic> review) async {
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => AppAlertDialog(
        title: const Text('Удалить отзыв?'),
        content: const Text('Это действие нельзя отменить.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Отмена'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: const Text('Удалить'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await ApiClient.post('/api/reviews/delete', body: {
        'review_id': review['id'],
      });
      await _load();
    } catch (e) {
      if (!mounted) return;
      SnackService.error('Ошибка: $e');
    }
  }

  Future<void> _reloadClient() async {
    final me = await AuthService.checkMe();
    if (mounted && me != null) {
      setState(() => _client = me);
    }
  }

  Future<void> _editName() async {
    final c = _client;
    if (c == null) return;
    final ctrl = TextEditingController(text: c['name']?.toString() ?? '');
    final newName = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AppAlertDialog(
        title: const Text('Имя (раз в месяц)'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Ваше имя'),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Отмена')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
              child: const Text('Сохранить')),
        ],
      ),
    );
    if (newName == null || newName.isEmpty) return;
    final res = await AuthService.updateProfile(
      phone: c['phone']?.toString() ?? '',
      name: newName,
    );
    if (!mounted) return;
    if (res['status'] == 'ok') {
      await _reloadClient();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Имя обновлено'), backgroundColor: Colors.green));
      }
    } else {
      SnackService.error(res['error']?.toString() ?? 'Не удалось сохранить');
    }
  }

  Future<void> _editBirthday() async {
    final c = _client;
    if (c == null) return;
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      barrierDismissible: false,
      initialDate: _parseBirthdayDate(c['birthday']) ?? DateTime(now.year - 30, 1, 1),
      firstDate: DateTime(1900),
      lastDate: now,
    );
    if (picked == null) return;
    final iso =
        '${picked.year}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';
    final res = await AuthService.updateProfile(
      phone: c['phone']?.toString() ?? '',
      birthday: iso,
    );
    if (!mounted) return;
    if (res['status'] == 'ok') {
      await _reloadClient();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Дата рождения обновлена'),
            backgroundColor: Colors.green));
      }
    } else {
      SnackService.error(res['error']?.toString() ?? 'Не удалось сохранить');
    }
  }

  DateTime? _parseBirthdayDate(dynamic raw) {
    if (raw == null) return null;
    final s = raw.toString().trim();
    if (s.isEmpty) return null;
    final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(s);
    if (m != null) {
      return DateTime(
          int.parse(m.group(1)!), int.parse(m.group(2)!), int.parse(m.group(3)!));
    }
    final m2 = RegExp(r'^(\d{2})\.(\d{2})\.(\d{4})$').firstMatch(s);
    if (m2 != null) {
      return DateTime(int.parse(m2.group(3)!), int.parse(m2.group(2)!),
          int.parse(m2.group(1)!));
    }
    return null;
  }

  String get _nameHint {
    final c = _client;
    if (c == null) return '';
    if (c['name_can_change'] == true) {
      final n = (c['name']?.toString() ?? '').trim().toLowerCase();
      return (n.isEmpty || n == 'клиент') ? 'Укажите ваше имя' : 'Имя можно менять раз в месяц';
    }
    return 'Следующая смена имени — ${c['name_change_available_at'] ?? 'позже'}';
  }

  String get _birthdayHint {
    final c = _client;
    if (c == null) return '';
    if (c['birthday_can_change'] == true) {
      final b = (c['birthday']?.toString() ?? '').trim();
      return b.isEmpty ? 'Добавьте дату рождения' : 'Дату рождения можно менять раз в год';
    }
    return 'Следующая смена даты рождения — ${c['birthday_change_available_at'] ?? 'позже'}';
  }

  String _formatBirthday(dynamic raw) {
    if (raw == null || raw.toString().isEmpty) return '—';
    final s = raw.toString().trim();
    if (RegExp(r'^\d{2}\.\d{2}\.\d{4}$').hasMatch(s)) return s;
    final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(s);
    if (m != null) return '${m.group(3)}.${m.group(2)}.${m.group(1)}';
    return s;
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return Scaffold(
        appBar: AppBar(title: const Text('История и профиль')),
        body: const Center(
            child: CircularProgressIndicator(color: Color(0xFFFF9800))),
      );
    }

    if (_noConnection) {
      return _offlineScreen();
    }

    if (_client == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('История и профиль')),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.person_off, size: 80, color: Colors.black87),
                SizedBox(height: 16),
                Text('Вы не авторизованы',
                    style:
                    TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
                SizedBox(height: 8),
                Text('Войдите в личный кабинет, чтобы видеть заказы и бонусы',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.black87)),
              ],
            ),
          ),
        ),
      );
    }

    final current = _orders.where((o) {
      final s = (o['status'] ?? '').toString();
      return s != 'Выполнен' && s != 'Отменён' && s != 'Отменен';
    }).toList();
    final history = _orders.where((o) {
      final s = (o['status'] ?? '').toString();
      return s == 'Выполнен' || s == 'Отменён' || s == 'Отменен';
    }).toList();

    final discount = (_client!['discount'] is num)
        ? (_client!['discount'] as num).toInt()
        : 0;
    final bonus = (_client!['bonus'] is num)
        ? (_client!['bonus'] as num).toInt()
        : 0;

    return Scaffold(
      appBar: AppBar(
        title: const Text('История и профиль'),
        actions: [
          IconButton(icon: const Icon(Icons.logout), onPressed: _logout),
        ],
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: Colors.black,
          labelColor: Colors.black,
          unselectedLabelColor: Colors.black54,
          tabs: const [
            Tab(text: 'Заказы'),
            Tab(text: 'Мои отзывы'),
            Tab(text: 'Профиль'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          // ═══════════════════════════════════════════════════
          // ВКЛАДКА 1: ЗАКАЗЫ
          // ═══════════════════════════════════════════════════
          NoRefresh(
            onRefresh: _load,
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                const Text('🕒 Текущие заказы',
                    style: TextStyle(
                        fontSize: 15, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                if (current.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(16),
                    child: Center(
                        child: Text('Нет активных заказов',
                            style: TextStyle(color: Colors.black87))),
                  )
                else
                  ...current.map((o) => _orderCard(o)),
                const SizedBox(height: 20),
                const Text('📦 История заказов',
                    style: TextStyle(
                        fontSize: 15, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                if (history.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(16),
                    child: Center(
                        child: Text('История пуста',
                            style: TextStyle(color: Colors.black87))),
                  )
                else
                  ...history.map((o) => _orderCard(o)),
              ],
            ),
          ),

          // ═══════════════════════════════════════════════════
          // ВКЛАДКА 2: МОИ ОТЗЫВЫ
          // ═══════════════════════════════════════════════════
          NoRefresh(
            onRefresh: _load,
            child: _reviews.isEmpty
                ? ListView(
              children: const [
                SizedBox(height: 100),
                Icon(Icons.chat_bubble_outline,
                    size: 80, color: Colors.black87),
                SizedBox(height: 16),
                Center(
                  child: Text('У вас пока нет отзывов',
                      style: TextStyle(
                          fontSize: 16, fontWeight: FontWeight.w600)),
                ),
                SizedBox(height: 8),
                Center(
                  child: Text(
                      'Оставьте отзыв в истории заказов',
                      style:
                      TextStyle(color: Colors.black87, fontSize: 13)),
                ),
              ],
            )
                : ListView(
              padding: const EdgeInsets.all(16),
              children: _reviews.map(_reviewCard).toList(),
            ),
          ),

          // ═══════════════════════════════════════════════════
          // ВКЛАДКА 3: ПРОФИЛЬ
          // ═══════════════════════════════════════════════════
          NoRefresh(
            onRefresh: _load,
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const CircleAvatar(
                              radius: 30,
                              backgroundColor: Color(0xFFFF9800),
                              child: Icon(Icons.person,
                                  size: 36, color: Colors.white),
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Flexible(
                                        child: Text(
                                          _client!['name']?.toString() ??
                                              'Клиент',
                                          style: const TextStyle(
                                              fontSize: 18,
                                              fontWeight: FontWeight.bold),
                                        ),
                                      ),
                                      if (_client!['name_can_change'] == true)
                                        IconButton(
                                          icon: const Icon(Icons.edit,
                                              size: 18,
                                              color: Color(0xFFFF9800)),
                                          onPressed: _editName,
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Text(_client!['phone']?.toString() ?? '',
                                      style: const TextStyle(
                                          color: Colors.black87)),
                                  const SizedBox(height: 2),
                                  Text(_nameHint,
                                      style: const TextStyle(
                                          fontSize: 11, color: Colors.black54)),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        // ⭐ Если аккаунт заблокирован ⭐
                        if (_client!['is_blocked'] == 1) ...[
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFFEBEE),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: const Text(
                              '🚫 Ваш аккаунт заблокирован на сайте.\nОбратитесь в заведение.',
                              style: TextStyle(
                                  color: Color(0xFFC0392B),
                                  fontWeight: FontWeight.w600,
                                  fontSize: 14),
                            ),
                          ),
                          const SizedBox(height: 16),
                        ],
                        // ⭐ Если дата рождения не указана ⭐
                        Row(
                          children: [
                            const Icon(Icons.cake,
                                size: 18, color: Color(0xFFFF9800)),
                            const SizedBox(width: 8),
                            const Text('Дата рождения:',
                                style: TextStyle(
                                    fontSize: 13, color: Colors.black87)),
                            const SizedBox(width: 6),
                            Text(
                              _formatBirthday(_client!['birthday']),
                              style: const TextStyle(
                                  fontSize: 13, fontWeight: FontWeight.w600),
                            ),
                            const Spacer(),
                            if (_client!['birthday_can_change'] == true)
                              IconButton(
                                icon: const Icon(Icons.edit,
                                    size: 18, color: Color(0xFFFF9800)),
                                onPressed: _editBirthday,
                              ),
                          ],
                        ),
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Text(
                            _birthdayHint,
                            style: const TextStyle(
                                fontSize: 11, color: Colors.black54),
                          ),
                        ),
                        const SizedBox(height: 14),
                        // ⭐ Подсказка про историю бонусов ⭐
                        SizedBox(
                          width: double.infinity,
                          child: Text(
                            'Чтобы посмотреть историю бонусов — нажми на их количество',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                                fontSize: 12, color: Colors.black87),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: _statCard(
                                'Личные бонусы',
                                '$bonus',
                                onTap: _openBonusHistory,
                              ),
                            ),
                            if (discount > 0) ...[
                              const SizedBox(width: 8),
                              Expanded(
                                child: _statCard(
                                  'Личная скидка',
                                  '$discount%',
                                  color: const Color(0xFF27AE60),
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 14),
                        // ⭐ Предупреждение перед удалением ⭐
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Text(
                            'При удалении профиля все ваши данные удалятся за исключением номера телефона! '
                                'Создать новый профиль с данным номером телефона больше будет нельзя! '
                                'Изменить данные удаленного профиля можно только через оператора!',
                            style: const TextStyle(fontSize: 11, color: Colors.black87),
                          ),
                        ),
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            onPressed: _deleteProfile,
                            icon: const Icon(Icons.delete_forever,
                                color: Colors.red, size: 18),
                            label: const Text('Удалить профиль',
                                style: TextStyle(color: Colors.red)),
                            style: OutlinedButton.styleFrom(
                              side: const BorderSide(color: Colors.red),
                              padding:
                              const EdgeInsets.symmetric(vertical: 12),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('🏠 Адреса доставки',
                            style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.bold)),
                        const SizedBox(height: 8),
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            onPressed: _addAddress,
                            icon: const Icon(Icons.add, size: 18),
                            label: const Text('Добавить адрес'),
                            style: OutlinedButton.styleFrom(
                              side: const BorderSide(color: Color(0xFFFF9800)),
                              foregroundColor: const Color(0xFFFF9800),
                              padding: const EdgeInsets.symmetric(vertical: 12),
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        if (_addresses.isEmpty)
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 20),
                            child: Center(
                              child: Text('📭 У вас пока нет адресов',
                                  style: TextStyle(
                                      color: Colors.black87, fontSize: 13)),
                            ),
                          )
                        else
                          ..._addresses.map(_addressCard),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _addressCard(Map<String, dynamic> a) {
    final isEditable = a['is_editable'] != false;
    final isDeletable = a['is_deletable'] != false;
    final label = (a['label'] ?? '').toString();
    final line = _addressLine(a);

    // ⭐ Не рисуем пустой адрес ⭐
    if (line.trim().isEmpty) return const SizedBox.shrink();

    final card = Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF8F9FA),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.black87, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (label.isNotEmpty) ...[
            Text(label,
                style: const TextStyle(
                    fontWeight: FontWeight.bold, fontSize: 13)),
            const SizedBox(height: 4),
          ],
          Text(line,
              style: const TextStyle(fontSize: 13, color: Color(0xFF2C3E50))),
          if ((a['address_comment'] ?? '').toString().isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('💬 ${a['address_comment']}',
                  style: const TextStyle(fontSize: 12, color: Colors.black87)),
            ),
          if (isEditable || isDeletable) ...[
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (isEditable)
                  TextButton.icon(
                    onPressed: () => _editAddress(a),
                    icon: const Icon(Icons.edit, size: 16),
                    label: const Text('Изменить',
                        style: TextStyle(fontSize: 12)),
                    style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 8)),
                  ),
                if (isDeletable)
                  TextButton.icon(
                    onPressed: () => _deleteAddress(a),
                    icon: const Icon(Icons.delete, size: 16, color: Colors.red),
                    label: const Text('Удалить',
                        style: TextStyle(fontSize: 12, color: Colors.red)),
                    style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 8)),
                  ),
              ],
            ),
          ],
        ],
      ),
    );

    return card;
  }

  void _openPhoto(String currentPhoto, List<String> allPhotos) {
    final currentIndex = allPhotos.indexOf(currentPhoto);
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PhotoViewer(
          photos: allPhotos
              .map((p) => '${AppConfig.apiHost}/api/review-photo/$p')
              .toList(),
          initialIndex: currentIndex >= 0 ? currentIndex : 0,
        ),
      ),
    );
  }

  Widget _reviewCard(Map<String, dynamic> rv) {
    final status = (rv['status'] ?? 'pending').toString();
    final statusText = {
      'pending': '⏳ На модерации',
      'published': '✅ Опубликован',
      'rejected': '❌ Отклонён',
    }[status] ??
        status;
    final statusColor = {
      'pending': Colors.orange,
      'published': Colors.green,
      'rejected': Colors.red,
    }[status] ??
        Colors.black87;

    final rating = (rv['rating'] is num) ? (rv['rating'] as num).toInt() : 0;
    final stars = '★' * rating + '☆' * (5 - rating);

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Заказ №${rv['order_number'] ?? '—'}',
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 13),
                  ),
                ),
                Container(
                  padding:
                  const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: statusColor.withOpacity(0.15),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(statusText,
                      style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          color: statusColor)),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text('Дата заказа: ${_orderSnapshotDate(rv)}',
                style: const TextStyle(fontSize: 11, color: Colors.black87)),
            const SizedBox(height: 4),
            Text('Дата отзыва: ${_formatReviewDate(rv['created_at'])}',
                style: const TextStyle(fontSize: 11, color: Colors.black87)),
            const SizedBox(height: 4),
            Row(
              children: [
                Text(stars,
                    style: const TextStyle(
                        color: Color(0xFFFF9800), fontSize: 16)),
              ],
            ),
            const SizedBox(height: 8),
            Text((rv['text'] ?? '').toString(),
                style: const TextStyle(fontSize: 13, height: 1.5)),
            // ⭐ Фото отзыва ⭐
            if ((rv['photos'] is List) && (rv['photos'] as List).isNotEmpty) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: (rv['photos'] as List)
                    .whereType<String>()
                    .map((p) {
                  final url = '${AppConfig.apiHost}/api/review-photo/$p';
                  return GestureDetector(
                    onTap: () => _openPhoto(p, (rv['photos'] as List).whereType<String>().toList()),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: SizedBox(
                        width: 70,
                        height: 70,
                        child: ProductImage(
                          url: url,
                          cacheKey: p,
                          fit: BoxFit.cover,
                          memCacheWidth: 200,
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ],
            if ((rv['moderation_comment'] ?? '').toString().isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: status == 'rejected'
                        ? Colors.red.shade50
                        : Colors.green.shade50,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    status == 'rejected'
                        ? 'Причина: ${rv['moderation_comment']}'
                        : 'Ответ ресторана: ${rv['moderation_comment']}',
                    style: TextStyle(
                        fontSize: 12,
                        color: status == 'rejected'
                            ? Colors.red.shade900
                            : Colors.green.shade900),
                  ),
                ),
              ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: () => _deleteReview(rv),
                icon: const Icon(Icons.delete, size: 16, color: Colors.red),
                label: const Text('Удалить',
                    style: TextStyle(color: Colors.red, fontSize: 12)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _statCard(
      String label,
      String value, {
        VoidCallback? onTap,
        Color color = const Color(0xFFFF9800),
      }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: color.withOpacity(0.1),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: Colors.black87, width: 1),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Text(
              value,
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: color,
                height: 1.1,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 11,
                color: Colors.black87,
                height: 1.15,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Color _statusColor(String status) {
    switch (status) {
      case 'Новый':
        return Colors.red;
      case 'На кухне':
        return Colors.blue;
      case 'Готов':
      case 'Почти готов':
        return Colors.green;
      case 'В пути':
        return Colors.orange;
      case 'Самовывоз':
        return Colors.purple;
      case 'Выполнен':
        return Colors.black87;
      case 'Отменён':
      case 'Отменен':
        return Colors.black87;
      default:
        return Colors.red;
    }
  }

  Widget _orderCard(Map<String, dynamic> order) {
    final status = (order['status'] ?? 'Новый').toString();
    final displayStatus = status == 'Готов' ? 'Почти готов' : status;
    final statusColor = _statusColor(displayStatus);
    final canCancel = context.watch<SiteStatusService>().isWorkingNow;
    final products = (order['products'] as List<dynamic>? ?? [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();

    final promoRub = (order['promotion_discount_rub'] is num)
        ? (order['promotion_discount_rub'] as num).toDouble()
        : ((order['promotion_discount'] is num)
        ? (order['promotion_discount'] as num).toDouble()
        : 0.0);
    final promoName = (order['promotion_name'] ?? '').toString();
    final couponRub = (order['coupon_used_rub'] is num)
        ? (order['coupon_used_rub'] as num).toDouble()
        : ((order['coupon_used'] is num)
        ? (order['coupon_used'] as num).toDouble()
        : 0.0);
    final couponCode = (order['coupon_code'] ?? '').toString();
    final bonusRub = (order['bonus_used_rub'] is num)
        ? (order['bonus_used_rub'] as num).toDouble()
        : ((order['bonus_used'] is num)
        ? (order['bonus_used'] as num).toDouble()
        : 0.0);
    final personalRub = (order['personal_discount_rub'] is num)
        ? (order['personal_discount_rub'] as num).toDouble()
        : 0.0;
    final personalPct = (order['personal_discount_percent'] is num)
        ? (order['personal_discount_percent'] as num).toDouble()
        : 0.0;
    final additionalRub = (order['additional_discount_rub'] is num)
        ? (order['additional_discount_rub'] as num).toDouble()
        : 0.0;
    final bonusAccrued = (order['bonus_accrued'] is num)
        ? (order['bonus_accrued'] as num).toInt()
        : 0;
    final giftProductId = (order['gift_product_id'] is num)
        ? (order['gift_product_id'] as num).toInt()
        : null;

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Заказ №${order['order_number'] ?? order['id']}',
                          style: const TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 14)),
                      const SizedBox(height: 2),
                      Text(_formatDate(order['created_at']),
                          style: const TextStyle(
                              fontSize: 11, color: Colors.black87)),
                    ],
                  ),
                ),
                Container(
                  padding:
                  const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: statusColor.withOpacity(0.15),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(displayStatus,
                      style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: statusColor)),
                ),
              ],
            ),
            if ((order['city_name'] ?? '').toString().isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text('🏙 ${order['city_name']}',
                    style: const TextStyle(fontSize: 11, color: Colors.black87)),
              ),
            if ((order['address'] ?? '').toString().isNotEmpty &&
                order['delivery_type'] == 'delivery')
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text('📍 ${order['address']}',
                    style: const TextStyle(fontSize: 11, color: Colors.black87)),
              ),
            const SizedBox(height: 8),
            if (products.isNotEmpty) ...[
              const Divider(height: 1),
              const SizedBox(height: 6),
              ...products.map((p) {
                final name = (p['name'] ?? '').toString();
                final isGift = giftProductId != null &&
                    (p['id'] is num) &&
                    (p['id'] as num).toInt() == giftProductId;
                final displayName = isGift ? '🎁 $name' : name;
                final price =
                (p['price'] is num) ? (p['price'] as num).toDouble() : 0.0;
                final qty =
                (p['quantity'] is num) ? (p['quantity'] as num).toInt() : 1;
                final total = price * qty;
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(
                    children: [
                      Expanded(
                          child: Text(displayName,
                              style: const TextStyle(fontSize: 12))),
                      Text('${price.toStringAsFixed(0)} × $qty',
                          style: const TextStyle(
                              fontSize: 11, color: Colors.black87)),
                      const SizedBox(width: 8),
                      Text('${total.toStringAsFixed(0)} ₽',
                          style: const TextStyle(
                              fontSize: 12, fontWeight: FontWeight.w600)),
                    ],
                  ),
                );
              }).toList(),
            ] else
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 6),
                child: Text('Состав не указан',
                    style: TextStyle(fontSize: 11, color: Colors.black87)),
              ),
            if (promoRub > 0 ||
                couponRub > 0 ||
                bonusRub > 0 ||
                personalRub > 0 ||
                additionalRub > 0)
              Container(
                margin: const EdgeInsets.only(top: 6),
                padding:
                const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.green.shade50,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (promoRub > 0)
                      Text(
                          '🎁 Акция${promoName.isNotEmpty ? ' «$promoName»' : ''}: −${promoRub.toStringAsFixed(0)} ₽',
                          style: const TextStyle(
                              fontSize: 11, color: Colors.green)),
                    if (couponRub > 0)
                      Text('🎟 Купон${couponCode.isNotEmpty ? ' $couponCode' : ''}: −${couponRub.toStringAsFixed(0)} ₽',
                          style: const TextStyle(
                              fontSize: 11, color: Colors.green)),
                    if (bonusRub > 0)
                      Text('💰 Бонусы: −${bonusRub.toStringAsFixed(0)} ₽',
                          style: const TextStyle(
                              fontSize: 11, color: Colors.green)),
                    if (personalRub > 0)
                      Text(
                          '👤 Личная скидка${personalPct > 0 ? ' (${personalPct.toStringAsFixed(0)}%)' : ''}: −${personalRub.toStringAsFixed(0)} ₽',
                          style: const TextStyle(
                              fontSize: 11, color: Colors.green)),
                    if (additionalRub > 0)
                      Text('✏️ Ручная скидка: −${additionalRub.toStringAsFixed(0)} ₽',
                          style: const TextStyle(
                              fontSize: 11, color: Colors.green)),
                  ],
                ),
              ),
            if (bonusAccrued > 0)
              Container(
                margin: const EdgeInsets.only(top: 4),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.amber.shade50,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text('🎁 Начислено бонусов: +$bonusAccrued',
                    style: const TextStyle(
                        fontSize: 11, color: Color(0xFF856404))),
              ),
            const SizedBox(height: 8),
            Row(
              children: [
                const Text('Итого:', style: TextStyle(fontSize: 13)),
                const Spacer(),
                Text(
                  '${(order['total_amount'] is num) ? (order['total_amount'] as num).toStringAsFixed(2) : "0.00"} ₽',
                  style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                      color: Color(0xFFFF9800)),
                ),
              ],
            ),
            if (status == 'Выполнен' ||
                status == 'Отменён' ||
                status == 'Отменен') ...[
              const SizedBox(height: 8),
              const Divider(height: 1),
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton.icon(
                    onPressed: () {
                      final oid = order['id'] is int
                          ? order['id'] as int
                          : int.tryParse(
                          order['id']?.toString() ?? '') ??
                          0;
                      _repeatOrder(oid);
                    },
                    icon: const Icon(Icons.refresh, size: 16),
                    label: const Text('Повторить',
                        style: TextStyle(fontSize: 12)),
                    style: TextButton.styleFrom(
                      foregroundColor: const Color(0xFF3498DB),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                  ),
                  const SizedBox(width: 4),
                  if (order['has_review'] == true)
                    TextButton.icon(
                      onPressed: null,
                      icon: const Icon(Icons.check_circle,
                          size: 16, color: Colors.black87),
                      label: const Text('Отзыв оставлен',
                          style: TextStyle(
                              fontSize: 12, color: Colors.black87)),
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                    )
                  else
                    TextButton.icon(
                      onPressed: () => _openReviewForm(order),
                      icon: const Icon(Icons.rate_review,
                          size: 16, color: Color(0xFF27AE60)),
                      label: const Text('Оставить отзыв',
                          style: TextStyle(
                              fontSize: 12, color: Color(0xFF27AE60))),
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                    ),
                ],
              ),
            ] else if (canCancel && (status == 'Новый' || status == 'На кухне') && _isOnlinePaidOrder(order)) ...[
              const SizedBox(height: 8),
              const Divider(height: 1),
              const SizedBox(height: 6),
              const Align(
                alignment: Alignment.centerRight,
                child: Text(
                  'Оплаченный онлайн-заказ\nотменяется через оператора',
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    fontSize: 11,
                    color: Colors.black54,
                    height: 1.2,
                  ),
                ),
              ),
            ] else if (canCancel && (status == 'Новый' || status == 'На кухне')) ...[
              const SizedBox(height: 8),
              const Divider(height: 1),
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton.icon(
                    onPressed: () => _cancelOrder(order),
                    icon: const Icon(Icons.cancel, size: 16),
                    label: const Text('Отменить заказ',
                        style: TextStyle(fontSize: 12)),
                    style: TextButton.styleFrom(
                      foregroundColor: Colors.red,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  String _formatDate(dynamic raw) {
    if (raw == null) return '';
    try {
      final d = DateTime.parse(raw.toString().replaceAll(' ', 'T'));
      return '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.${d.year} '
          '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
    } catch (_) {
      return raw.toString();
    }
  }

  String _orderSnapshotDate(Map<String, dynamic> rv) {
    try {
      final snap = rv['order_snapshot'];
      final created = snap is Map ? snap['created_at'] : null;
      if (created == null) return '';
      final d = DateTime.parse(created.toString().replaceAll(' ', 'T'));
      return '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.${d.year}';
    } catch (_) {
      return '';
    }
  }

  String _formatReviewTime(dynamic raw) {
    if (raw == null) return '';
    try {
      var s = raw.toString().replaceAll(' ', 'T');
      if (!s.contains('Z') && !s.contains('+')) s += 'Z';
      final d = DateTime.parse(s).toLocal();
      return '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.${d.year} '
          '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
    } catch (_) {
      return raw.toString();
    }
  }

  String _formatReviewDate(dynamic raw) {
    if (raw == null) return '';
    try {
      var s = raw.toString().replaceAll(' ', 'T');
      if (!s.contains('Z') && !s.contains('+')) s += 'Z';
      final d = DateTime.parse(s).toLocal();
      return '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.${d.year}';
    } catch (_) {
      return '';
    }
  }

  // ⭐ Экран "Нет соединения" (как на SplashScreen) ⭐
  Widget _offlineScreen() {
    return Scaffold(
      backgroundColor: const Color(0xFFFF9800),
      body: SafeArea(
        child: FutureBuilder<Map<String, String>>(
          future: _loadCachedPhones(),
          builder: (context, snapshot) {
            final cachedPhones = snapshot.data ?? {};
            return SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.wifi_off_rounded, size: 80, color: Colors.white),
                  const SizedBox(height: 20),
                  const Text(
                    'Нет соединения с интернетом!',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: Colors.white),
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    'Проверьте соединение и повторите попытку!',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 15, color: Colors.white70, height: 1.4),
                  ),
                  const SizedBox(height: 32),
                  SizedBox(
                    width: double.infinity,
                    height: 52,
                    child: FilledButton.icon(
                      onPressed: () async {
                        setState(() => _loading = true);
                        await _load();
                      },
                      icon: const Icon(Icons.refresh_rounded, size: 20),
                      label: const Text('Повторить', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                      style: FilledButton.styleFrom(
                        backgroundColor: Colors.white,
                        foregroundColor: const Color(0xFFFF9800),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                  ),
                  if (cachedPhones.isNotEmpty) ...[
                    const SizedBox(height: 24),
                    const Text(
                      'Позвонить и сделать заказ',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 14, color: Colors.white70, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 8),
                    ...cachedPhones.entries.map((e) {
                      final tel = e.value.replaceAll(RegExp(r'[^\d+]'), '');
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: SizedBox(
                          width: double.infinity,
                          height: 52,
                          child: OutlinedButton(
                            onPressed: () async {
                              final uri = Uri.parse('tel:$tel');
                              await launchUrl(uri);
                            },
                            style: OutlinedButton.styleFrom(
                              foregroundColor: Colors.black,
                              backgroundColor: Colors.white,
                              side: const BorderSide(color: Colors.black, width: 2),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const Icon(Icons.phone_rounded, size: 20, color: Colors.black),
                                const SizedBox(width: 8),
                                Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(e.value, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold, color: Colors.black)),
                                    Text(e.key, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Colors.black)),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ],
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Future<Map<String, String>> _loadCachedPhones() async {
    final prefs = await SharedPreferences.getInstance();
    final Map<String, String> result = {};
    for (final city in APP_CITIES) {
      final p = prefs.getString('phone_${city.apiUrl}');
      if (p != null && p.isNotEmpty) {
        result[city.name] = p;
      }
    }
    return result;
  }
}

class _AddressModal extends StatefulWidget {
  final Map<String, dynamic>? initial;
  const _AddressModal({this.initial});

  @override
  State<_AddressModal> createState() => _AddressModalState();
}

class _AddressModalState extends State<_AddressModal> {
  late final TextEditingController _labelCtrl;
  late final TextEditingController _houseCtrl;
  late final TextEditingController _entranceCtrl;
  late final TextEditingController _floorCtrl;
  late final TextEditingController _apartmentCtrl;
  late final TextEditingController _commentCtrl;
  late final TextEditingController _streetCtrl;
  final _streetFocus = FocusNode();

  String? _selectedStreet;
  List<ZoneStreets> _zones = [];
  bool _loadingStreets = true;
  bool _showSuggestions = false;

  /// ⭐ Найденная зона для выбранной улицы ⭐
  ZoneStreets? _selectedZone;

  @override
  void initState() {
    super.initState();
    final i = widget.initial ?? {};
    _labelCtrl = TextEditingController(text: i['label']?.toString() ?? '');
    _houseCtrl = TextEditingController(text: i['house']?.toString() ?? '');
    _entranceCtrl =
        TextEditingController(text: i['entrance']?.toString() ?? '');
    _floorCtrl = TextEditingController(text: i['floor']?.toString() ?? '');
    _apartmentCtrl =
        TextEditingController(text: i['apartment']?.toString() ?? '');
    _commentCtrl =
        TextEditingController(text: i['address_comment']?.toString() ?? '');

    _selectedStreet = i['street']?.toString();
    _streetCtrl = TextEditingController(text: _selectedStreet ?? '');

    _streetFocus.addListener(() {
      if (!_streetFocus.hasFocus) {
        // Закрываем подсказки, когда поле теряет фокус
        if (mounted && _showSuggestions) {
          setState(() => _showSuggestions = false);
        }
      }
    });

    _streetCtrl.addListener(() {
      if (!mounted) return;
      setState(() {
        _showSuggestions = _streetFocus.hasFocus;
        if (_streetCtrl.text.trim().isEmpty) {
          _selectedStreet = null;
          _selectedZone = null;
        }
      });
    });

    _loadStreets();
  }

  Future<void> _loadStreets() async {
    try {
      final zones = await StreetService.instance.ensureLoaded();
      if (!mounted) return;
      setState(() {
        _zones = zones;
        _loadingStreets = false;
        // ⭐ Если улица уже была выбрана (редактирование) — ищем зону ⭐
        if (_selectedStreet != null && _selectedStreet!.isNotEmpty) {
          _selectedZone = StreetService.instance.findZoneForStreet(_selectedStreet!);
        }
      });
      debugPrint(
          'AddressModal: ${zones.length} зон загружено для ${AppConfig.apiHost}');
    } catch (e) {
      debugPrint('Error loading zones: $e');
      if (!mounted) return;
      setState(() => _loadingStreets = false);
    }
  }

  @override
  void dispose() {
    _labelCtrl.dispose();
    _houseCtrl.dispose();
    _entranceCtrl.dispose();
    _floorCtrl.dispose();
    _apartmentCtrl.dispose();
    _commentCtrl.dispose();
    _streetCtrl.dispose();
    _streetFocus.dispose();
    super.dispose();
  }

  void _submit() {
    if (_selectedStreet == null || _selectedStreet!.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Выберите улицу'), backgroundColor: Colors.red));
      return;
    }
    if (_houseCtrl.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Введите дом'), backgroundColor: Colors.red));
      return;
    }
    if (_apartmentCtrl.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Введите квартиру'), backgroundColor: Colors.red));
      return;
    }

    Navigator.pop(context, {
      'label': _labelCtrl.text.trim(),
      'street': _selectedStreet,
      'house': _houseCtrl.text.trim(),
      'entrance': _entranceCtrl.text.trim(),
      'floor': _floorCtrl.text.trim(),
      'apartment': _apartmentCtrl.text.trim(),
      'address_comment': _commentCtrl.text.trim(),
    });
  }

  /// ⭐ Фильтрация зон по введённому тексту ⭐
  List<ZoneStreets> get _filteredZones {
    final q = _streetCtrl.text.trim().toLowerCase();
    if (q.isEmpty) return _zones;

    final result = <ZoneStreets>[];
    for (final zone in _zones) {
      final matched = zone.streets
          .where((s) => s.name.toLowerCase().contains(q))
          .toList();
      if (matched.isNotEmpty) {
        result.add(ZoneStreets(
          zoneId: zone.zoneId,
          zoneName: zone.zoneName,
          deliveryPrice: zone.deliveryPrice,
          freeDeliveryFrom: zone.freeDeliveryFrom,
          deliveryProductId: zone.deliveryProductId,
          streets: matched,
        ));
      }
    }
    return result;
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      backgroundColor: Colors.transparent,
      elevation: 0,
      child: Container(
        constraints: BoxConstraints(
            maxWidth: 400,
            maxHeight: MediaQuery.of(context).size.height * 0.85),
        decoration: BoxDecoration(
            color: Colors.white, borderRadius: BorderRadius.circular(16)),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Заголовок
            Container(
              padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
              decoration: const BoxDecoration(color: Color(0xFFFF9800)),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.initial != null
                          ? 'Редактировать адрес'
                          : 'Добавить адрес',
                      style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: Colors.black),
                    ),
                  ),
                  IconButton(
                    padding: EdgeInsets.zero,
                    constraints:
                    const BoxConstraints(minWidth: 24, minHeight: 24),
                    icon: const Icon(Icons.close,
                        color: Colors.black, size: 20),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),

            // Поля
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(
                      controller: _labelCtrl,
                      decoration: const InputDecoration(
                          labelText: 'Название (необязательно)',
                          hintText: 'Дом, Работа',
                          border: OutlineInputBorder(),
                          isDense: true),
                    ),
                    const SizedBox(height: 12),

                    // ⭐ ПОЛЕ УЛИЦЫ С АВТОКОМПЛИТОМ ⭐
                    if (_loadingStreets)
                      const Center(
                          child: Padding(
                            padding: EdgeInsets.all(12),
                            child: CircularProgressIndicator(),
                          ))
                    else ...[
                      // ⭐ Название зоны НАД полем ⭐
                      if (_selectedZone != null) ...[
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 8),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFFF3E0),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                                color: const Color(0xFFFFCC80), width: 1),
                          ),
                          child: Text(
                            '📍 Зона: ${_selectedZone!.zoneName}',
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFFE65100),
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                      ],

                      // ⭐ Само поле ввода улицы ⭐
                      TextField(
                        controller: _streetCtrl,
                        focusNode: _streetFocus,
                        decoration: const InputDecoration(
                          labelText: 'Улица *',
                          hintText: 'Начните вводить название...',
                          border: OutlineInputBorder(),
                          isDense: true,
                          suffixIcon: Icon(Icons.search, size: 20),
                        ),
                        onTap: () {
                          setState(() => _showSuggestions = true);
                        },
                      ),

                      // ⭐ Подсказки с разделителями зон ⭐
                      if (_showSuggestions && _filteredZones.isNotEmpty)
                        Container(
                          margin: const EdgeInsets.only(top: 4),
                          constraints: const BoxConstraints(maxHeight: 250),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: Colors.black12),
                            boxShadow: const [
                              BoxShadow(
                                  color: Colors.black12,
                                  blurRadius: 8,
                                  offset: Offset(0, 2))
                            ],
                          ),
                          child: ListView.builder(
                            shrinkWrap: true,
                            padding: EdgeInsets.zero,
                            itemCount: _filteredZones.length,
                            itemBuilder: (_, zi) {
                              final zone = _filteredZones[zi];
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  // ⭐ Заголовок зоны ⭐
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 12, vertical: 8),
                                    color: const Color(0xFFFFF3E0),
                                    child: Text(
                                      '─── ${zone.zoneName.toUpperCase()} ───',
                                      style: const TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w800,
                                        color: Color(0xFFE65100),
                                        letterSpacing: 0.5,
                                      ),
                                    ),
                                  ),
                                  // ⭐ Улицы этой зоны ⭐
                                  ...zone.streets.map((s) => InkWell(
                                    onTap: () {
                                      setState(() {
                                        _selectedStreet = s.name;
                                        _streetCtrl.text = s.name;
                                        _selectedZone = zone;
                                        _showSuggestions = false;
                                      });
                                      _streetFocus.unfocus();
                                    },
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 16, vertical: 12),
                                      decoration: const BoxDecoration(
                                        border: Border(
                                          bottom: BorderSide(
                                              color: Color(0xFFF5F5F5)),
                                        ),
                                      ),
                                      child: Text(
                                        s.name,
                                        style: const TextStyle(
                                            fontSize: 14,
                                            color: Color(0xFF2C3E50)),
                                      ),
                                    ),
                                  )),
                                ],
                              );
                            },
                          ),
                        ),

                      // ⭐ Условия зоны ПОД полем ⭐
                      if (_selectedZone != null) ...[
                        const SizedBox(height: 6),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 8),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF8F9FA),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                                color: const Color(0xFFECF0F1), width: 1),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _selectedZone!.deliveryPrice > 0
                                    ? '🚚 Стоимость доставки: ${_selectedZone!.deliveryPrice.toStringAsFixed(0)} ₽'
                                    : '🚚 Доставка: бесплатно',
                                style: const TextStyle(
                                    fontSize: 12,
                                    color: Color(0xFF2C3E50),
                                    fontWeight: FontWeight.w600),
                              ),
                              if (_selectedZone!.freeDeliveryFrom > 0)
                                Padding(
                                  padding: const EdgeInsets.only(top: 2),
                                  child: Text(
                                    '🎁 Бесплатно от ${_selectedZone!.freeDeliveryFrom.toStringAsFixed(0)} ₽',
                                    style: const TextStyle(
                                        fontSize: 12,
                                        color: Color(0xFF2C3E50)),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ],
                    const SizedBox(height: 12),

                    Row(
                      children: [
                        Expanded(
                            child: TextField(
                                controller: _houseCtrl,
                                decoration: const InputDecoration(
                                    labelText: 'Дом *',
                                    border: OutlineInputBorder(),
                                    isDense: true))),
                        const SizedBox(width: 8),
                        Expanded(
                            child: TextField(
                                controller: _entranceCtrl,
                                decoration: const InputDecoration(
                                    labelText: 'Подъезд',
                                    border: OutlineInputBorder(),
                                    isDense: true))),
                      ],
                    ),
                    const SizedBox(height: 12),

                    Row(
                      children: [
                        Expanded(
                            child: TextField(
                                controller: _floorCtrl,
                                decoration: const InputDecoration(
                                    labelText: 'Этаж',
                                    border: OutlineInputBorder(),
                                    isDense: true))),
                        const SizedBox(width: 8),
                        Expanded(
                            child: TextField(
                                controller: _apartmentCtrl,
                                decoration: const InputDecoration(
                                    labelText: 'Квартира *',
                                    border: OutlineInputBorder(),
                                    isDense: true))),
                      ],
                    ),
                    const SizedBox(height: 12),

                    TextField(
                      controller: _commentCtrl,
                      decoration: const InputDecoration(
                          labelText: 'Комментарий (домофон)',
                          border: OutlineInputBorder(),
                          isDense: true),
                    ),
                    const SizedBox(height: 16),

                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: _submit,
                        style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFFFF9800),
                            padding:
                            const EdgeInsets.symmetric(vertical: 14)),
                        child: const Text('Сохранить',
                            style: TextStyle(
                                fontSize: 15, fontWeight: FontWeight.bold)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
