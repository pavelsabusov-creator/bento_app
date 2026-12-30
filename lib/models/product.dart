class Modifier {
  final int id;
  final String name;
  final String description;
  final double price;
  final int weight;
  final String unit;

  Modifier({
    required this.id,
    required this.name,
    this.description = '',
    this.price = 0,
    this.weight = 0,
    this.unit = '',
  });

  static int _toInt(dynamic v, [int def = 0]) {
    if (v == null) return def;
    if (v is int) return v;
    if (v is double) return v.toInt();
    if (v is String) return int.tryParse(v) ?? def;
    return def;
  }

  static double _toDouble(dynamic v, [double def = 0]) {
    if (v == null) return def;
    if (v is double) return v;
    if (v is int) return v.toDouble();
    if (v is String) return double.tryParse(v) ?? def;
    return def;
  }

  factory Modifier.fromJson(Map<String, dynamic> json) => Modifier(
        id: _toInt(json['id']),
        name: (json['name'] ?? '').toString(),
        description: (json['description'] ?? '').toString(),
        price: _toDouble(json['price']),
        weight: _toInt(json['weight']),
        unit: (json['unit'] ?? '').toString(),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'price': price,
      };
}

class ModifierGroup {
  final int id;
  final String name;
  final int minSelect;
  final int maxSelect;
  final List<Modifier> modifiers;

  ModifierGroup({
    required this.id,
    required this.name,
    this.minSelect = 0,
    this.maxSelect = 0,
    this.modifiers = const [],
  });

  static int _toInt(dynamic v, [int def = 0]) {
    if (v == null) return def;
    if (v is int) return v;
    if (v is double) return v.toInt();
    if (v is String) return int.tryParse(v) ?? def;
    return def;
  }

  factory ModifierGroup.fromJson(Map<String, dynamic> json) => ModifierGroup(
        id: _toInt(json['id']),
        name: (json['name'] ?? '').toString(),
        minSelect: _toInt(json['min_select']),
        maxSelect: _toInt(json['max_select']),
        modifiers: (json['modifiers'] as List<dynamic>? ?? [])
            .map((e) => Modifier.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}

class ProductLabel {
  final int id;
  final String name;
  final String color;

  ProductLabel({
    required this.id,
    required this.name,
    this.color = '#339af0',
  });

  static int _toInt(dynamic v, [int def = 0]) {
    if (v == null) return def;
    if (v is int) return v;
    if (v is double) return v.toInt();
    if (v is String) return int.tryParse(v) ?? def;
    return def;
  }

  factory ProductLabel.fromJson(Map<String, dynamic> json) => ProductLabel(
        id: _toInt(json['id']),
        name: (json['name'] ?? '').toString(),
        color: (json['color'] ?? '#339af0').toString(),
      );
}

class Product {
  final int id;
  final int? categoryId;
  final String name;
  final double price;
  final String description;
  final int weight;
  final String unit;
  final List<String> photos;
  final List<ModifierGroup> modifierGroups;
  final List<Modifier> modifiers;
  final List<ProductLabel> labels;
  final bool excludeFromFreeDelivery;

  Product({
    required this.id,
    this.categoryId,
    required this.name,
    required this.price,
    this.description = '',
    this.weight = 0,
    this.unit = '',
    this.photos = const [],
    this.modifierGroups = const [],
    this.modifiers = const [],
    this.labels = const [],
    this.excludeFromFreeDelivery = false,
  });

  static bool _toBool(dynamic v) {
    if (v == null) return false;
    if (v is bool) return v;
    if (v is num) return v != 0;
    if (v is String) {
      final s = v.trim().toLowerCase();
      return s == '1' || s == 'true';
    }
    return false;
  }

  String get displayName => excludeFromFreeDelivery
      ? '$name (не участвует в расчёте до бесплатной доставки)'
      : name;

  static int _toInt(dynamic v, [int def = 0]) {
    if (v == null) return def;
    if (v is int) return v;
    if (v is double) return v.toInt();
    if (v is String) return int.tryParse(v) ?? def;
    return def;
  }

  static int? _toIntOrNull(dynamic v) {
    if (v == null) return null;
    if (v is int) return v;
    if (v is double) return v.toInt();
    if (v is String) return int.tryParse(v);
    return null;
  }

  static double _toDouble(dynamic v, [double def = 0]) {
    if (v == null) return def;
    if (v is double) return v;
    if (v is int) return v.toDouble();
    if (v is String) return double.tryParse(v) ?? def;
    return def;
  }

  factory Product.fromJson(Map<String, dynamic> json) => Product(
        id: _toInt(json['id']),
        categoryId: _toIntOrNull(json['category_id']),
        name: (json['name'] ?? '').toString(),
        price: _toDouble(json['price']),
        description: (json['description'] ?? '').toString(),
        weight: _toInt(json['weight']),
        unit: (json['unit'] ?? '').toString(),
        photos: (json['photos'] as List<dynamic>? ?? [])
            .map((e) => e.toString())
            .toList(),
        modifierGroups: (json['modifier_groups'] as List<dynamic>? ?? [])
            .map((e) => ModifierGroup.fromJson(e as Map<String, dynamic>))
            .toList(),
        modifiers: (json['modifiers'] as List<dynamic>? ?? [])
            .map((e) => Modifier.fromJson(e as Map<String, dynamic>))
            .toList(),
        labels: (json['labels'] as List<dynamic>? ?? [])
            .map((e) => ProductLabel.fromJson(e as Map<String, dynamic>))
            .toList(),
        excludeFromFreeDelivery: _toBool(json['exclude_from_free_delivery']),
      );

  bool get hasModifiers => modifiers.isNotEmpty;
  String? get firstPhoto => photos.isNotEmpty ? photos.first : null;
}