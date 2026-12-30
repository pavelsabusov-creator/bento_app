/// ⭐ Модель версии приложения с сервера ⭐
class AppVersion {
  final String version;
  final int buildNumber;
  final String apkUrl;
  final String storeUrl;
  final String minSupportedVersion;
  final String releaseNotes;
  final bool forceUpdate;

  AppVersion({
    required this.version,
    required this.buildNumber,
    required this.apkUrl,
    required this.storeUrl,
    required this.minSupportedVersion,
    required this.releaseNotes,
    required this.forceUpdate,
  });

  factory AppVersion.fromJson(Map<String, dynamic> json) => AppVersion(
        version: json['version']?.toString() ?? '0.0.0',
        buildNumber: (json['build_number'] is num)
            ? (json['build_number'] as num).toInt()
            : 0,
        apkUrl: json['apk_url']?.toString() ?? '',
        storeUrl: json['store_url']?.toString() ?? '',
        minSupportedVersion:
            json['min_supported_version']?.toString() ?? '0.0.0',
        releaseNotes: json['release_notes']?.toString() ?? '',
        forceUpdate: json['force_update'] == true,
      );

  int compareTo(String other) {
    final a = version.split('.').map((s) => int.tryParse(s) ?? 0).toList();
    final b = other.split('.').map((s) => int.tryParse(s) ?? 0).toList();
    final len = a.length > b.length ? a.length : b.length;
    while (a.length < len) a.add(0);
    while (b.length < len) b.add(0);
    for (var i = 0; i < len; i++) {
      if (a[i] < b[i]) return -1;
      if (a[i] > b[i]) return 1;
    }
    return 0;
  }
}
