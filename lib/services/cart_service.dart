import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/cart_item.dart';
import '../models/product.dart';

import 'reminder_service.dart';

class CartService extends ChangeNotifier {
  static final CartService instance = CartService._();
  CartService._();

  static const String _prefsKey = 'cart_items';

  List<CartItem> items = [];
  bool loaded = false;

  /// Последний товар, который пользователь изменил/убрал в корзине (для текста уведомления об акции).
  String? lastChangedProductName;

  Future<void> load() async {
    if (loaded) return;
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefsKey);
    if (raw != null && raw.isNotEmpty) {
      try {
        final list = jsonDecode(raw) as List<dynamic>;
        items = list
            .map((e) => CartItem.fromJson(e as Map<String, dynamic>))
            .toList();
      } catch (e) {
        debugPrint('CartService load error: $e');
        items = [];
      }
    }
    loaded = true;
    notifyListeners();
    // ⭐ Напоминалка о корзине при старте приложения
    ReminderService.onCartChanged(isEmpty: items.isEmpty);
  }

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _prefsKey,
      jsonEncode(items.map((e) => e.toJson()).toList()),
    );
    notifyListeners();
    // ⭐ Напоминалка о корзине при любом изменении
    ReminderService.onCartChanged(isEmpty: items.isEmpty);
  }

  int get totalCount => items.fold(0, (s, i) => s + i.quantity);
  double get totalPrice => items.fold(0.0, (s, i) => s + i.total);

  /// Добавить простой товар (без модификаторов)
  Future<void> addSimple(Product product) async {
    final key = product.id.toString();
    final existing = items.indexWhere((i) => i.itemKey == key);
    if (existing != -1) {
      items[existing].quantity++;
    } else {
      items.add(CartItem(
        id: product.id,
        name: product.name,
        baseName: product.name,
        basePrice: product.price,
        price: product.price,
        itemKey: key,
        photo: product.firstPhoto,
        excludeFromFreeDelivery: product.excludeFromFreeDelivery,
      ));
    }
    await _save();
  }

  /// Добавить с модификаторами
  Future<void> addWithModifiers(
      Product product,
      List<Modifier> selectedModifiers,
      ) async {
    final modIds = selectedModifiers.map((m) => m.id).toList()..sort();
    final key = '${product.id}_${modIds.join("_")}';

    final modsSum = selectedModifiers.fold(0.0, (s, m) => s + m.price);
    final totalPrice = product.price + modsSum;

    final modNames = selectedModifiers.map((m) => m.name).join(', ');
    final displayName = selectedModifiers.isEmpty
        ? product.name
        : '${product.name} ($modNames)';

    final existing = items.indexWhere((i) => i.itemKey == key);
    if (existing != -1) {
      items[existing].quantity++;
    } else {
      items.add(CartItem(
        id: product.id,
        name: displayName,
        baseName: product.name,
        basePrice: product.price,
        price: totalPrice,
        itemKey: key,
        modifiers: selectedModifiers,
        photo: product.firstPhoto,
        excludeFromFreeDelivery: product.excludeFromFreeDelivery,
      ));
    }
    await _save();
  }

  /// Добавить подарок (isGift: true)
  Future<void> addGift({
    required int id,
    required String name,
    required double price,
    String? photo,
  }) async {
    final existing = items.indexWhere((i) => i.id == id && i.isGift);
    if (existing != -1) {
      items[existing].quantity++;
    } else {
      items.add(CartItem(
        id: id,
        name: name,
        baseName: name,
        basePrice: price,
        price: price,
        quantity: 1,
        itemKey: 'gift_${id}',
        photo: photo,
        isGift: true,
      ));
    }
    await _save();
  }

  Future<void> changeQuantity(String itemKey, int delta) async {
    final idx = items.indexWhere((i) => i.itemKey == itemKey);
    if (idx == -1) return;
    lastChangedProductName = items[idx].name;

    final newQty = (items[idx].quantity) + delta;
    if (newQty <= 0) {
      items.removeAt(idx);
    } else {
      items[idx].quantity = newQty;
    }

    await _save();
    notifyListeners();
  }

  Future<void> removeItem(String itemKey, {bool markChanged = true}) async {
    if (markChanged) {
      final idx = items.indexWhere((i) => i.itemKey == itemKey);
      if (idx != -1) lastChangedProductName = items[idx].name;
    }
    items.removeWhere((i) => i.itemKey == itemKey);
    await _save();
  }

  /// Устанавливает точное количество платных «Доп. персоны» в корзине.
  Future<void> setPaidPersonsQuantity({
    required int id,
    required String name,
    required double price,
    required int quantity,
    bool excludeFromFreeDelivery = false,
  }) async {
    final existing = items.where((i) => i.id == id && !i.isGift).toList();
    if (quantity <= 0) {
      if (existing.isEmpty) return;
      items.removeWhere((i) => i.id == id && !i.isGift);
    } else if (existing.isEmpty) {
      items.add(CartItem(
        id: id,
        name: name,
        baseName: name,
        basePrice: price,
        price: price,
        quantity: quantity,
        itemKey: 'persons_${id}',
        excludeFromFreeDelivery: excludeFromFreeDelivery,
      ));
    } else {
      final keep = existing.first;
      final needReplace = keep.name != name ||
          (keep.price - price).abs() > 0.001 ||
          keep.excludeFromFreeDelivery != excludeFromFreeDelivery;
      if (needReplace) {
        items.removeWhere((i) => i.id == id && !i.isGift);
        items.add(CartItem(
          id: id,
          name: name,
          baseName: name,
          basePrice: price,
          price: price,
          quantity: quantity,
          itemKey: keep.itemKey,
          photo: keep.photo,
          excludeFromFreeDelivery: excludeFromFreeDelivery,
        ));
      } else {
        keep.quantity = quantity;
        for (var i = 1; i < existing.length; i++) {
          items.remove(existing[i]);
        }
      }
    }
    await _save();
  }

  /// Устанавливает точное количество товара-триггера для произвольного поля выбора.
  Future<void> setPaidTriggerQuantity({
    required int id,
    required String name,
    required double price,
    required int quantity,
    required String itemKeyPrefix,
    bool excludeFromFreeDelivery = false,
  }) async {
    final existing = items.where((i) => i.id == id && !i.isGift).toList();
    if (quantity <= 0) {
      if (existing.isEmpty) return;
      items.removeWhere((i) => i.id == id && !i.isGift);
    } else if (existing.isEmpty) {
      items.add(CartItem(
        id: id,
        name: name,
        baseName: name,
        basePrice: price,
        price: price,
        quantity: quantity,
        itemKey: '${itemKeyPrefix}_${id}',
        excludeFromFreeDelivery: excludeFromFreeDelivery,
      ));
    } else {
      final keep = existing.first;
      final needReplace = keep.name != name ||
          (keep.price - price).abs() > 0.001 ||
          keep.excludeFromFreeDelivery != excludeFromFreeDelivery;
      if (needReplace) {
        items.removeWhere((i) => i.id == id && !i.isGift);
        items.add(CartItem(
          id: id,
          name: name,
          baseName: name,
          basePrice: price,
          price: price,
          quantity: quantity,
          itemKey: keep.itemKey,
          photo: keep.photo,
          excludeFromFreeDelivery: excludeFromFreeDelivery,
        ));
      } else {
        keep.quantity = quantity;
        for (var i = 1; i < existing.length; i++) {
          items.remove(existing[i]);
        }
      }
    }
    await _save();
  }

  /// ⭐ Добавляет товар из ответа /api/client/repeat_order ⭐
  /// (или из акции-подарка, если is_gift = true)
  Future<void> addFromOrderItem(Map<String, dynamic> p) async {
    final rawId = p['id'];
    final id = (rawId is int)
        ? rawId
        : int.tryParse(rawId?.toString() ?? '') ?? 0;
    final name = p['name']?.toString() ?? '';
    final price =
    (p['price'] is num) ? (p['price'] as num).toDouble() : 0.0;
    final qty = (p['quantity'] is num) ? (p['quantity'] as num).toInt() : 1;
    final photo = p['photo']?.toString();
    final isGift = p['is_gift'] == true;   // ⭐ подарок ⭐

    final itemKey = isGift
        ? 'gift_${id}_${DateTime.now().microsecondsSinceEpoch}'
        : '${id}_repeat_${DateTime.now().microsecondsSinceEpoch}_${items.length}';

    items.add(CartItem(
      id: id,
      name: name,
      baseName: name,
      basePrice: price,
      price: price,
      quantity: qty,
      itemKey: itemKey,
      photo: photo,
      isGift: isGift,
    ));
    await _save();
  }

  /// ⭐ Полная очистка корзины ⭐
  Future<void> clear() async {
    items.clear();
    await _save();
  }

  /// ⭐ Сколько штук товара (по id) в корзине ⭐
  int quantityForProduct(int productId) {
    return items
        .where((i) => i.id == productId)
        .fold(0, (s, i) => s + i.quantity);
  }
}
