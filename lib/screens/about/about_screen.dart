import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../services/site_status_service.dart';
import '../web_view_screen.dart';

// ⭐ бэнто.рф = xn--90aydp7c.xn--p1ai (punycode) ⭐
const String _privacyUrl = 'https://xn--90aydp7c.xn--p1ai/privacy';
const String _termsUrl = 'https://xn--90aydp7c.xn--p1ai/terms';

class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final status = context.watch<SiteStatusService>();

    final addr = status.address;
    final city = (addr['city'] ?? '').toString();
    final street = (addr['street'] ?? '').toString();
    final house = (addr['house'] ?? '').toString();
    final fullAddress = [street, house.isNotEmpty ? 'д. $house' : '']
        .where((s) => s.isNotEmpty)
        .join(', ');

    final vk = (status.socialLinks['vk'] ?? '').toString();
    final minPrice = status.minDeliveryPrice;
    final minFree = status.minFreeFrom;

    return Scaffold(
      appBar: AppBar(title: const Text('Возврат и доставка')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // ⭐ Заголовок (без иконки вилки с ложкой) ⭐
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    Text(
                      status.siteName.isNotEmpty ? status.siteName : 'Bento',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          fontSize: 22, fontWeight: FontWeight.bold),
                    ),
                    if (status.organizationName.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        status.organizationName,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                            fontSize: 14, fontWeight: FontWeight.w600),
                      ),
                    ],
                    if (status.inn.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        'ИНН ${status.inn}',
                        textAlign: TextAlign.center,
                        style:
                            const TextStyle(fontSize: 13, color: Colors.grey),
                      ),
                    ],
                    const SizedBox(height: 8),
                    if (city.isNotEmpty || fullAddress.isNotEmpty)
                      Text(
                        '🏙 ${[city, fullAddress].where((s) => s.isNotEmpty).join(', ')}',
                        textAlign: TextAlign.center,
                        style:
                        const TextStyle(fontSize: 14, color: Colors.grey),
                      ),
                    if (status.phone.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          GestureDetector(
                            onTap: () async {
                              final tel = status.phone
                                  .replaceAll(RegExp(r'[^\d+]'), '');
                              final uri = Uri.parse('tel:$tel');
                              if (await canLaunchUrl(uri)) await launchUrl(uri);
                            },
                            child: Text(
                              '📞 ${status.phone}',
                              style: const TextStyle(
                                fontSize: 15,
                                color: Color(0xFFFF9800),
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          if (city.isNotEmpty || fullAddress.isNotEmpty) ...[
                            const SizedBox(width: 12),
                            GestureDetector(
                              onTap: () async {
                                await _openMap(city, fullAddress);
                              },
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: const [
                                  Icon(Icons.map,
                                      size: 16, color: Color(0xFF3498DB)),
                                  SizedBox(width: 4),
                                  Text(
                                    'Построить маршрут',
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: Color(0xFF3498DB),
                                      fontWeight: FontWeight.bold,
                                      decoration: TextDecoration.underline,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                    if (vk.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      GestureDetector(
                        onTap: () async {
                          final uri = Uri.parse(vk);
                          if (await canLaunchUrl(uri)) {
                            await launchUrl(uri,
                                mode: LaunchMode.externalApplication);
                          }
                        },
                        child: const Text(
                          '🔵 Наша группа в ВК',
                          style: TextStyle(
                            fontSize: 15,
                            color: Color(0xFF0077FF),
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],

                    // ⭐ Политика и соглашение ⭐
                    const SizedBox(height: 12),
                    const Divider(),
                    const SizedBox(height: 4),
                    GestureDetector(
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const WebViewScreen(
                            title: 'Политика конфиденциальности',
                            url: _privacyUrl,
                          ),
                        ),
                      ),
                      child: const Padding(
                        padding: EdgeInsets.symmetric(vertical: 6),
                        child: Text(
                          'Политика конфиденциальности',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 14,
                            color: Color(0xFFFF9800),
                            decoration: TextDecoration.underline,
                          ),
                        ),
                      ),
                    ),
                    GestureDetector(
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const WebViewScreen(
                            title: 'Пользовательское соглашение',
                            url: _termsUrl,
                          ),
                        ),
                      ),
                      child: const Padding(
                        padding: EdgeInsets.symmetric(vertical: 6),
                        child: Text(
                          'Пользовательское соглашение',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 14,
                            color: Color(0xFFFF9800),
                            decoration: TextDecoration.underline,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),

            // ── Доставка ──
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('🚚 Условия доставки',
                        style: TextStyle(
                            fontSize: 15, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 8),
                    Text(
                      minPrice > 0
                          ? 'Стоимость доставки от ${minPrice.toStringAsFixed(0)} ₽'
                          : 'Доставка бесплатная',
                      style: const TextStyle(fontSize: 13),
                    ),
                    if (minFree > 0)
                      Text(
                        'Бесплатно при заказе от ${minFree.toStringAsFixed(0)} ₽',
                        style: const TextStyle(fontSize: 13),
                      ),
                    const SizedBox(height: 6),
                    const Text(
                      'Доставка осуществляется до подъезда, дома, объекта без поднятия на этаж.',
                      style: TextStyle(fontSize: 12),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),

            // ── Возврат ──
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: const [
                    Text('↩️ Условия возврата',
                        style: TextStyle(
                            fontSize: 15, fontWeight: FontWeight.bold)),
                    SizedBox(height: 8),
                    Text(
                      'Возврат средств осуществляется тем же способом, каким была произведена оплата. Возврат возможен при возврате не менее 70% остатка от блюд.',
                      style: TextStyle(fontSize: 13, height: 1.5),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),

            // ── Акции ──
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: const [
                    Text('🎁 Условия применения акций',
                        style: TextStyle(
                            fontSize: 15, fontWeight: FontWeight.bold)),
                    SizedBox(height: 8),
                    Text(
                      'Акции применяются по принципу замены и не могут суммироваться с другими акциями и скидками. Акции, доступные на сайте или в приложении, не могут быть применены вручную на кассе!',
                      style: TextStyle(fontSize: 13, height: 1.5),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),

            // ── Оплата ──
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: const [
                    Text('💳 Условия оплаты',
                        style: TextStyle(
                            fontSize: 15, fontWeight: FontWeight.bold)),
                    SizedBox(height: 8),
                    Text(
                      'Оплата осуществляется наличным и безналичным расчётом при самовывозе, а также при доставке курьерской службой.',
                      style: TextStyle(fontSize: 13, height: 1.5),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),

            // ── Печать чека ──
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: const [
                    Text('🧾 Особенности печати чека',
                        style: TextStyle(
                            fontSize: 15, fontWeight: FontWeight.bold)),
                    SizedBox(height: 8),
                    Text(
                      'Сумма в чеке определяется из общей стоимости заказа за минусом скидок. Скидка распределяется на все позиции в чеке равными пропорциями и не выделяется отдельной строкой.',
                      style: TextStyle(fontSize: 13, height: 1.5),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// ⭐ Открывает карты, установленные у пользователя по умолчанию ⭐
  /// 1. geo: URI — Android откроет выбранные карты с меткой
  /// 2. Если не открылось — fallback на Яндекс.Карты в браузере
  Future<void> _openMap(String city, String address) async {
    final query = Uri.encodeComponent('$city, $address');

    // Попытка 1: geo: URI — открывает приложение карт по умолчанию с меткой
    final geoUri = Uri.parse('geo:0,0?q=$query');
    try {
      if (await canLaunchUrl(geoUri)) {
        await launchUrl(geoUri, mode: LaunchMode.externalApplication);
        return;
      }
    } catch (_) {}

    // Попытка 2: Яндекс.Карты в браузере
    final yandexUri = Uri.parse('https://yandex.ru/maps/?text=$query');
    try {
      if (await canLaunchUrl(yandexUri)) {
        await launchUrl(yandexUri, mode: LaunchMode.externalApplication);
        return;
      }
    } catch (_) {}
  }
}
