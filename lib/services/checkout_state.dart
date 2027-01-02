import 'dart:math';

import 'package:flutter/foundation.dart';

import '../config.dart';
import '../models/cart_item.dart';
import 'auth_service.dart';
import 'cart_service.dart';
import 'catalog_service.dart';
import 'site_status_service.dart';
import 'order_service.dart';
import 'snack_service.dart';
import 'time_service.dart';
import 'cart_calculate_service.dart';
import 'address_service.dart';
import '../models/product.dart';

/// Склонение слова «персона»: 1 персона, 2 персоны, 5 персон.
String pluralPersons(int n) {
  final a = n % 10;
  final b = n % 100;
  if (a == 1 && b != 11) return 'персона';
  if (a >= 2 && a <= 4 && (b < 12 || b > 14)) return 'персоны';
  return 'персон';
}

/// Склонение в винительном падеже (после «вы выбрали»): 1 персону, 2 персоны, 5 персон.
String pluralPersonsAccusative(int n) {
  final a = n % 10;
  final b = n % 100;
  if (a == 1 && b != 11) return 'персону';
  if (a >= 2 && a <= 4 && (b < 12 || b > 14)) return 'персоны';
  return 'персон';
}

/// Склоняет название поля выбора после числительного.
/// Например, «Комплект приборов»: 1 комплект приборов, 2 комплекта приборов,
/// 5 комплектов приборов.
String declineFieldTitle(String title, int n, {bool accusative = false}) {
  final t = title.trim();
  if (t.isEmpty) return '';
  final count = n.abs();
  final a = count % 10;
  final b = count % 100;
  final one = a == 1 && b != 11;
  final few = a >= 2 && a <= 4 && (b < 12 || b > 14);
  final lower = t.toLowerCase();
  if (lower == 'персон' || lower == 'персона' || lower == 'персоны') {
    if (one) return accusative ? 'персону' : 'персона';
    if (few) return 'персоны';
    return 'персон';
  }
  final parts = t.split(RegExp(r'\s+'));
  if (parts.length == 1) {
    return _declineFieldWord(parts.first, one, few, accusative);
  }
  // Сокращения вроде «Доп.» не склоняем — склоняем следующее слово.
  if (parts.first.endsWith('.')) {
    final secondLower = parts[1].toLowerCase();
    if (secondLower == 'персоны' ||
        secondLower == 'персона' ||
        secondLower == 'персон') {
      parts[1] = one
          ? (accusative ? 'персону' : 'персона')
          : (few ? 'персоны' : 'персон');
    } else {
      parts[1] = _declineFieldWord(parts[1], one, few, accusative);
    }
    return parts.join(' ');
  }
  parts[0] = _declineFieldWord(parts.first, one, few, accusative);
  return parts.join(' ');
}

String _declineFieldWord(
    String word, bool one, bool few, bool accusative) {
  if (word.isEmpty) return word;
  final lower = word.toLowerCase();

  // Название поля во множественном числе («Приборы», «Соусы», «Салфетки»).
  if (lower.endsWith('ы')) {
    return _declineFieldWord(
        word.substring(0, word.length - 1), one, few, accusative);
  }
  if (lower.endsWith('и')) {
    final stem = word.substring(0, word.length - 1);
    final last = stem.isEmpty ? '' : stem[stem.length - 1].toLowerCase();
    if ('гкхжчшщ'.contains(last)) {
      return _declineFieldWord('$stemа', one, few, accusative);
    }
    return _declineFieldWord('$stemь', one, few, accusative);
  }

  if (lower.endsWith('й')) {
    if (one) return word;
    final stem = word.substring(0, word.length - 1);
    return '$stem${few ? 'я' : 'ев'}';
  }
  if (lower.endsWith('ь')) {
    if (one) return word;
    final stem = word.substring(0, word.length - 1);
    return '$stem${few ? 'я' : 'ей'}';
  }
  if (lower.endsWith('а')) {
    // «Комплект» сюда не попадёт, а «Ложка/Салфетка/Пицца» — попадёт.
    if (one) {
      return accusative
          ? '${word.substring(0, word.length - 1)}у'
          : word;
    }
    final stem = word.substring(0, word.length - 1);
    if (few) {
      final prev = lower.length >= 2 ? lower[lower.length - 2] : '';
      return '$stem${'гкхжчшщ'.contains(prev) ? 'и' : 'ы'}';
    }
    if (lower.endsWith('ка')) {
      final beforeKa = word.substring(0, word.length - 2);
      final prev = beforeKa.isEmpty
          ? ''
          : beforeKa[beforeKa.length - 1].toLowerCase();
      return '$beforeKa${'жшчщ'.contains(prev) ? 'ек' : 'ок'}';
    }
    return stem;
  }
  if (lower.endsWith('я')) {
    if (one) {
      return accusative
          ? '${word.substring(0, word.length - 1)}ю'
          : word;
    }
    final stem = word.substring(0, word.length - 1);
    if (few) return '${stem}и';
    final last = stem.isEmpty ? '' : stem[stem.length - 1].toLowerCase();
    if ('аеёиоуыэюя'.contains(last)) return '${stem}й';
    return '${stem}ь';
  }
  if (lower.endsWith('о') || lower.endsWith('е') || lower.endsWith('у') ||
      lower.endsWith('ю')) {
    return word;
  }

  // Согласная на конце (мужской род): Комплект → Комплекта / Комплектов.
  if (one) return word;
  final last = lower[lower.length - 1];
  if ('жшчщ'.contains(last)) {
    return few ? '${word}а' : '${word}ей';
  }
  if (last == 'ц') {
    return few ? '${word}а' : '${word}ев';
  }
  return few ? '${word}а' : '${word}ов';
}

/// ⭐ Состояние экрана оформления заказа ⭐
class CheckoutState extends ChangeNotifier {
  // ═══════════════════════════════════════════════════════
  String deliveryType = 'delivery';
  String paymentMethod = 'online';

    // ═══════════════════════════════════════════════════════
    // ⭐ РЕЗУЛЬТАТ РАСЧЁТА VPS ⭐
    // Всё, что раньше считалось локально, теперь приходит с VPS.
    // ═══════════════════════════════════════════════════════
    double itemsTotalFromServer = 0;
    double normalTotal = 0;
    double exemptTotal = 0;
    double deliveryTotalFromServer = 0;
    double finalTotalFromServer = 0;
    double promotionDiscountFromServer = 0;
    double couponDiscountFromServer = 0;
    double bonusUsedRubFromServer = 0;
    double personalDiscountRubFromServer = 0;
    double personalDiscountPercentFromServer = 0;
    int maxBonusToApplyFromServer = 0;
    int clientBonusFromServer = 0;
    int bonusToAccrue = 0;
    bool deliveryIsFree = false;
    double leftToFreeDelivery = 0;
    double sumForFreeDelivery = 0;
    double freeDeliveryExcludedFromServer = 0;

    // Доступные акции (ответ VPS: available_promotions)
    List<Map<String, dynamic>> availablePromotions = [];
    List<Map<String, dynamic>> invalidItems = [];
    List<String> warnings = [];

    // Флаг: идёт расчёт
    bool calculating = false;
    // Флаг: во время расчёта пришёл ещё один запрос
    bool _recalcPending = false;

    // Последний «сырой» ответ VPS (если нужно)
    Map<String, dynamic>? lastCalcResult;

  // ═══════════════════════════════════════════════════════
  // АДРЕС
  // ═══════════════════════════════════════════════════════
  List<Map<String, dynamic>> addresses = [];
  int? selectedAddressId;
  Map<String, dynamic>? selectedAddress;
  bool addressesLoading = false;

