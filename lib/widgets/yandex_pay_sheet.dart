import 'package:flutter/material.dart';
import 'package:yandex_pay_inapp/yandex_pay_inapp.dart';

import '../services/online_payment_service.dart';
import 'yandex_pay_web_sheet.dart';

/// Красивое встроенное окно оплаты Яндекс Пэй:
/// выбор способа оплаты прямо в приложении + кнопка запуска платежа.
Future<Map<String, dynamic>?> showYandexPaySheet(
  BuildContext context, {
  required String paymentUrl,
  required double amount,
}) {
  // В тестовом режиме показываем ту же форму Яндекс Пэй, что и на сайте,
  // с тестовыми способами оплаты и тестовыми картами.
  if (paymentUrl.contains('sandbox.')) {
    return showYandexPayWebSheet(
      context,
      paymentUrl: paymentUrl,
      amount: amount,
    );
  }
  return showModalBottomSheet<Map<String, dynamic>>(
    context: context,
    isScrollControlled: true,
    isDismissible: false,
    enableDrag: false,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black54,
    builder: (_) => _YandexPaySheet(
      paymentUrl: paymentUrl,
      amount: amount,
    ),
  );
}

class _YandexPaySheet extends StatefulWidget {
  final String paymentUrl;
  final double amount;

  const _YandexPaySheet({
    required this.paymentUrl,
    required this.amount,
  });

  @override
  State<_YandexPaySheet> createState() => _YandexPaySheetState();
}

class _YandexPaySheetState extends State<_YandexPaySheet> {
  bool _paying = false;
  String? _error;

  Future<void> _pay() async {
    if (_paying) return;
    setState(() {
      _paying = true;
      _error = null;
    });
    final res = await OnlinePaymentService.startWidgetPayment(
      paymentUrl: widget.paymentUrl,
    );
    if (!mounted) return;
    if (res['status'] == 'success') {
      Navigator.of(context).pop(res);
      return;
    }
    setState(() {
      _paying = false;
      if (res['status'] == 'cancelled') {
        _error = 'Оплата отменена. Можно попробовать ещё раз.';
      } else {
        final msg = (res['error'] ?? '').toString().trim();
        _error = msg.isNotEmpty ? msg : 'Не удалось провести оплату';
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final amountText = widget.amount.toStringAsFixed(2);
    return PopScope(
      canPop: !_paying,
      child: Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 42,
                    height: 4,
                    decoration: BoxDecoration(
                      color: const Color(0xFFE3E6EA),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: const BoxDecoration(
                        color: Color(0xFFFFF1DE),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.payments_outlined,
                        color: Color(0xFFFF9800),
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Оплата Яндекс Пэй',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF2C3E50),
                            ),
                          ),
                          SizedBox(height: 2),
                          Text(
                            'Выберите удобный способ оплаты',
                            style: TextStyle(
                              fontSize: 12,
                              color: Color(0xFF7F8C8D),
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: _paying ? null : () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close, color: Color(0xFF7F8C8D)),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFF8F0),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: const Color(0xFFFFE4C4)),
                  ),
                  child: Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'К оплате',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF7F8C8D),
                          ),
                        ),
                      ),
                      Text(
                        '$amountText ₽',
                        style: const TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFFFF9800),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF6F7F9),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: const Color(0xFFECEEF2)),
                  ),
                  child: YandexInAppWidget(
                    key: ValueKey('yinapp_$amountText'),
                    order: YInAppOrder(
                      amount: amountText,
                      currency: YInAppCurrency.rub,
                    ),
                  ),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    _error!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: Color(0xFFE74C3C),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                SizedBox(
                  height: 54,
                  child: FilledButton(
                    onPressed: _paying ? null : _pay,
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFFFF9800),
                      disabledBackgroundColor: const Color(0xFFFFCC80),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    child: _paying
                        ? const SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(
                              color: Colors.white,
                              strokeWidth: 2.4,
                            ),
                          )
                        : Text(
                            'Оплатить $amountText ₽',
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                  ),
                ),
                const SizedBox(height: 9),
                const Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.lock_outline, size: 14, color: Color(0xFF95A5A6)),
                    SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        'Безопасная оплата внутри приложения через Яндекс Пэй',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 11,
                          color: Color(0xFF95A5A6),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
