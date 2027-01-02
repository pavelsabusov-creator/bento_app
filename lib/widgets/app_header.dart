import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../services/image_cache_manager.dart';

import '../config.dart';
import '../services/city_service.dart';
import '../services/site_status_service.dart';
import 'delivery_bar.dart';

class AppHeader extends StatelessWidget {
  final VoidCallback onCityTap;

  const AppHeader({
    super.key,
    required this.onCityTap,
  });

  @override
  Widget build(BuildContext context) {
    final city = context.watch<CityService>();
    final status = context.watch<SiteStatusService>();
    final phone = status.phone.trim();

    final cityName = city.currentCityName.isNotEmpty
        ? city.currentCityName
        : 'Выберите город';

    // ⭐ Филиалы: переключатель города активен только если есть >1 филиала ⭐
    final hasBranches = city.cities.length > 1;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          decoration: const BoxDecoration(
            color: Colors.white,
            border: Border(
              bottom: BorderSide(color: Color(0xFFFF9800), width: 2),
            ),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: SafeArea(
            bottom: false,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                // ⭐ Лого ⭐
                if (status.logoFilename.isNotEmpty) ...[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: CachedNetworkImage(
                      imageUrl:
                          '${AppConfig.apiHost}/static/images/${status.logoFilename}',
                      cacheManager: ImageCacheManager.instance,
                      memCacheWidth: 120,
                      fadeInDuration: Duration.zero,
                      fadeOutDuration: Duration.zero,
                      width: 40,
                      height: 40,
                      fit: BoxFit.contain,
                      errorWidget: (_, __, ___) => const SizedBox(width: 40),
                    ),
                  ),
                  const SizedBox(width: 10),
                ],

                // ⭐ Город + время (слева, время по центру города) ⭐
                Expanded(
                  child: InkWell(
                    onTap: hasBranches ? onCityTap : null,
                    borderRadius: BorderRadius.circular(8),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 4, vertical: 4),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: IntrinsicWidth(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              // Город + стрелка (стрелка только если есть выбор)
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    Icons.location_city,
                                    size: 16,
                                    color: Color(0xFFFF9800),
                                  ),
                                  const SizedBox(width: 5),
                                  Text(
                                    cityName,
                                    style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.bold,
                                      color: Color(0xFF2C3E50),
                                    ),
                                  ),
                                  if (hasBranches) ...[
                                    const SizedBox(width: 4),
                                    const Icon(
                                      Icons.keyboard_arrow_down,
                                      size: 20,
                                      color: Color(0xFFFF9800),
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 3),
                              // ⭐ Время работы под названием города ⭐
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.access_time,
                                    size: 12,
                                    color: status.isWorkingNow
                                        ? const Color(0xFF2C3E50)
                                        : const Color(0xFFE74C3C),
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    status.todayWorkingHours.isNotEmpty
                                        ? status.todayWorkingHours
                                        : 'Загрузка...',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: status.isWorkingNow
                                          ? const Color(0xFF2C3E50)
                                          : const Color(0xFFE74C3C),
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ],
                              ),
                              // ⭐ Несколько филиалов — ниже «Сменить город» (3 строки) ⭐
                              if (hasBranches) ...[
                                const SizedBox(height: 2),
                                const Text(
                                  'Сменить город',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: Color(0xFFFF9800),
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),

                // ⭐ Трубка «Позвонить» ⭐
                if (phone.isNotEmpty)
                  Material(
                    color: const Color(0xFFFF9800),
                    borderRadius: BorderRadius.circular(10),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () async {
                        final tel = phone.replaceAll(RegExp(r'[^\d+]'), '');
                        final uri = Uri.parse('tel:$tel');
                        if (await canLaunchUrl(uri)) {
                          await launchUrl(uri);
                        }
                      },
                      child: const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.phone, color: Colors.white, size: 16),
                            SizedBox(width: 5),
                            Text(
                              'Позвонить',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const DeliveryBar(),
      ],
    );
  }
}