  // ═══════════════════════════════════════════════════════
  // ЗОНА
  // ═══════════════════════════════════════════════════════
  int? zoneId;
  int? zoneDeliveryProductId;
  double zoneDeliveryPrice = 0;
  double zoneFreeFrom = 0;
  String? zoneName;
  bool zoneNotFound = false;
  bool zoneLoading = false;

  // ═══════════════════════════════════════════════════════
  // СЛОТЫ
  // ═══════════════════════════════════════════════════════
  Map<String, dynamic>? serverTime;
  int timeShift = 0;
  int timeShiftDelivery = 0;   // ⭐ НОВОЕ ⭐
  int deliveryLoad = 15;
  String? selectedDate;
  String? selectedTime;
  List<Map<String, dynamic>> slots = [];

  // ═══════════════════════════════════════════════════════
  // КУПОН
  // ═══════════════════════════════════════════════════════
  String? couponCode;

  // ═══════════════════════════════════════════════════════
  // БОНУСЫ
  // ═══════════════════════════════════════════════════════
  Map<String, dynamic> bonusSettings = {'system_enabled': 0};
  int clientBonus = 0;
  int bonusToApply = 0;

  // ═══════════════════════════════════════════════════════
  // АКЦИИ
  // ═══════════════════════════════════════════════════════
  int? selectedPromotionId;

  /// ⭐ Алиас: старый код использует state.promotions ⭐
  List<Map<String, dynamic>> get promotions => availablePromotions;

  // ═══════════════════════════════════════════════════════
  // ПРОЧЕЕ
  // ═══════════════════════════════════════════════════════
  String comment = '';
  int personsCount = 0;   // ⭐ по умолчанию 0 ⭐
  int? freePersons;       // ⭐ бесплатный лимит персон (из VPS) ⭐
  int? personsProductId;        // ⭐ товар-триггер «Доп. персоны» ⭐
  String personsProductName = 'Доп. персоны';
  double personsProductPrice = 0;
  bool personsProductExcludeFromFreeDelivery = false;
  int? _lastPaidPersonsQty;      // ⭐ последнее известное количество платных персон в корзине ⭐
  bool _personsSyncBusy = false; // ⭐ защита от рекурсивной синхронизации ⭐

  // ⭐ Поля выбора («Приборы и соусы для выбора») ⭐
  List<Map<String, dynamic>> choiceFields = [];
  Map<String, int> choiceFieldCounts = {};
  String defaultFieldTitle = 'Персон';
  final Set<String> _extraFieldSyncBusy = {};
  final Map<String, int> _lastPaidExtraQty = {};
  String? cashChangeFrom;
  bool cashNoChange = false;
  String clientName = 'Клиент';
  bool clientBlocked = false;

  // Статус
  bool siteClosed = false;
  String siteClosedReason = '';
  bool kassaBlocked = false;
  String kassaReason = '';

  bool initialized = false;
  bool submitting = false;
  String? _clientRequestId;
  int resetCounter = 0;  // ⭐ увеличивается в reset(), CartScreen чистит контроллеры ⭐

  // ═══════════════════════════════════════════════════════
  // ═══════════════════════════════════════════════════════
  // ⭐ СБРОС ПРИ СМЕНЕ ГОРОДА ⭐
  // Каждый город — свой хост, свои зоны, свои купоны/акции.
  // После смены надо перезагрузить адреса, зону и акции.
  // ═══════════════════════════════════════════════════════
  // ═══════════════════════════════════════════════════════
  // ⭐ ПОЛНЫЙ СБРОС ФОРМЫ (после очистки корзины / смены города / заказа) ⭐
  // Сбрасывает все поля формы. Клиентские данные (clientBonus, clientName,
  // bonusSettings, personalDiscountPercent, clientBlocked) и серверные
  // (serverTime, timeShift, deliveryLoad) НЕ трогает — они от клиента/сервера.
  // ═══════════════════════════════════════════════════════
  Future<void> reset() async {
    debugPrint('[CheckoutState] reset()');
    // Способ получения / оплата
    deliveryType = 'delivery';
    paymentMethod = 'online';
    // Адрес
    addresses = [];
    selectedAddressId = null;
    selectedAddress = null;
    addressesLoading = false;
    // Зона
    zoneId = null;
    zoneName = null;
    zoneNotFound = false;
    zoneLoading = false;
    zoneDeliveryPrice = 0;
    zoneFreeFrom = 0;
    zoneDeliveryProductId = null;
    // Слоты
    selectedDate = null;
    selectedTime = null;
    rebuildSlots();
    // Купон
    couponCode = null;
    couponDiscountFromServer = 0;
    // Бонусы
    bonusToApply = 0;
    // Акции
    availablePromotions = [];
    selectedPromotionId = null;
    promotionDiscountFromServer = 0;
    // Прочее
    comment = '';
    personsCount = 0;
    _lastPaidPersonsQty = null;
    _personsSyncBusy = false;
    choiceFields = [];
    choiceFieldCounts = {};
    defaultFieldTitle = 'Персон';
    _extraFieldSyncBusy.clear();
    _lastPaidExtraQty.clear();
    cashChangeFrom = null;
    cashNoChange = false;
    // Статус
    siteClosed = false;
    siteClosedReason = '';
    kassaBlocked = false;
    kassaReason = '';
    // Сброс серверного расчёта
    _resetServerCalc();
    // Разрешаем повторный init()
    initialized = false;
    submitting = false;
    _clientRequestId = null;
    resetCounter++;
    notifyListeners();
  }

  Future<void> resetForNewCity(String newCityName) async {
    debugPrint('[CheckoutState] resetForNewCity($newCityName)');
    await reset();
    // Зона
    zoneId = null;
    zoneName = null;
    zoneNotFound = false;
    zoneLoading = false;
    zoneDeliveryPrice = 0;
    zoneFreeFrom = 0;
    zoneDeliveryProductId = null;
    // Адреса
    addresses = [];
    selectedAddressId = null;
    selectedAddress = null;
    addressesLoading = false;
    // Купоны / акции
    couponCode = null;
    couponDiscountFromServer = 0;
    availablePromotions = [];
    selectedPromotionId = null;
    promotionDiscountFromServer = 0;
    // Город-фолбэк
    fallbackCityName = newCityName;

    // ⭐ ЖЕСТКИЙ СБРОС ВРЕМЕНИ ПРИ СМЕНЕ ГОРОДА ⭐
    selectedDate = null;
    selectedTime = null;
    slots = [];

    // Разрешаем повторный init()
    initialized = false;
    notifyListeners();
  }

  Future<void> init() async {
    if (initialized) return;

    // 1. Профиль
    try {
      final client = await AuthService.checkMe();
      if (client != null) {
        clientBonus = (client['bonus'] is int) ? client['bonus'] as int : 0;
        personalDiscountPercentFromServer =
            (client['discount'] is num) ? (client['discount'] as num).toDouble() : 0;
        clientName = (client['name']?.toString().isNotEmpty ?? false)
            ? client['name'].toString()
            : 'Клиент';
        clientBlocked = (client['is_blocked'] == 1);
      }
    } catch (_) {}

    // 2. Настройки бонусов
    bonusSettings = await OrderService.getBonusSettings();

    // 3. Статус
    final status = await OrderService.getSiteStatus();
    final isOpen = status['is_open'] != false;
    final reason = status['reason']?.toString() ?? '';
    final siteStatus = status['site_status']?.toString() ?? '';

    // ⭐ Техработы / касса упала ⭐
    final isTechWork =
        reason.toLowerCase().contains('технические') ||
        siteStatus == 'unknown' ||
        siteStatus == 'error';

    if (!isOpen && isTechWork) {
      kassaBlocked = true;
      kassaReason = reason.isNotEmpty ? reason : 'Ведутся технические работы';
    } else if (!isOpen) {
      siteClosed = true;
      siteClosedReason = reason.isNotEmpty ? reason : 'Заведение закрыто';
    }

    // 4. Серверное время
    serverTime = await OrderService.getServerTime();
    timeShift = (serverTime?['time_shift'] is num)
        ? (serverTime!['time_shift'] as num).toInt()
        : 0;
    timeShiftDelivery = (serverTime?['time_shift_delivery'] is num)
        ? (serverTime!['time_shift_delivery'] as num).toInt()
        : 0;   // ⭐ НОВОЕ ⭐
    deliveryLoad = (serverTime?['delivery_load'] is num)
        ? (serverTime!['delivery_load'] as num).toInt()
        : 15;

    rebuildSlots();

    // 5. Адреса
    await loadAddresses();

    initialized = true;
    notifyListeners();
  }

