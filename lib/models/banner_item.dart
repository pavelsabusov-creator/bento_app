class BannerItem {
  final String id;
  final String source;
  final String name;
  final String description;
  final String imageFilename;

  BannerItem({
    required this.id,
    this.source = '',
    this.name = '',
    this.description = '',
    this.imageFilename = '',
  });

  factory BannerItem.fromJson(Map<String, dynamic> json) => BannerItem(
        id: (json['id'] ?? '').toString(),
        source: (json['source'] ?? '').toString(),
        name: (json['name'] ?? '').toString(),
        description: (json['description'] ?? '').toString(),
        imageFilename: (json['image_filename'] ?? '').toString(),
      );
}
