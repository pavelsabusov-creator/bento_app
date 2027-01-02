import '../api/api_client.dart';
import '../models/cart_item.dart';

class OrderService {
  // ============================================================
  // ⭐ ВАЛИДАЦИЯ КОРЗИНЫ ⭐
  // ============================================================
  static Future<Map<String, dynamic>> validate({
    required List<CartItem> items,
    required String deliveryType,
  }) async {
    final body = {
      'items': items.map((i) => {
        'id': i.id,
        'name': i.name,
        'price': i.price,
        'quantity': i.quantity,
        'modifierId': null,
        'modifiers': i.modifiers
            .map((m) => {'id': m.id, 'name': m.name, 'price': m.price})
            .toList(),
      }).toList(),
      'delivery_type': deliveryType,
    };
    final data = await ApiClient.post('/api/cart/validate', body: body);
    return Map<String, dynamic>.from(data);
  }

  // ============================================================
  // ⭐ АДРЕСА КЛИЕНТА ⭐
  // ============================================================
  static Future<List<Map<String, dynamic>>> getAddresses() async {
    final data = await ApiClient.get('/api/client/addresses');
    if (data is Map && data['addresses'] is List) {
      return (data['addresses'] as List)
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }
    return [];
  }

  // ============================================================
  // ⭐ ЗАКАЗЫ КЛИЕНТА ⭐
  // ============================================================
  static Future<List<Map<String, dynamic>>> getOrders({int limit = 20}) async {
    try {
      final data = await ApiClient.get(
        '/api/client/orders',
        query: {'limit': '$limit'},
      );
      if (data is Map && data['orders'] is List) {
        return (data['orders'] as List)
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      }
      return [];
    } catch (_) {
      return [];
    }
  }

  // ============================================================
  // ⭐ ПОВТОРИТЬ ЗАКАЗ ⭐
  // ============================================================
  static Future<Map<String, dynamic>> repeatOrder(int orderId) async {
    try {
      final data = await ApiClient.post(
        '/api/client/repeat_order',
        body: {'order_id': orderId},
      );
      return Map<String, dynamic>.from(data);
    } catch (e) {
      return {'status': 'error', 'error': e.toString()};
    }
  }
  // ============================================================
  // ⭐ ОТМЕНА ЗАКАЗА КЛИЕНТОМ ⭐
  // ============================================================
  static Future<Map<String, dynamic>> cancelOrder(int orderId) async {
    try {
      final data = await ApiClient.post(
        '/api/client/order/cancel',
        body: {'order_id': orderId},
      );
      return Map<String, dynamic>.from(data);
    } catch (e) {
      return {'status': 'error', 'error': e.toString()};
    }
  }
  // ============================================================
  // ⭐ ИСТОРИЯ БОНУСОВ ⭐
  // ============================================================
  static Future<Map<String, dynamic>> getBonusHistory({int limit = 50}) async {
    try {
      final data = await ApiClient.get(
        '/api/client/bonus_history',
        query: {'limit': '$limit'},
      );
      return Map<String, dynamic>.from(data as Map);
    } catch (e) {
      return {'bonus_balance': 0, 'history': [], 'error': e.toString()};
    }
  }

  // ============================================================
  // ⭐ ПОИСК ЗОНЫ ДОСТАВКИ ПО УЛИЦЕ ⭐
  // ============================================================
  static Future<Map<String, dynamic>?> findZone({
    required String cityName,
    required String street,
  }) async {
    try {
      final data = await ApiClient.post(
        '/api/delivery/zone',
        body: {'city_name': cityName, 'street': street},
      );
      final map = Map<String, dynamic>.from(data);
      if (map['not_found'] == true) return null;
      if (map['zone_id'] == null) return null;
      return map;
    } catch (_) {
      return null;
    }
  }