  Future<void> loadAddresses() async {
    addressesLoading = true;
    notifyListeners();
    try {
      final city = _currentCityName();
      addresses = await AddressService.instance.getForCity(city);
      if (addresses.isNotEmpty) {
        final def = addresses.firstWhere(
          (a) => a['is_default'] == 1,
          orElse: () => addresses.first,
        );
        final rawId = def['id'];
        selectedAddressId = (rawId is int)
            ? rawId
            : (rawId is num ? rawId.toInt() : null);
        selectedAddress = def;
        await _updateZone();
      } else {
        selectedAddressId = null;
        selectedAddress = null;
        zoneId = null;
        zoneName = null;
        zoneNotFound = false;
        zoneLoading = false;
        zoneDeliveryPrice = 0;
        zoneFreeFrom = 0;
        zoneDeliveryProductId = null;
      }
    } catch (_) {}
    addressesLoading = false;
    notifyListeners();
    await recalculateFromServer();
  }

  Future<void> selectAddress(int addressId) async {
    final addr = addresses.firstWhere(
      (a) => a['id'] == addressId,
      orElse: () => <String, dynamic>{},
    );
    if (addr.isEmpty) return;
    selectedAddressId = addressId;
    selectedAddress = addr;
    notifyListeners();
    await _updateZone();
    // ⭐ Пересчёт через VPS ⭐
    await recalculateFromServer();
  }

  Future<void> _updateZone() async {
    zoneId = null;
    zoneName = null;
    zoneNotFound = false;
    zoneDeliveryPrice = 0;
    zoneFreeFrom = 0;
    zoneDeliveryProductId = null;
    // ⭐ Сбрасываем старые данные доставки от прошлой зоны,
    // иначе до ответа VPS может показаться «бесплатная доставка» ⭐
    deliveryIsFree = false;
    leftToFreeDelivery = 0;
    deliveryTotalFromServer = 0;

    if (deliveryType != 'delivery' || selectedAddress == null) {
      notifyListeners();
      return;
    }
    final street = selectedAddress!['street']?.toString() ?? '';
    if (street.isEmpty) {
      notifyListeners();
      return;
    }
    zoneLoading = true;
    notifyListeners();
    final cityName = _currentCityName();
    final zone = await OrderService.findZone(cityName: cityName, street: street);
    if (zone == null) {
      zoneNotFound = true;
    } else {
      zoneId = zone['zone_id'] as int?;
      zoneName = zone['zone_name']?.toString();
      zoneDeliveryPrice = (zone['delivery_price'] is num)
          ? (zone['delivery_price'] as num).toDouble()
          : 0;
      zoneFreeFrom = (zone['free_delivery_from'] is num)
          ? (zone['free_delivery_from'] as num).toDouble()
          : 0;
      zoneDeliveryProductId = zone['delivery_product_id'] as int?;
    }
    zoneLoading = false;
    notifyListeners();
  }

  String _currentCityName() {
    // ⭐ 1. Город из самого адреса (самый точный) ⭐
    final cityFromAddr = selectedAddress?['city_name'] ?? selectedAddress?['city'];
    if (cityFromAddr != null && cityFromAddr.toString().isNotEmpty) {
      return cityFromAddr.toString();
    }
    // ⭐ 2. Текущий город приложения ⭐
    try {
      final cur = AppConfig.getCurrentCity()?.name;
      if (cur != null && cur.isNotEmpty) return cur;
    } catch (_) {}
    // ⭐ 3. Фолбэк (заполняется в resetForNewCity) ⭐
    if (_fallbackCityName.isNotEmpty) return _fallbackCityName;
    return '';
  }


  String _fallbackCityName = '';
  set fallbackCityName(String v) => _fallbackCityName = v;

  Future<void> setDeliveryType(String type) async {
    final oldType = deliveryType;
    deliveryType = type;

    // ⭐ Если тип изменился — принудительно сбрасываем время ⭐
    if (oldType != type) {
      selectedTime = null;
    }

    // ⭐ Пересчитываем слоты и ПРИНУДИТЕЛЬНО ставим первый ⭐
    slots = _generateSlots();
    if (slots.isNotEmpty) {
      selectedTime = slots.first['start']?.toString();
    } else {
      selectedTime = null;
    }

    notifyListeners();
    if (type == 'delivery') {
      await _updateZone();
    } else {
      zoneId = null;
      zoneDeliveryPrice = 0;
      zoneFreeFrom = 0;
      zoneName = null;
      deliveryIsFree = false;
      leftToFreeDelivery = 0;
      deliveryTotalFromServer = 0;
      notifyListeners();
    }
    // ⭐ Пересчёт через VPS ⭐
    await recalculateFromServer();
  }

  void setPaymentMethod(String m) {
    paymentMethod = m;
    if (m != 'cash') {
      cashChangeFrom = null;
      cashNoChange = false;
    }
    notifyListeners();
  }

  void setPersons(int v) {
    personsCount = v < 0 ? 0 : v;
    notifyListeners();
    _reconcilePersonsTrigger();
  }

  /// Сброс выбранных значений полей при опустении корзины:
  /// новый заказ снова начинается с «Персон = 0», чтобы кнопка «Оформить» требовала выбор.
  void resetChoiceFieldSelections() {
    if (personsCount == 0 &&
        choiceFieldCounts.isEmpty &&
        _lastPaidPersonsQty == null &&
        _lastPaidExtraQty.isEmpty) {
      return;
    }
    personsCount = 0;
    choiceFieldCounts = {};
    _lastPaidPersonsQty = null;
    _lastPaidExtraQty.clear();
    notifyListeners();
  }

  int _paidPersonsQtyInCart() {
    if (personsProductId == null) return 0;
    return CartService.instance.items
        .where((i) => i.id == personsProductId && !i.isGift)
        .fold<int>(0, (s, i) => s + i.quantity);
  }

  int _expectedPaidPersonsQty() {
    if (personsProductId == null || freePersons == null) return 0;
    if (personsCount <= 0) return 0;
    final extra = personsCount - freePersons!;
    return extra > 0 ? extra : 0;
  }

  Future<void> _setPaidPersonsQtyInCart(int qty) async {
    final id = personsProductId;
    if (id == null) return;
    final cart = CartService.instance;
    final existing = cart.items
        .where((i) => i.id == id && !i.isGift)
        .toList();
    final currentQty = existing.fold<int>(0, (s, i) => s + i.quantity);
    final samePrice = existing.isNotEmpty &&
        existing.length == 1 &&
        existing.first.name == personsProductName &&
        (existing.first.price - personsProductPrice).abs() < 0.001;

    if (qty <= 0 && existing.isEmpty) {
      _lastPaidPersonsQty = 0;
      return;
    }
    if (qty > 0 && currentQty == qty && samePrice) {
      _lastPaidPersonsQty = qty;
      return;
    }

    _lastPaidPersonsQty = qty;
    await cart.setPaidPersonsQuantity(
      id: id,
      name: personsProductName,
      price: personsProductPrice,
      quantity: qty,
      excludeFromFreeDelivery: personsProductExcludeFromFreeDelivery,
    );
  }

