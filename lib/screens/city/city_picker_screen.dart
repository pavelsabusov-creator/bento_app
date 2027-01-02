import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config.dart';
import '../../services/cart_service.dart';
import '../../services/city_service.dart';
import '../../services/site_status_service.dart';
import '../../widgets/app_block_alert_dialog.dart';
import '../../widgets/app_dialog_close.dart';
import '../auth/login_screen.dart';

class CityPickerScreen extends StatelessWidget {
  /// true — вернуть выбранный город в MainShell (смена из шапки).
  /// false — pushReplacement(LoginScreen) (первый запуск).
  final bool popOnSelect;

  const CityPickerScreen({super.key, this.popOnSelect = false});

  Future<void> _selectCity(BuildContext context, AppCity city) async {
    final cityService = context.read<CityService>();
    final cart = context.read<CartService>();

    // Если это уже текущий город — просто выходим (или закрываем экран)
    if (city.id == cityService.currentCityId) {
      if (popOnSelect) Navigator.of(context).pop(city);
      return;
    }

    // ⭐ Если корзина не пуста — предупреждаем о сбросе
    if (cart.items.isNotEmpty) {
      final confirmed = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => AppAlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: const Text('Смена города'),
          content: Text(
            'Вы переходите в «${city.name}».\n\n'
                'Корзина будет очищена, потому что в каждом городе '
                'своё меню, цены и условия доставки.\n\n'
                'Продолжить?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Отмена'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFFF9800),
              ),
              child: const Text('Перейти'),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
      await cart.clear();
    }

    // ⭐ Главный вызов: CityService.selectCity → запускает все колбэки
    final changed = await cityService.selectCity(city);
    if (!context.mounted) return;

    if (!changed) {
      if (popOnSelect) Navigator.of(context).pop(city);
      return;
    }

    // ⭐ Показываем предупреждение для нового города ⭐
    await _showBlockWarning(context);
    if (!context.mounted) return;

    if (popOnSelect) {
      Navigator.of(context).pop(city);
    } else {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => const LoginScreen()),
      );
    }
  }

  Future<void> _showBlockWarning(BuildContext context) async {
    final siteStatus = context.read<SiteStatusService>();

    // Даём siteStatus.load() (вызывается в колбэке смены города) время стартовать
    await Future.delayed(const Duration(milliseconds: 300));

    var attempts = 0;
    while (siteStatus.loading && attempts < 50) {
      await Future.delayed(const Duration(milliseconds: 100));
      attempts++;
    }

    final msg = siteStatus.consumeBlockModal(forceCurrent: true);
    if (msg == null || msg.isEmpty) return;
    if (!context.mounted) return;
    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => AppBlockAlertDialog(message: msg),
    );
  }

  @override
  Widget build(BuildContext context) {
    final currentHost = AppConfig.apiHost;

    return Scaffold(
      appBar: AppBar(title: const Text('Выбор города')),
      body: ListView.separated(
        padding: const EdgeInsets.all(16),
        itemCount: APP_CITIES.length,
        separatorBuilder: (_, __) => const SizedBox(height: 12),
        itemBuilder: (context, i) {
          final city = APP_CITIES[i];
          final isCurrent = (currentHost == city.apiUrl);

          return Card(
            color: isCurrent ? const Color(0xFFFFF3E0) : null,
            child: InkWell(
              onTap: () => _selectCity(context, city),
              borderRadius: BorderRadius.circular(12),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Row(
                  children: [
                    Icon(
                      Icons.location_city,
                      color: isCurrent
                          ? const Color(0xFFFF9800)
                          : Colors.grey,
                      size: 32,
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            city.name,
                            style: const TextStyle(
                                fontSize: 18, fontWeight: FontWeight.w600),
                          ),
                          if (isCurrent)
                            const Text(
                              '✓ вы здесь',
                              style: TextStyle(
                                  fontSize: 12,
                                  color: Color(0xFFFF9800),
                                  fontWeight: FontWeight.bold),
                            ),
                        ],
                      ),
                    ),
                    Icon(
                      isCurrent ? Icons.check_circle : Icons.chevron_right,
                      color: isCurrent
                          ? const Color(0xFFFF9800)
                          : Colors.grey,
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
