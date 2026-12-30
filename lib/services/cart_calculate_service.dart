import 'package:flutter/foundation.dart';

import '../api/api_client.dart';
import '../config.dart';
import '../models/cart_item.dart';
import 'city_service.dart';

/// ⭐ Сервис расчёта корзины через VPS ⭐
///
/// Приложение НЕ считает само — всё считает VPS.
/// Здесь только отправка запроса и парсинг ответа.
class CartCalculateService {
  static Future<Map<String, dynamic>?> calculate({
    required List<CartItem> items,
    required String deliveryType,
    int? promotionId,
    String? couponCode,
    int bonusUsed = 0,
    int? deliveryZoneId,
    String? clientPhone,
    String? deliveryTime,
    // ⭐ delivery_price и free_delivery_from УДАЛЕНЫ — VPS их не читает ⭐
  }) async {
    if (items.isEmpty) return null;

    final payloadItems = items.map((i) => {
      'id': i.id,
      'name': i.name,
      'price': i.price,
      'quantity': i.quantity,
      'modifiers': i.modifiers
          .map((m) => {'id': m.id, 'name': m.name, 'price': m.price})
          .toList(),
    }).toList();

    final body = <String, dynamic>{
      'items': payloadItems,
      'delivery_type': deliveryType,
      'bonus_used': bonusUsed,
      'client_phone': clientPhone ?? '',
      // ⭐ delivery_price / free_delivery_from НЕ передаём ⭐
    };

    if (promotionId != null) body['promotion_id'] = promotionId;
    if (couponCode != null && couponCode.isNotEmpty) body['coupon_code'] = couponCode;
    if (deliveryZoneId != null) body['delivery_zone_id'] = deliveryZoneId;
    if (deliveryTime != null && deliveryTime.isNotEmpty) body['delivery_time'] = deliveryTime;

    try {
      final data = await ApiClient.post('/api/cart/calculate', body: body);
      if (data is Map && data['status'] == 'ok') {
        return Map<String, dynamic>.from(data);
      }
      debugPrint('CartCalculateService: bad response: $data');
      return null;
    } catch (e) {
      debugPrint('CartCalculateService error: $e');
      return null;
    }
  }
}