  /// ⭐ Синхронизирует товар-триггер «Доп. персоны» с платными персонами
  /// (аналог reconcilePersonsTrigger на сайте).
  Future<void> _reconcilePersonsTrigger() async {
    if (_personsSyncBusy) return;
    if (personsProductId == null || freePersons == null) return;

    _personsSyncBusy = true;
    try {
      final expected = _expectedPaidPersonsQty();
      final actual = _paidPersonsQtyInCart();
      if (actual == expected) {
        _lastPaidPersonsQty = actual;
        return;
      }
      await _setPaidPersonsQtyInCart(expected);
      await recalculateFromServer();
    } finally {
      _personsSyncBusy = false;
    }
  }

  /// ⭐ Обратная синхронизация после ответа VPS:
  /// - изменение количества «Доп. персоны» вручную в корзине меняет personsCount;
  /// - изменение free_persons (состава блюд) пересчитывает количество платных персон.
  Future<void> _syncPersonsAfterServerCalc() async {
    if (personsProductId == null || freePersons == null) return;
    if (_personsSyncBusy) return;

    final actual = _paidPersonsQtyInCart();
    final last = _lastPaidPersonsQty;

    if (last == null) {
      // Восстанавливаем сохранённых платных персон после перезапуска
      if (personsCount == 0 && actual > 0) {
        personsCount = freePersons! + actual;
        notifyListeners();
      }
      _lastPaidPersonsQty = actual;
    } else if (actual != last) {
      // Пользователь изменил количество «Доп. персоны» вручную в корзине
      personsCount = freePersons! + actual;
      if (personsCount < 0) personsCount = 0;
      _lastPaidPersonsQty = actual;
      notifyListeners();
      return;
    }

    final expected = _expectedPaidPersonsQty();
    if (actual != expected) {
      _personsSyncBusy = true;
      try {
        await _setPaidPersonsQtyInCart(expected);
        _recalcPending = true;
      } finally {
        _personsSyncBusy = false;
      }
    } else {
      _lastPaidPersonsQty = actual;
    }
  }

  /// «N персона/персоны/персон»
  String get personsLabel => '$personsCount ${pluralPersons(personsCount)}';

  /// «Бесплатно: N» (если сервер вернул бесплатный лимит)
  String get freePersonsText {
    if (freePersons == null || freePersons! <= 0) return '';
    return 'Бесплатно: $freePersons';
  }

  // ═══════════════════════════════════════════════════════
  // ⭐ ПОЛЯ ВЫБОРА ⭐
  // ═══════════════════════════════════════════════════════
  static bool _asBool(dynamic v) =>
      v == true || v == 1 || v?.toString() == '1';

  static int? _asIntOrNull(dynamic v) {
    if (v == null) return null;
    if (v is int) return v;
    if (v is num) return v.toInt();
    return int.tryParse(v.toString());
  }

  List<Map<String, dynamic>> displayChoiceFields() {
    final active = choiceFields
        .where((f) => _asBool(f['is_active'] ?? 1))
        .map((f) => Map<String, dynamic>.from(f))
        .toList();
    if (active.isNotEmpty) {
      for (final f in active) {
        if (_asBool(f['is_default']) &&
            (f['title'] == null || f['title'].toString().trim().isEmpty)) {
          f['title'] = defaultFieldTitle;
        }
      }
      return active;
    }
    final fallback = <String, dynamic>{
      'id': 'default',
      'title': defaultFieldTitle,
      'is_default': 1,
      'is_active': 1,
      'free': freePersons,
      'trigger_product_id': personsProductId,
      'trigger_product': personsProductId != null
          ? {
              'id': personsProductId,
              'name': personsProductName,
              'price': personsProductPrice,
              'exclude_from_free_delivery':
                  personsProductExcludeFromFreeDelivery,
            }
          : null,
    };
    return [fallback];
  }

  String choiceFieldKey(Map<String, dynamic> f) =>
      _asBool(f['is_default']) ? 'default' : (f['id']?.toString() ?? '');

  int choiceFieldCount(Map<String, dynamic> f) {
    if (_asBool(f['is_default'])) return personsCount;
    final k = f['id']?.toString() ?? '';
    return choiceFieldCounts[k] ?? 0;
  }

  int? choiceFieldFree(Map<String, dynamic> f) {
    final v = _asIntOrNull(f['free']);
    if (v != null) return v;
    return _asBool(f['is_default']) ? freePersons : null;
  }

  void setChoiceFieldCount(String key, int v) {
    final val = v < 0 ? 0 : v;
    final fields = displayChoiceFields();
    final f = fields.firstWhere(
      (x) => choiceFieldKey(x) == key,
      orElse: () => <String, dynamic>{},
    );
    if (f.isEmpty) return;
    if (_asBool(f['is_default'])) {
      setPersons(val);
      return;
    }
    choiceFieldCounts[key] = val;
    notifyListeners();
    _reconcileExtraFieldTrigger(key);
  }

  Future<void> _reconcileExtraFieldTrigger(String key) async {
    if (_extraFieldSyncBusy.contains(key)) return;
    final f = displayChoiceFields().firstWhere(
      (x) => choiceFieldKey(x) == key,
      orElse: () => <String, dynamic>{},
    );
    if (f.isEmpty) return;
    final tid = _asIntOrNull(f['trigger_product_id']);
    if (tid == null) return;
    final free = choiceFieldFree(f) ?? 0;
    final count = choiceFieldCount(f);
    final expected = count > free ? count - free : 0;
    final cart = CartService.instance;
    final actual = cart.items
        .where((i) => i.id == tid && !i.isGift)
        .fold<int>(0, (s, i) => s + i.quantity);
    if (actual == expected) {
      _lastPaidExtraQty[key] = actual;
      return;
    }
    _extraFieldSyncBusy.add(key);
    try {
      final tp = (f['trigger_product'] is Map)
          ? Map<String, dynamic>.from(f['trigger_product'] as Map)
          : <String, dynamic>{};
      final name =
          tp['name']?.toString() ?? ('Товар для ${f['title'] ?? ''}');
      final price =
          (tp['price'] is num) ? (tp['price'] as num).toDouble() : 0.0;
      await cart.setPaidTriggerQuantity(
        id: tid,
        name: name,
        price: price,
        quantity: expected,
        itemKeyPrefix: 'choice_${key}',
        excludeFromFreeDelivery: _asBool(tp['exclude_from_free_delivery']),
      );
      _lastPaidExtraQty[key] = expected;
      await recalculateFromServer();
    } finally {
      _extraFieldSyncBusy.remove(key);
    }
  }

