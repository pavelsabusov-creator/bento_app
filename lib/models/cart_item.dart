import 'product.dart';

class CartItem {
  final int id;
  final String name;
  final String baseName;
  final double basePrice;
  final double price;
  int quantity;
  final String itemKey; // id + отсортированные modIds
  final List<Modifier> modifiers;
  final String? photo;

  /// ⭐ true, если это товар-подарок по акции (не идёт в сумму) ⭐
  final bool isGift;

  /// ⭐ ID акции, по которой добавлен подарок ⭐
  final int? giftProductId;

  /// ⭐ Товар не участвует в расчёте бесплатной доставки ⭐
  final bool excludeFromFreeDelivery;

  CartItem({
    required this.id,
    required this.name,
    this.baseName = '',
    this.basePrice = 0,
    required this.price,
    this.quantity = 1,
    required this.itemKey,
    this.modifiers = const [],
    this.photo,
    this.isGift = false,
    this.giftProductId,
    this.excludeFromFreeDelivery = false,
  });

  String get displayName => name;

  double get total => price * quantity;

  /// ⭐ Сумма без учёта подарков ⭐
  double get paidTotal => isGift ? 0 : price * quantity;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'baseName': baseName,
        'basePrice': basePrice,
        'price': price,
        'quantity': quantity,
        'itemKey': itemKey,
        'modifiers': modifiers.map((m) => m.toJson()).toList(),
        'photo': photo,
        'isGift': isGift,
        'giftProductId': giftProductId,
        'excludeFromFreeDelivery': excludeFromFreeDelivery,
      };

  factory CartItem.fromJson(Map<String, dynamic> json) => CartItem(
        id: json['id'] as int,
        name: (json['name'] ?? '').toString(),
        baseName: (json['baseName'] ?? '').toString(),
        basePrice: (json['basePrice'] ?? 0).toDouble(),
        price: (json['price'] ?? 0).toDouble(),
        quantity: (json['quantity'] ?? 1) as int,
        itemKey: (json['itemKey'] ?? json['id'].toString()).toString(),
        modifiers: (json['modifiers'] as List<dynamic>? ?? [])
            .map((e) => Modifier.fromJson(e as Map<String, dynamic>))
            .toList(),
        photo: json['photo'] as String?,
        isGift: json['isGift'] == true,
        giftProductId: json['giftProductId'] is int
            ? json['giftProductId'] as int
            : null,
        excludeFromFreeDelivery: json['excludeFromFreeDelivery'] == true,
      );
}