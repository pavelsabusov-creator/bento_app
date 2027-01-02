import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../config.dart';
import '../services/auth_state.dart';
import '../services/cart_service.dart';
import '../services/city_service.dart';
import '../services/site_status_service.dart';
import '../services/snack_service.dart';
import 'app_block_alert_dialog.dart';
import 'app_dialog_close.dart';

/// ⭐ Красивая модалка выбора города (как модификаторы/акции) ⭐
class CityPickerModal extends StatelessWidget {
  final bool allowClose;

  const CityPickerModal({super.key, this.allowClose = true});

  static Future<bool> show(
    BuildContext context, {
    bool allowClose = true,
  }) async {
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => CityPickerModal(allowClose: allowClose),
    );
    return result ?? false;
  }

  Future<void> _selectCity(BuildContext context, AppCity city) async {
    final cityService = context.read<CityService>();
    final cart = context.read<CartService>();

    if (city.id == cityService.currentCityId) {
      Navigator.of(context).pop(false);
      return;
    }

    // ⭐ Предупреждение о сбросе корзины ⭐
    if (cart.items.isNotEmpty) {
      final confirmed = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => AppAlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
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
    if (!context.mounted) return;

    // Состояние и apiHost меняются сразу; сетевые перезагрузки идут в фоне,
    // поэтому модалка закрывается с первого нажатия и не ждёт сеть.
    final isAuthenticated = context.read<AuthState>().isAuthenticated;
    unawaited(cityService.selectCity(city));
    Navigator.of(context).pop(true);

    // До входа предупреждение о закрытом заведении не показываем: оно
    // появится уже после успешной авторизации (MainShell).
    if (isAuthenticated) {
      Future.delayed(const Duration(milliseconds: 400), () {
        debugPrint('[CityPicker] TIMER FIRED, calling showCityChangedBlockModal');
        unawaited(showCityChangedBlockModal());
      });
      debugPrint('[CityPicker] pop(true), block modal scheduled');
    } else {
      debugPrint('[CityPicker] pop(true), block modal deferred until login');
    }
  }

  /// ⭐ Показывает модалку блокировки после смены города
  /// (если заведение/касса в новом городе заблокированы).
  Future<void> showCityChangedBlockModal() async {
    final status = SiteStatusService.instance;
    // Ждём завершения перезагрузки статуса нового города, чтобы не показать старый.
    await Future.delayed(const Duration(milliseconds: 200));
    var attempts = 0;
    while (status.loading && attempts < 50) {
      await Future.delayed(const Duration(milliseconds: 100));
      attempts++;
    }

    final nav = SnackService.navigatorKey.currentState;
    if (nav == null || !nav.mounted) return;
    final msg = status.consumeBlockModal(forceCurrent: true);
    if (msg == null || msg.isEmpty) return;
    await showDialog<void>(
      context: nav.context,
      barrierDismissible: false,
      builder: (_) => AppBlockAlertDialog(message: msg),
    );
  }

  @override
  Widget build(BuildContext context) {
    final currentCityId = context.read<CityService>().currentCityId;

    return PopScope(
      canPop: allowClose,
      child: Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        backgroundColor: Colors.transparent,
        child: Container(
          constraints: BoxConstraints(
            maxWidth: 420,
            maxHeight: MediaQuery.of(context).size.height * 0.85,
          ),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.2),
                blurRadius: 24,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Заголовок
              Container(
                padding: const EdgeInsets.fromLTRB(20, 18, 8, 18),
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    colors: [Color(0xFFFF9800), Color(0xFFF57C00)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.location_city, color: Colors.white, size: 22),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text(
                        'Выбор города',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                      ),
                    ),
                    if (allowClose)
                      IconButton(
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                        icon: const Icon(Icons.close, color: Colors.white, size: 22),
                        onPressed: () => Navigator.of(context).pop(false),
                      )
                    else
                      const SizedBox(width: 32),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              // Список городов — карточки
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                  itemCount: APP_CITIES.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (context, i) {
                    final city = APP_CITIES[i];
                    final isCurrent = currentCityId.isNotEmpty && currentCityId == city.id;
                    return _CityCard(
                      city: city,
                      isCurrent: isCurrent,
                      onTap: isCurrent ? null : () => _selectCity(context, city),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// ⭐ Карточка города в модалке выбора ⭐
class _CityCard extends StatelessWidget {
  final AppCity city;
  final bool isCurrent;
  final VoidCallback? onTap;

  const _CityCard({
    required this.city,
    required this.isCurrent,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final bg = isCurrent ? const Color(0xFFFFF3E0) : Colors.white;
    final border = isCurrent ? const Color(0xFFFF9800) : const Color(0xFFE0E0E0);
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: border, width: isCurrent ? 2 : 1),
          ),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: isCurrent ? const Color(0xFFFF9800) : const Color(0xFFF0F0F0),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  Icons.location_city,
                  color: isCurrent ? Colors.white : const Color(0xFF9E9E9E),
                  size: 22,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      city.name,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: isCurrent ? const Color(0xFFE65100) : const Color(0xFF2C3E50),
                      ),
                    ),
                    if (isCurrent)
                      const Text(
                        '✓ вы здесь',
                        style: TextStyle(
                          fontSize: 12,
                          color: Color(0xFFFF9800),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                  ],
                ),
              ),
              Icon(
                isCurrent ? Icons.check_circle : Icons.chevron_right,
                color: isCurrent ? const Color(0xFFFF9800) : Colors.grey,
                size: 22,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