  Future<void> _syncExtraFieldsAfterServerCalc() async {
    for (final f in displayChoiceFields()) {
      if (_asBool(f['is_default'])) continue;
      final key = choiceFieldKey(f);
      final tid = _asIntOrNull(f['trigger_product_id']);
      if (tid == null) continue;
      if (_extraFieldSyncBusy.contains(key)) continue;
      final free = choiceFieldFree(f) ?? 0;
      final cart = CartService.instance;
      final actual = cart.items
          .where((i) => i.id == tid && !i.isGift)
          .fold<int>(0, (s, i) => s + i.quantity);
      final last = _lastPaidExtraQty[key];
      var count = choiceFieldCounts[key] ?? 0;

      if (last == null) {
        if (count == 0 && actual > 0) {
          count = free + actual;
          choiceFieldCounts[key] = count;
          notifyListeners();
        }
        _lastPaidExtraQty[key] = actual;
      } else if (actual != last) {
        // Пользователь изменил товар-триггер вручную в корзине
        count = free + actual;
        if (count < 0) count = 0;
        choiceFieldCounts[key] = count;
        _lastPaidExtraQty[key] = actual;
        notifyListeners();
        continue;
      }

      final expected = count > free ? count - free : 0;
      if (actual != expected) {
        _extraFieldSyncBusy.add(key);
        try {
          final tp = (f['trigger_product'] is Map)
              ? Map<String, dynamic>.from(f['trigger_product'] as Map)
              : <String, dynamic>{};
          await cart.setPaidTriggerQuantity(
            id: tid,
            name: tp['name']?.toString() ?? ('Товар для ${f['title'] ?? ''}'),
            price: (tp['price'] is num) ? (tp['price'] as num).toDouble() : 0.0,
            quantity: expected,
            itemKeyPrefix: 'choice_${key}',
            excludeFromFreeDelivery: _asBool(tp['exclude_from_free_delivery']),
          );
          _lastPaidExtraQty[key] = expected;
          _recalcPending = true;
        } finally {
          _extraFieldSyncBusy.remove(key);
        }
      } else {
        _lastPaidExtraQty[key] = actual;
      }
    }
  }

  Map<String, dynamic> buildOrderFieldsPayload() {
    final result = <String, dynamic>{};
    for (final f in displayChoiceFields()) {
      final rawId = f['id'];
      final key = _asBool(f['is_default'])
          ? (rawId != null && rawId.toString() != 'default'
              ? rawId.toString()
              : 'default')
          : rawId.toString();
      result[key] = choiceFieldCount(f);
    }
    return result;
  }

