class AppCategory {
  final int id;
  final String name;
  final int? parentId;
  final int sortOrder;
  final int productsCount;
  final int totalProductsCount;
  final List<AppCategory> children;

  AppCategory({
    required this.id,
    required this.name,
    this.parentId,
    this.sortOrder = 0,
    this.productsCount = 0,
    this.totalProductsCount = 0,
    this.children = const [],
  });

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

  factory AppCategory.fromJson(Map<String, dynamic> json) {
    return AppCategory(
      id: _toInt(json['id']),
      name: (json['name'] ?? '').toString(),
      parentId: _toIntOrNull(json['parent_id']),
      sortOrder: _toInt(json['sort_order']),
      productsCount: _toInt(json['products_count']),
      totalProductsCount: _toInt(json['total_products_count']),
      children: (json['children'] as List<dynamic>? ?? [])
          .map((e) => AppCategory.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }

  List<int> getAllIds() {
    final ids = <int>[id];
    for (final c in children) {
      ids.addAll(c.getAllIds());
    }
    return ids;
  }
}