  // ============================================================
  // ⭐ СЕРВЕРНОЕ ВРЕМЯ ⭐
  // ============================================================
  static Future<Map<String, dynamic>> getServerTime() async {
    try {
      final data = await ApiClient.get('/api/server_time', withAuth: false);
      return Map<String, dynamic>.from(data);
    } catch (_) {
      final now = DateTime.now();
      return {
        'server_datetime':
            '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')} '
                '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}',
        'time_shift': 0,
        'delivery_load': 15,
        'tz_offset_minutes': 0,
      };
    }
  }

  // ============================================================
  // ⭐ СТАТУС ОНЛАЙН-ПЛАТЕЖА ⭐
  // ============================================================
  static Future<Map<String, dynamic>> getPaymentStatus(String paymentId) async {
    final data = await ApiClient.get(
      '/api/client/payment/status',
      query: {'payment_id': paymentId},
    );
    return Map<String, dynamic>.from(data as Map);
  }

  // ============================================================
  // ⭐ КУПОН ⭐
  // ============================================================
  static Future<Map<String, dynamic>> checkCoupon({
    required String code,
    required double orderAmount,
  }) async {
    try {
      final data = await ApiClient.post(
        '/api/coupons/check',
        body: {'code': code.toUpperCase(), 'order_amount': orderAmount},
      );
      return Map<String, dynamic>.from(data);
    } catch (e) {
      return {'valid': false, 'error': e.toString()};
    }
  }

  // ============================================================
  // ⭐ АКЦИИ ⭐
  // ============================================================
  static Future<List<Map<String, dynamic>>> checkPromotions({
    required List<CartItem> items,
    required String? clientPhone,
    required String deliveryType,
    required double totalSum,
  }) async {
    try {
      final data = await ApiClient.post(
        '/api/promotions/check',
        body: {
          'items': items
              .where((i) => !i.isGift)
              .map((i) => {'id': i.id, 'quantity': i.quantity})
              .toList(),
          'client_phone': clientPhone ?? '',
          'delivery_type': deliveryType,
          'total_sum': totalSum,
        },
      );
      if (data is Map && data['promotions'] is List) {
        return (data['promotions'] as List)
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      }
      return [];
    } catch (_) {
      return [];
    }
  }

  // ============================================================
  // ⭐ АКТИВНЫЕ АКЦИИ (список для показа) ⭐
  // ============================================================
  static Future<List<Map<String, dynamic>>> fetchActivePromotions() async {
    try {
      final data = await ApiClient.get('/api/promotions/active', withAuth: false);
      if (data is List) {
        return data
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      }
      return [];
    } catch (_) {
      return [];
    }
  }

  // ============================================================
  // ⭐ АКТИВНЫЕ КУПОНЫ (список для показа) ⭐
  // ============================================================
  static Future<List<Map<String, dynamic>>> fetchActiveCoupons() async {
    try {
      final data = await ApiClient.get('/api/coupons', withAuth: false);
      if (data is List) {
        return data
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      }
      return [];
    } catch (_) {
      return [];
    }
  }

  // ============================================================
  // ⭐ НАСТРОЙКИ БОНУСОВ ⭐
  // ============================================================
  static Future<Map<String, dynamic>> getBonusSettings() async {
    try {
      final data = await ApiClient.get('/api/bonus/settings', withAuth: false);
      return Map<String, dynamic>.from(data);
    } catch (_) {
      return {'system_enabled': 0};
    }
  }

  // ============================================================
  // ⭐ СТАТУС ЗАВЕДЕНИЯ ⭐
  // ============================================================
  static Future<Map<String, dynamic>> getSiteStatus() async {
    try {
      final data = await ApiClient.get('/api/status', withAuth: false);
      return Map<String, dynamic>.from(data);
    } catch (_) {
      return {'is_open': true, 'reason': ''};
    }
  }

  // ============================================================
  // ⭐ СОЗДАНИЕ ЗАКАЗА ⭐
  // ============================================================
  static Future<Map<String, dynamic>> createOrder({
    required List<CartItem> items,
    required String clientName,
    required String deliveryType,
    required String deliveryTime,
    required String address,
    required String addressComment,
    required String street,
    required String house,
    required String apartment,
    required String entrance,
    required String floor,
    required String paymentMethod,
    required String? cashChangeFrom,
    required String comment,
    required int personsCount,
    Map<String, dynamic>? orderFields,
    int? deliveryZoneId,
    int? deliveryProductId,
    double deliveryPrice = 0,
    double freeDeliveryFrom = 0,
    String? couponCode,
    double bonusUsed = 0,
    int? promotionId,
    int? giftProductId,
    String? clientRequestId,
  }) async {
    final itemsJson = items.map((i) {
      final map = <String, dynamic>{
        'id': i.id,
        'name': i.name,
        'price': i.price,
        'quantity': i.quantity,
        'modifiers': i.modifiers
            .map((m) => {'id': m.id, 'name': m.name, 'price': m.price})
            .toList(),
      };
      if (i.isGift) map['is_gift'] = true;
      return map;
    }).toList();

    // ⭐ Суммы НЕ передаём — VPS пересчитает сам ⭐
    final data = await ApiClient.post('/api/client/order/create', body: {
      'items': itemsJson,
      'client_name': clientName,
      'delivery_type': deliveryType,
      'delivery_time': deliveryTime,
      'address': address,
      'address_comment': addressComment,
      'street': street,
      'house': house,
      'apartment': apartment,
      'entrance': entrance,
      'floor': floor,
      'delivery_zone_id': deliveryZoneId,
      'delivery_product_id': deliveryProductId,
      'delivery_price': deliveryPrice,
      'free_delivery_from': freeDeliveryFrom,
      'payment_method': paymentMethod,
      'cash_change_from': cashChangeFrom,
      'comment': comment,
      'coupon_code': couponCode,
      'bonus_used': bonusUsed,
      'promotion_id': promotionId,
      'gift_product_id': giftProductId,
      'persons_count': personsCount,
      'order_fields': orderFields ?? <String, dynamic>{},
      'client_request_id': clientRequestId,
    });

    return Map<String, dynamic>.from(data);
  }
}