  // ═══════════════════════════════════════════════════════
  void rebuildSlots() {
    // ⭐ Гарантируем, что дата установлена ДО расчёта слотов ⭐
    final now = TimeService.localNow();
    if (selectedDate == null || selectedDate!.isEmpty) {
      selectedDate =
          '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    }

    // ⭐ Пересчитываем слоты для текущей (уже выставленной) даты ⭐
    slots = _generateSlots();

    if (slots.isEmpty) {
      selectedTime = null;
    } else {
      // Проверяем, что сохранённое время всё ещё валидно для ЭТОЙ ДАТЫ
      final cur = slots.any((s) => s['start'] == selectedTime);
      if (!cur) selectedTime = slots.first['start']?.toString();
    }
  }

  // ============================================================
  // ⭐ ГЕНЕРАЦИЯ СЛОТОВ ВРЕМЕНИ (с учётом выбранной ДАТЫ) ⭐
  // ============================================================
  // ВАЖНО: если selectedDate == сегодня → первый слот считается от
  //        «сейчас + сдвиг» (max с открытием).
  //        Если selectedDate > сегодня → первый слот считается от
  //        «открытие + сдвиг» (а не от «сейчас»).
  // ============================================================
  List<Map<String, dynamic>> _generateSlots() {
    final now = TimeService.localNow();

    // ⭐ 1. Определяем, на какой день считаем ⭐
    final todayStr =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    final isToday = (selectedDate == null ||
        selectedDate!.isEmpty ||
        selectedDate == todayStr);

    // ⭐ 2. Рабочие часы НА ВЫБРАННУЮ ДАТУ ⭐
    int openMinutes = 0;
    int closeMinutes = 23 * 60;

    try {
      final wh = SiteStatusService.instance.workingHours;
      if (wh.isNotEmpty) {
        final days = [
          'sunday', 'monday', 'tuesday', 'wednesday',
          'thursday', 'friday', 'saturday'
        ];

        // День недели для ВЫБРАННОЙ даты (а не «сегодня»)
        int dayIndex;
        if (selectedDate != null && selectedDate!.isNotEmpty) {
          final parts = selectedDate!.split('-');
          if (parts.length == 3) {
            final selDate = DateTime(
              int.parse(parts[0]),
              int.parse(parts[1]),
              int.parse(parts[2]),
            );
            dayIndex = selDate.weekday % 7;
          } else {
            dayIndex = now.weekday % 7;
          }
        } else {
          dayIndex = now.weekday % 7;
        }

        final dayKey = days[dayIndex];
        final dayData = wh[dayKey];

        if (dayData is Map && dayData['active'] == true) {
          openMinutes =
              ((dayData['start_hour'] as num?)?.toInt() ?? 0) * 60 +
              ((dayData['start_minute'] as num?)?.toInt() ?? 0);
          closeMinutes =
              ((dayData['end_hour'] as num?)?.toInt() ?? 23) * 60 +
              ((dayData['end_minute'] as num?)?.toInt() ?? 59);
        } else {
          // Выходной — слотов нет
          return [];
        }
      }
    } catch (_) {}

    // ⭐ 3. Первый слот ⭐
    final nowMinutes = now.hour * 60 + now.minute;
    final int baseStart;
    if (isToday) {
      // ⭐ Сегодня: max(сейчас + сдвиг, открытие) ⭐
      final shift = (deliveryType == 'delivery') ? timeShiftDelivery : timeShift;
      baseStart = (nowMinutes + shift) > openMinutes
          ? (nowMinutes + shift)
          : openMinutes;
    } else {
      // ⭐ Другой день: открытие + 60 минут (фиксированный сдвиг) ⭐
      baseStart = openMinutes + 60;
    }
    // ⭐ Округление до 10 минут (шаг) ⭐
    final firstSlot = ((baseStart / 10).ceil()) * 10;

    // ══════════════════════════════════════════════════════
    // ⭐ САМОВЫВОЗ — сетка с шагом 10 минут ⭐
    // ══════════════════════════════════════════════════════
    if (deliveryType != 'delivery') {
      const step = 10;
      final out = <Map<String, dynamic>>[];
      var slotStart = firstSlot;
      var counter = 0;
      while (counter < 200) {
        if (slotStart > closeMinutes) break;
        final startStr = _minutesToTime(slotStart);
        out.add({'start': startStr, 'end': startStr, 'label': startStr});
        slotStart += step;
        counter++;
      }
      return out;
    }

    // ══════════════════════════════════════════════════════
    // ⭐ ДОСТАВКА — шаг 10 минут, окно deliveryLoad ⭐
    // ══════════════════════════════════════════════════════
    const step = 10;
    final window = deliveryLoad > 0 ? deliveryLoad : 15;

    final out = <Map<String, dynamic>>[];
    var slotStart = firstSlot;
    var counter = 0;
    while (counter < 200) {
      final slotEnd = slotStart + window;
      if (slotEnd > closeMinutes) break;

      final startStr = _minutesToTime(slotStart);
      final endStr = _minutesToTime(slotEnd);

      out.add({
        'start': startStr,
        'end': endStr,
        'label': '$startStr-$endStr',
      });

      slotStart += step;
      counter++;
    }
    return out;
  }

  String _minutesToTime(int m) {
    m = ((m % 1440) + 1440) % 1440;
    final h = m ~/ 60;
    final mm = m % 60;
    return '${h.toString().padLeft(2, '0')}:${mm.toString().padLeft(2, '0')}';
  }

  void selectSlot(String start) {
    selectedTime = start;
    notifyListeners();
  }

  // ============================================================
  // ⭐ ВЫБОР ДАТЫ + АВТОСБРОС ВРЕМЕНИ ⭐
  // ============================================================
  // При смене даты сбрасываем время и пересчитываем слоты:
  //   - если новое время из старой даты не входит в новый список,
  //     ставим первый доступный слот новой даты;
  //   - если для новой даты слотов нет (выходной) — selectedTime = null.
  // ============================================================
  // ============================================================
  // ⭐ ВЫБОР ДАТЫ + ПРИНУДИТЕЛЬНЫЙ СБРОС ВРЕМЕНИ ⭐
  // ============================================================
  // ВАЖНО: при смене даты ВСЕГДА ставим первый слот новой даты.
  // Не пытаемся сохранить старое время — даже если оно есть в новом
  // списке. Потому что старое время могло быть выбрано для ДРУГОГО дня,
  // и клиент не должен видеть его в поле, если оно не первое.
  // ============================================================
  void selectDate(String isoDate) {
    if (selectedDate == isoDate) return; // ничего не изменилось

    selectedDate = isoDate;

    // ⭐ Пересчитываем слоты для новой даты ⭐
    final newSlots = _generateSlots();

    if (newSlots.isEmpty) {
      // Для этой даты слотов нет (выходной / закрыто)
      slots = [];
      selectedTime = null;
    } else {
      // ⭐ ВСЕГДА берём первый слот новой даты ⭐
      slots = newSlots;
      selectedTime = newSlots.first['start']?.toString();
    }

    notifyListeners();

    // ⭐ Пересчитываем корзину — цена доставки / бесплатная доставка
    //    могут зависеть от суммы и даты (акции по датам) ⭐
    recalculateFromServer();
  }

  Future<String?> applyCoupon(String code) async {
    if (code.trim().isEmpty) return 'Введите код';

    // ⭐ Сохраняем код и пересчитываем через VPS ⭐
    couponCode = code.trim().toUpperCase();
    notifyListeners();

    await recalculateFromServer();

    // ⭐ VPS вернул coupon.applied — смотрим результат ⭐
    final calc = lastCalcResult;
    if (calc != null && calc['coupon'] is Map) {
      final c = calc['coupon'] as Map;
      if (c['applied'] == true) {
        couponDiscountFromServer = (c['discount'] is num)
            ? (c['discount'] as num).toDouble()
            : 0;
        notifyListeners();
        return null;
      } else {
        couponCode = null;
        couponDiscountFromServer = 0;
        notifyListeners();
        await recalculateFromServer();
        return c['reason']?.toString() ?? 'Купон недействителен';
      }
    }

    return null;
  }

  void removeCoupon() {
    couponCode = null;
    couponDiscountFromServer = 0;
    notifyListeners();
    recalculateFromServer();
  }

  // ═══════════════════════════════════════════════════════
  bool get bonusEnabled => bonusSettings['system_enabled'] == 1;

  int get maxBonusToApply => maxBonusToApplyFromServer;

  void setBonusToApply(int v) {
    bonusToApply = v < 0 ? 0 : v;
    notifyListeners();
    // ⭐ Пересчёт на VPS — после того как значение сохранено ⭐
    recalculateFromServer();
  }

  Future<void> selectPromotion(int? id) async {
    final cart = CartService.instance;

    if (id == null) {
      // ⭐ Снимаем выбор акции — удаляем автоматически добавленный подарок ⭐
      final giftItems = cart.items.where((i) => i.isGift).toList();
      for (final gi in giftItems) {
        await cart.removeItem(gi.itemKey, markChanged: false);
      }
      selectedPromotionId = null;
      notifyListeners();
      await recalculateFromServer();
      return;
    }

    final promo = availablePromotions.firstWhere(
      (p) => p['id'] == id && p['available'] == true,
      orElse: () => <String, dynamic>{},
    );
    if (promo.isEmpty) return;

    selectedPromotionId = id;

    // ⭐ Добавляем подарок, если это акция с подарком ⭐
    final giftId = promo['gift_product_id'];
    if (giftId != null) {
      // Убираем старый подарок другой акции, если был
      final oldGifts =
          cart.items.where((i) => i.isGift && i.id != giftId).toList();
      for (final gi in oldGifts) {
        await cart.removeItem(gi.itemKey, markChanged: false);
      }

      // Если подарка ещё нет — добавляем
      final hasGift = cart.items.any((i) => i.id == giftId && i.isGift);
      if (!hasGift) {
        // ⭐ Берём реальный товар из каталога — у него есть фото ⭐
        Product? giftProduct;
        try {
          giftProduct = CatalogService.instance.products.firstWhere(
            (p) => p.id == giftId,
          );
        } catch (_) {
          giftProduct = null;
        }

        final giftName = giftProduct?.name
            ?? promo['gift_product_name']?.toString()
            ?? 'Подарок';
        final giftPrice = giftProduct?.price
            ?? ((promo['discount_amount'] is num)
                ? (promo['discount_amount'] as num).toDouble()
                : 0.0);
        final giftPhoto = giftProduct?.firstPhoto;

        await cart.addFromOrderItem({
          'id': giftId,
          'name': giftName,
          'price': giftPrice,
          'quantity': 1,
          'is_gift': true,
          'photo': giftPhoto,   // ⭐ фото из каталога ⭐
        });
      }
    }

    notifyListeners();
    await recalculateFromServer();
  }

  String _buildPromoRemovedMessage({
    String? triggerName,
    String? promoName,
    List<String> giftNames = const [],
  }) {
    final trigger = (triggerName ?? '').trim();
    final promo = (promoName ?? '').trim();
    final first = trigger.isNotEmpty
        ? 'Вы убрали из заказа товар «$trigger»,'
        : 'Вы убрали из заказа товар,';
    final second = promo.isNotEmpty
        ? 'он применял акцию «$promo»!'
        : 'он применял акцию!';
    String third;
    if (giftNames.isNotEmpty) {
      if (giftNames.length == 1) {
        third = 'Подарок «${giftNames.first}» убран из заказа!';
      } else {
        third = 'Подарки «${giftNames.join(', ')}» убраны из заказа!';
      }
    } else {
      third = promo.isNotEmpty
          ? 'Скидка «$promo» убрана из заказа!'
          : 'Скидка убрана из заказа!';
    }
    return '$first\n$second\n$third';
  }

  Map<String, dynamic>? get selectedPromotion {
    if (selectedPromotionId == null) return null;
    try {
      return availablePromotions.firstWhere((p) => p['id'] == selectedPromotionId);
    } catch (_) {
      return null;
    }
  }

  // ═══════════════════════════════════════════════════════
  // ⭐ Суммы — из ответа VPS, НЕ считаем локально ⭐
  double get itemsTotal => itemsTotalFromServer;
  double get freeDeliveryExcludedTotal => freeDeliveryExcludedFromServer;
  double get sumBeforeBonus => normalTotal; // «товары после скидок»
  double get deliveryCost => deliveryTotalFromServer;
  double get finalTotal => finalTotalFromServer;
  double get promotionDiscount => promotionDiscountFromServer;
  double get couponAmount => couponDiscountFromServer;
  double get personalDiscountRub => personalDiscountRubFromServer;
  double get personalDiscountPercent => personalDiscountPercentFromServer;

  // Удалить: _rawItemsTotal(), _sumAfterPromo(), _sumAfterCoupon(),
  //          _sumBeforeBonus(), _sumForPromoCheck(), _updateZone() — они не нужны.

  // ═══════════════════════════════════════════════════════
  // Проверки для кнопки «Оформить»
  // ═══════════════════════════════════════════════════════
  /// Не выбрано ничего ни в одном поле (основном или доп.).
  /// Достаточно, чтобы хотя бы одно поле было больше 0.
  bool get personsInvalid {
    final fields = displayChoiceFields();
    if (fields.isEmpty) return personsCount < 1;
    return fields.every((f) => choiceFieldCount(f) < 1);
  }

  bool get noTimeAvailable => slots.isEmpty;

  // ⭐ Источник правды — SiteStatusService.currentBlockMessage ⭐
  // Приоритет: нерабочее время → касса → ручная блокировка сайта.
  String? get _blockMessage => SiteStatusService.instance.currentBlockMessage;

  bool get checkoutDisabled =>
      personsInvalid || clientBlocked || noTimeAvailable || _blockMessage != null;

  static const int _blockButtonMaxLength = 40;
  static const String _longBlockButtonText =
      '🚫 Сайт временно не работает. Позвоните в кафе';

  String get checkoutBtnText {
    final status = SiteStatusService.instance;
    final buttonMsg = status.currentButtonBlockMessage;
    if (buttonMsg != null) {
      if (!status.isWorkingNow) {
        return buttonMsg;
      }
      final normalized = buttonMsg.trim().replaceAll(RegExp(r'\s+'), ' ');
      if (normalized.length > _blockButtonMaxLength) {
        return _longBlockButtonText;
      }
      return '🚫 $normalized';
    }
    if (clientBlocked) return '🚫 Клиент заблокирован на сайте';
    if (noTimeAvailable) {
      return '❌ Нет доступного времени для заказа\n(заведение закрывается)';
    }
    if (personsInvalid) {
      return 'Чтобы сделать заказ,\nвыберите количество приборов или дополнений';
    }
    return '✓ Оформить';
  }

    // ═══════════════════════════════════════════════════════
    // ⭐ РАСЧЁТ ЧЕРЕЗ VPS ⭐
    // Всё, что раньше считалось локально, теперь считает VPS.
    // ═══════════════════════════════════════════════════════
    Future<void> recalculateFromServer() async {
      if (calculating) {
        _recalcPending = true;
        return;
      }
      calculating = true;
      notifyListeners();

      try {
        final cart = CartService.instance;
        if (cart.items.isEmpty) {
          _resetServerCalc();
          return;
        }

        final lastChangedName = cart.lastChangedProductName;
        cart.lastChangedProductName = null;

        String? clientPhone;
        try {
          final me = await AuthService.checkMe();
          if (me != null) {
            clientPhone = me['phone']?.toString();
          }
        } catch (_) {}

        final deliveryTimeStr = (selectedDate != null && selectedTime != null)
            ? '$selectedDate $selectedTime'
            : '';
        final sentZoneId = zoneId;
        final result = await CartCalculateService.calculate(
          items: cart.items,
          deliveryType: deliveryType,
          promotionId: selectedPromotionId,
          couponCode: couponCode,
          bonusUsed: bonusToApply,
          deliveryZoneId: sentZoneId,
          // ⭐ deliveryPrice и freeDeliveryFrom УБРАНЫ ⭐
          clientPhone: clientPhone,
          deliveryTime: deliveryTimeStr,
        );

        if (result == null) {
          debugPrint('recalculateFromServer: null result');
          return;
        }

        // ⭐ Если зона изменилась во время запроса — не применяем устаревший расчёт,
        // а повторяем расчёт для актуальной зоны. ⭐
        if (sentZoneId != zoneId) {
          debugPrint('recalculateFromServer: зона изменилась во время расчёта — повторим');
          _recalcPending = true;
          return;
        }

        lastCalcResult = result;

        itemsTotalFromServer = (result['items_total'] is num)
            ? (result['items_total'] as num).toDouble() : 0;
        normalTotal = (result['normal_total'] is num)
            ? (result['normal_total'] as num).toDouble() : 0;
        exemptTotal = (result['exempt_total'] is num)
            ? (result['exempt_total'] as num).toDouble() : 0;
        deliveryTotalFromServer = (result['delivery_total'] is num)
            ? (result['delivery_total'] as num).toDouble() : 0;
        freeDeliveryExcludedFromServer =
            (result['free_delivery_excluded_total'] is num)
                ? (result['free_delivery_excluded_total'] as num).toDouble()
                : 0;
        finalTotalFromServer = (result['final_total'] is num)
            ? (result['final_total'] as num).toDouble() : 0;
        bonusToAccrue = (result['bonus_to_accrue'] is num)
            ? (result['bonus_to_accrue'] as num).toInt() : 0;
        freePersons = (result['free_persons'] is num)
            ? (result['free_persons'] as num).toInt() : null;
        personsProductId = (result['persons_product_id'] is num)
            ? (result['persons_product_id'] as num).toInt() : null;
        final pp = result['persons_product'];
        if (pp is Map) {
          personsProductName = pp['name']?.toString() ?? 'Доп. персоны';
          personsProductPrice =
              (pp['price'] is num) ? (pp['price'] as num).toDouble() : 0;
          final ppExcl = pp['exclude_from_free_delivery'];
          personsProductExcludeFromFreeDelivery = ppExcl == true ||
              ppExcl == 1 ||
              ppExcl?.toString() == '1';
        }

        // ⭐ Поля выбора ⭐
        defaultFieldTitle =
            result['default_field_title']?.toString() ?? 'Персон';
        final cfRaw = result['choice_fields'];
        if (cfRaw is List) {
          choiceFields = cfRaw
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
        }

        final b = result['breakdown'];
        if (b is Map) {
          promotionDiscountFromServer = (b['promotion'] is num)
              ? -(b['promotion'] as num).toDouble() : 0;
          couponDiscountFromServer = (b['coupon'] is num)
              ? -(b['coupon'] as num).toDouble() : 0;
          bonusUsedRubFromServer = (b['bonus'] is num)
              ? -(b['bonus'] as num).toDouble() : 0;
          personalDiscountRubFromServer = (b['personal'] is num)
              ? -(b['personal'] as num).toDouble() : 0;
        }

        final pd = result['personal_discount'];
        if (pd is Map) {
          personalDiscountPercentFromServer = (pd['percent'] is num)
              ? (pd['percent'] as num).toDouble() : 0;
        }

        final bonus = result['bonus'];
        if (bonus is Map) {
          maxBonusToApplyFromServer = (bonus['max_available'] is num)
              ? (bonus['max_available'] as num).toInt() : 0;
          clientBonusFromServer = (bonus['client_balance'] is num)
              ? (bonus['client_balance'] as num).toInt() : 0;
        }

        final promos = result['available_promotions'];
        if (promos is List) {
          availablePromotions = promos
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();

          if (selectedPromotionId != null) {
            final oldId = selectedPromotionId;
            final found = availablePromotions.firstWhere(
              (p) => p['id'] == oldId && p['available'] == true,
              orElse: () => <String, dynamic>{},
            );
            if (found.isEmpty) {
              debugPrint('recalculateFromServer: акция стала недоступна');
              final oldPromo = availablePromotions.firstWhere(
                (p) => p['id'] == oldId,
                orElse: () => <String, dynamic>{},
              );
              String? promoName = oldPromo['name']?.toString();
              final pInfo = result['promotion'];
              if ((promoName == null || promoName.trim().isEmpty) && pInfo is Map) {
                promoName = pInfo['name']?.toString();
              }

              final giftItems = cart.items.where((i) => i.isGift).toList();
              final giftNames = <String>[];
              for (final gi in giftItems) {
                final n = gi.name.trim();
                if (n.isNotEmpty && !giftNames.contains(n)) giftNames.add(n);
              }
              if (giftItems.isNotEmpty) {
                for (final gi in giftItems) {
                  await cart.removeItem(gi.itemKey, markChanged: false);
                }
                _recalcPending = true;
              }
              final hadCartChange = lastChangedName != null && lastChangedName.trim().isNotEmpty;
              if (giftItems.isNotEmpty || hadCartChange) {
                SnackService.warning(_buildPromoRemovedMessage(
                  triggerName: lastChangedName,
                  promoName: promoName,
                  giftNames: giftNames,
                ));
              }
              selectedPromotionId = null;
              promotionDiscountFromServer = 0;
            }
          }
        }

        // ⭐ Если акция не выбрана, но в корзине остался автоматический подарок — очищаем его ⭐
        if (selectedPromotionId == null && cart.items.any((i) => i.isGift)) {
          final giftItems = cart.items.where((i) => i.isGift).toList();
          final giftNames = <String>[];
          for (final gi in giftItems) {
            final n = gi.name.trim();
            if (n.isNotEmpty && !giftNames.contains(n)) giftNames.add(n);
          }
          for (final gi in giftItems) {
            await cart.removeItem(gi.itemKey, markChanged: false);
          }
          _recalcPending = true;
          SnackService.warning(_buildPromoRemovedMessage(
            triggerName: lastChangedName,
            promoName: null,
            giftNames: giftNames,
          ));
        }

        // ⭐ Бесплатная доставка: по акции free_delivery_* ИЛИ по порогу зоны ⭐
        bool promoFreeDelivery = false;
        if (selectedPromotionId != null) {
          final selPromo = availablePromotions.firstWhere(
            (p) => p['id'] == selectedPromotionId && p['available'] == true,
            orElse: () => <String, dynamic>{},
          );
          promoFreeDelivery =
              (selPromo['promo_type']?.toString() ?? '').startsWith('free_delivery');
        }
        sumForFreeDelivery = (finalTotalFromServer - deliveryTotalFromServer - freeDeliveryExcludedFromServer)
            .clamp(0, double.infinity);
        if (deliveryType == 'delivery' &&
            (promoFreeDelivery ||
                (deliveryTotalFromServer == 0 &&
                    zoneFreeFrom > 0 &&
                    sumForFreeDelivery >= zoneFreeFrom))) {
          deliveryIsFree = true;
          leftToFreeDelivery = 0;
        } else {
          deliveryIsFree = false;
          leftToFreeDelivery = zoneFreeFrom > 0
              ? (zoneFreeFrom - sumForFreeDelivery).clamp(0, double.infinity)
              : 0;
        }

        await _syncPersonsAfterServerCalc();
        await _syncExtraFieldsAfterServerCalc();

        final w = result['warnings'];
        warnings = (w is List) ? w.map((e) => e.toString()).toList() : [];

        final inv = result['invalid_items'];
        invalidItems = (inv is List)
            ? inv.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
            : [];
      } catch (e) {
        debugPrint('recalculateFromServer error: $e');
      } finally {
        calculating = false;
        notifyListeners();
        if (_recalcPending) {
          _recalcPending = false;
          Future.delayed(const Duration(milliseconds: 100), () {
            recalculateFromServer();
          });
        }
      }
    }

    void _resetServerCalc() {
      itemsTotalFromServer = 0;
      normalTotal = 0;
      exemptTotal = 0;
      deliveryTotalFromServer = 0;
      finalTotalFromServer = 0;
      promotionDiscountFromServer = 0;
      couponDiscountFromServer = 0;
      bonusUsedRubFromServer = 0;
      personalDiscountRubFromServer = 0;
      personalDiscountPercentFromServer = 0;
      maxBonusToApplyFromServer = 0;
      clientBonusFromServer = 0;
      bonusToAccrue = 0;
      deliveryIsFree = false;
      leftToFreeDelivery = 0;
      sumForFreeDelivery = 0;
      freeDeliveryExcludedFromServer = 0;
      availablePromotions = [];
      invalidItems = [];
      warnings = [];
      lastCalcResult = null;
      _lastPaidPersonsQty = null;
      _personsSyncBusy = false;
      choiceFields = [];
      choiceFieldCounts = {};
      _extraFieldSyncBusy.clear();
      _lastPaidExtraQty.clear();
    }

    int? _findGiftIdForPromo(int? promoId) {
      if (promoId == null) return null;
      try {
        final p = availablePromotions.firstWhere((p) => p['id'] == promoId);
        final gid = p['gift_product_id'];
        return gid is int ? gid : null;
      } catch (_) {
        return null;
      }
    }

  Future<Map<String, dynamic>> submit() async {
    if (submitting) return {'status': 'error', 'error': 'Отправка уже идёт'};
    submitting = true;
    notifyListeners();

    try {
      final cart = CartService.instance;
      if (cart.items.isEmpty) {
        submitting = false;
        notifyListeners();
        return {'status': 'error', 'error': 'Корзина пуста'};
      }

      try {
        await SiteStatusService.instance.load();
      } catch (_) {}
      final blockMsg = SiteStatusService.instance.currentNotificationMessage;
      if (blockMsg != null) {
        submitting = false;
        notifyListeners();
        return {'status': 'error', 'error': blockMsg};
      }

      if (personsInvalid) {
        submitting = false;
        notifyListeners();
        return {
          'status': 'error',
          'error': 'Выберите количество приборов или дополнений',
        };
      }

      if (noTimeAvailable) {
        submitting = false;
        notifyListeners();
        return {'status': 'error', 'error': 'Нет доступного времени'};
      }

      final validation = await OrderService.validate(
        items: cart.items,
        deliveryType: deliveryType,
      );
      if (validation['valid'] != true) {
        submitting = false;
        notifyListeners();
        return {
          'status': 'invalid_items',
          'invalid': validation['invalid'] ?? [],
        };
      }

      if (deliveryType == 'delivery' && selectedAddress == null) {
        submitting = false;
        notifyListeners();
        return {'status': 'error', 'error': 'Выберите адрес доставки'};
      }

      // ⭐ ВСЕГДА перерезолвим зону перед отправкой ⭐
      if (deliveryType == 'delivery') {
        await _updateZone();
        if (zoneId == null) {
          submitting = false;
          notifyListeners();
          return {'status': 'error', 'error': 'Не удалось определить зону доставки. Проверьте адрес.'};
        }
      }

      if (selectedDate == null || selectedTime == null) {
        submitting = false;
        notifyListeners();
        return {'status': 'error', 'error': 'Выберите дату и время'};
      }

      final deliveryTime = '$selectedDate $selectedTime';

      final addr = selectedAddress ?? {};
      final street = addr['street']?.toString() ?? '';
      final house = addr['house']?.toString() ?? '';
      final apartment = addr['apartment']?.toString() ?? '';
      final entrance = addr['entrance']?.toString() ?? '';
      final floor = addr['floor']?.toString() ?? '';
      final addressComment = addr['address_comment']?.toString() ?? '';

      final address = [
        street.isNotEmpty ? 'ул. $street' : '',
        house.isNotEmpty ? 'д. $house' : '',
        entrance.isNotEmpty ? 'под. $entrance' : '',
        floor.isNotEmpty ? 'эт. $floor' : '',
        apartment.isNotEmpty ? 'кв. $apartment' : '',
      ].where((e) => e.isNotEmpty).join(', ');

      final promo = selectedPromotion;

      _clientRequestId ??= 'req_${DateTime.now().microsecondsSinceEpoch}_${Random().nextInt(0xFFFFF).toRadixString(16)}';

      final res = await OrderService.createOrder(
        items: cart.items,
        clientName: clientName,
        deliveryType: deliveryType,
        deliveryTime: deliveryTime,
        address: address,
        addressComment: addressComment,
        street: street,
        house: house,
        apartment: apartment,
        entrance: entrance,
        floor: floor,
        paymentMethod: paymentMethod,
        cashChangeFrom: paymentMethod == 'cash' ? cashChangeFrom : null,
        comment: comment,
        personsCount: personsCount,
        orderFields: buildOrderFieldsPayload(),
        deliveryZoneId: zoneId,
        // ⭐ Доставку в заказ добавляет сервер (VPS), не приложение ⭐
        couponCode: couponCode,
        bonusUsed: bonusToApply.toDouble(),
        promotionId: selectedPromotionId,
        giftProductId: promo?['gift_product_id'] as int?,
        clientRequestId: _clientRequestId,
      );

      if (res['status'] == 'ok') {
        _clientRequestId = null;
        await cart.clear();
        await reset();
        await init();
      }

      submitting = false;
      notifyListeners();
      return res;
    } catch (e) {
      submitting = false;
      notifyListeners();
      return {'status': 'error', 'error': e.toString()};
    }
  }
}
