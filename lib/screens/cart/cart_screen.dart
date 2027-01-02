import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:cached_network_image/cached_network_image.dart';

import '../../config.dart';
import '../../models/cart_item.dart';
import '../../services/cart_service.dart';
import '../../services/city_service.dart';
import '../../services/snack_service.dart';
import '../../services/site_status_service.dart';
import '../../services/checkout_state.dart';
import '../../services/ws_service.dart';
import '../main_shell.dart';
import '../profile/profile_screen.dart';
import '../../services/street_service.dart';
import '../../services/online_payment_service.dart';
import '../../widgets/yandex_pay_sheet.dart';
import '../../widgets/app_dialog_close.dart';

class CartScreen extends StatefulWidget {
  const CartScreen({super.key});

  @override
  State<CartScreen> createState() => _CartScreenState();
}

class _CartScreenState extends State<CartScreen> {
  StreamSubscription? _wsSub;
  final _commentCtrl = TextEditingController();
  final _changeCtrl = TextEditingController();
  final _couponCtrl = TextEditingController();
  final _bonusCtrl = TextEditingController();
  // ⭐ FocusNode в State, а не в build — иначе фокус «прыгает» ⭐
  final _couponFocus = FocusNode();
  final _bonusFocus = FocusNode();
  /// ⭐ «Пустышка» — используется, чтобы FocusScope восстанавливал фокус на неё, а не на TextField ⭐
  final _noFocus = FocusNode(debugLabel: 'no_focus');
  int _lastResetCounter = 0;
  CheckoutState? _checkoutRef;
  CartService? _cartRef;
  final _personsFieldKey = GlobalKey();
  int _couponKey = 0;
  int _bonusKey = 0;
  bool _onlinePaying = false;

  void _onCartChanged() {
    final state = context.read<CheckoutState>();
    final cart = _cartRef;
    debugPrint('[Cart] _onCartChanged, items=${cart?.items.length}');
    if (cart != null && !state.submitting) {
      if (cart.items.isEmpty) {
        state.resetChoiceFieldSelections();
      }
      state.recalculateFromServer();
    }
  }

  @override
  void initState() {
    super.initState();

    // ⭐ debug: слушаем изменения фокуса ⭐
    _couponFocus.addListener(() {
      debugPrint('[FOCUS] coupon hasFocus=${_couponFocus.hasFocus}');
    });
    _bonusFocus.addListener(() {
      debugPrint('[FOCUS] bonus hasFocus=${_bonusFocus.hasFocus}');
    });
    _noFocus.addListener(() {
      debugPrint('[FOCUS] noFocus hasFocus=${_noFocus.hasFocus}');
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _checkoutRef = context.read<CheckoutState>();
      _checkoutRef!.addListener(_onCheckoutChanged);

      // ⭐ Подписка на CartService — чтобы при изменении количества
      //    перезапускался расчёт через VPS ⭐
      _cartRef = context.read<CartService>();
      _cartRef!.addListener(_onCartChanged);
    });
    _wsSub = WsService.instance.events.listen((event) {
      if (!mounted) return;
      final table = event['table'];
      if (table == 'products' ||
          table == 'promotions' ||
          table == 'stop_list_products' ||
          table == 'catalog_reloaded') {
        setState(() {});
      }
    });

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final state = context.read<CheckoutState>();
      await state.init();
      if (!mounted) return;

      // ⭐ ПРИНУДИТЕЛЬНО ОБНОВЛЯЕМ ВРЕМЯ ПРИ ВХОДЕ В КОРЗИНУ ⭐
      // Это нужно, чтобы при смене города подтянулось время нового филиала
      state.rebuildSlots();

      final cart = context.read<CartService>();
      _cartRef = cart;
      await state.recalculateFromServer();
      if (!mounted) return;

      // ⭐ Перерисовываем UI, чтобы поле времени сразу обновилось ⭐
      setState(() {});
    });
  }


  @override
  void dispose() {
    _wsSub?.cancel();
    _commentCtrl.dispose();
    _changeCtrl.dispose();
    _couponCtrl.dispose();
    _bonusCtrl.dispose();
    _couponFocus.dispose();
    _bonusFocus.dispose();
    _noFocus.dispose();
    _checkoutRef?.removeListener(_onCheckoutChanged);
    _cartRef?.removeListener(_onCartChanged);
    super.dispose();
  }

  void _onCheckoutChanged() {
    final s = _checkoutRef;
    if (s == null) return;
    debugPrint('[CHECKOUT] changed: resetCounter=${s.resetCounter}, '
        'last=$_lastResetCounter, '
        'primaryFocus=${FocusManager.instance.primaryFocus}, '
        'coupon.hasFocus=${_couponFocus.hasFocus}');
    if (s.resetCounter == _lastResetCounter) return;
    _lastResetCounter = s.resetCounter;
    // ⭐ reset() в CheckoutState → чистим TextEditingController-ы ⭐
    _commentCtrl.clear();
    _changeCtrl.clear();
    _couponCtrl.clear();
    _bonusCtrl.clear();
  }


  Future<void> _checkPromotionsBeforeSubmit(CheckoutState state, CartService cart) async {
    // ⭐⭐⭐ 1. ПРОВЕРКА ВРЕМЕНИ (как на сайте) ⭐⭐⭐
    // Запоминаем время, которое было выбрано ДО пересчета
    final oldTime = state.selectedTime;

    // Пересчитываем слоты (rebuildSlots автоматически поставит новый слот, если старый сгорел)
    state.rebuildSlots();

    // Если старое время было, но после пересчета оно изменилось — значит, оно сгорело
    if (oldTime != null && oldTime != state.selectedTime) {
      if (!mounted) return;

      // ⭐ Красивое модальное окно ⭐
      await showDialog(
        context: context,
        barrierDismissible: false,
        builder: (_) => Dialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          child: Container(
            constraints: const BoxConstraints(maxWidth: 400),
            padding: const EdgeInsets.fromLTRB(24, 28, 24, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Align(
                  alignment: Alignment.topRight,
                  child: AppDialogCloseButton(),
                ),
                // ⭐ Иконка часов ⭐
                Container(
                  width: 72,
                  height: 72,
                  decoration: const BoxDecoration(
                    color: Color(0xFFFFF3E0),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.access_time_filled,
                    color: Color(0xFFFF9800),
                    size: 40,
                  ),
                ),
                const SizedBox(height: 16),

                // ⭐ Заголовок ⭐
                const Text(
                  'Время обновлено',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF2C3E50),
                  ),
                ),
                const SizedBox(height: 12),

                // ⭐ Текст ⭐
                const Text(
                  'Выбранное вами время уже недоступно, так как прошло слишком много времени.\n\n'
                  'Мы автоматически выбрали для вас ближайшее доступное время. Пожалуйста, проверьте его и попробуйте оформить заказ снова.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 14,
                    color: Color(0xFF7F8C8D),
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 20),

                // ⭐ Кнопка ⭐
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: FilledButton(
                    onPressed: () => Navigator.pop(context),
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFFFF9800),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: const Text(
                      'Проверить время',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );

      // Обновляем экран, чтобы новое время сразу отобразилось в поле
      if (mounted) setState(() {});

      return; // ПРЕРЫВАЕМ: до акций дело не доходит
    }

    // Если слотов нет вообще (закрыто) — тоже выходим
    if (state.selectedTime == null) {
       _snack('Нет доступного времени для заказа');
       return;
    }
    // ⭐⭐⭐ КОНЕЦ ПРОВЕРКИ ВРЕМЕНИ ⭐⭐⭐

    // ⭐⭐⭐ 2. ЕСЛИ ВРЕМЯ ОК — ПРОВЕРЯЕМ АКЦИИ ⭐⭐⭐
    final siteStatus = context.read<SiteStatusService>();
    await siteStatus.refreshAndCheck();
    if (!mounted) return;

    final blockMsg = siteStatus.currentNotificationMessage;
    if (blockMsg != null) {
      if (!mounted) return;
      await showDialog(
        context: context,
        barrierDismissible: false,
        builder: (_) => AppAlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: const Text('Заказ сейчас недоступен'),
          content: Text(blockMsg),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Понятно'),
            ),
          ],
        ),
      );
      return;
    }

    if (cart.items.isEmpty) {
      _snack('Корзина пуста');
      return;
    }

    // ⭐ Акции — из availablePromotions (ответ VPS) ⭐
    final availablePromos =
        state.availablePromotions.where((p) => p['available'] == true).toList();
    final selectedPromoId = state.selectedPromotionId;

    if (availablePromos.isNotEmpty && selectedPromoId == null) {
      final action = await showDialog<String>(
        context: context,
      barrierDismissible: false,
      builder: (_) => Dialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Align(
                  alignment: Alignment.topRight,
                  child: AppDialogCloseButton(),
                ),
                const Text('🎁', style: TextStyle(fontSize: 48)),
                const SizedBox(height: 10),
                const Text(
                  'У вас есть доступная акция!',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Проверьте акции или оформите заказ без неё.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 14, height: 1.4, color: Colors.black54),
                ),
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: () => Navigator.pop(context, 'pick'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF27AE60),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10)),
                    ),
                    child: const Text('Проверить акции',
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: () => Navigator.pop(context, 'skip'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFE74C3C),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10)),
                    ),
                    child: const Text('Оформить без акции',
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                  ),
                ),
              ],
            ),
          ),
        ),
      );

      if (action == 'pick') {
        _unfocus();
        _showPromotionsPicker(state);
        return;
      }
      if (action == 'skip') {
        final confirm = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (_) => AppAlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            title: const Text('Оформление без акции'),
            content: const Text('Вы уверены, продолжить без выбора акции?'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Нет'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                style: FilledButton.styleFrom(backgroundColor: const Color(0xFF27AE60)),
                child: const Text('Да'),
              ),
            ],
          ),
        );
        if (confirm == true) {
          await _submit();
        }
      }
      return;
    }

    await _submit();
  }

  Future<void> _submit() async {
    final state = context.read<CheckoutState>();
    final cart = context.read<CartService>();

    // ⭐⭐⭐ ФИНАЛЬНАЯ ПРОВЕРКА АКТУАЛЬНОСТИ ВРЕМЕНИ ⭐⭐⭐
    // Клиент мог сидеть в корзине долго, пока выбранное время не устарело.
    // Принудительно пересчитываем слоты от текущего момента.
    state.rebuildSlots();

    // Проверяем, осталось ли выбранное время в новом списке
    final isTimeValid = state.slots.any((s) => s['start'] == state.selectedTime);

    if (state.selectedTime == null || !isTimeValid) {
      if (!mounted) return;

      // ⭐ АВТОМАТИЧЕСКИ СТАВИМ НОВОЕ ВРЕМЯ (как на сайте) ⭐
      if (state.slots.isNotEmpty) {
        state.selectSlot(state.slots.first['start'].toString());
      }

      // Показываем сообщение, что время обновилось
      await showDialog(
        context: context,
        barrierDismissible: false,
        builder: (_) => AppAlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: const Text('Время обновлено'),
          content: const Text(
            'Выбранное вами время уже недоступно, так как прошло слишком много времени.\n\n'
            'Мы автоматически выбрали для вас ближайшее доступное время. Пожалуйста, проверьте его и попробуйте оформить заказ снова.'
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(context),
              style: FilledButton.styleFrom(backgroundColor: const Color(0xFFFF9800)),
              child: const Text('Хорошо'),
            ),
          ],
        ),
      );

      // Обновляем UI, чтобы в поле времени отобразилось новое значение
      if (mounted) setState(() {});

      return; // Прерываем оформление, чтобы клиент сам нажал "Оформить" еще раз
    }
    // ⭐⭐⭐ КОНЕЦ ПРОВЕРКИ ⭐⭐⭐

    state.comment = _commentCtrl.text.trim();

    // ⭐ Сдача: обязательна при наличных ⭐
    if (state.paymentMethod == 'cash') {
      if (state.cashNoChange) {
        state.cashChangeFrom = 'БЕЗ СДАЧИ';
      } else {
        final changeText = _changeCtrl.text.trim();
        if (changeText.isEmpty) {
          _snack('Укажите сдачу или нажмите «Без сдачи»');
          return;
        }
        state.cashChangeFrom = changeText;
      }
    } else {
      state.cashChangeFrom = null;
    }


    if (state.personsInvalid) {
      _snack('Выберите количество приборов или дополнений');
      return;
    }

    // Фиксируем локальные данные заказа до оплаты — после оплаты state будет сброшен.
    final deliveryAddr = state.selectedAddress ?? {};
    final addrStreet = deliveryAddr['street']?.toString() ?? '';
    final addrHouse = deliveryAddr['house']?.toString() ?? '';
    final addrApartment = deliveryAddr['apartment']?.toString() ?? '';
    final addrEntrance = deliveryAddr['entrance']?.toString() ?? '';
    final addrFloor = deliveryAddr['floor']?.toString() ?? '';
    final localAddress = state.deliveryType == 'delivery'
        ? [
            addrStreet.isNotEmpty ? 'ул. $addrStreet' : '',
            addrHouse.isNotEmpty ? 'д. $addrHouse' : '',
            addrEntrance.isNotEmpty ? 'под. $addrEntrance' : '',
            addrFloor.isNotEmpty ? 'эт. $addrFloor' : '',
            addrApartment.isNotEmpty ? 'кв. $addrApartment' : '',
          ].where((e) => e.isNotEmpty).join(', ')
        : '';
    final localAcceptedMeta = <String, dynamic>{
      'delivery_type': state.deliveryType,
      'delivery_time':
          '${state.selectedDate ?? ''} ${state.selectedTime ?? ''}'.trim(),
      'address': localAddress,
      'payment_method': 'online',
    };

    final res = await state.submit();
    if (!mounted) return;

    if (res['status'] == 'payment_required') {
      await _handleOnlinePayment(
        res: res,
        state: state,
        cart: cart,
        localMeta: localAcceptedMeta,
      );
      return;
    }

    if (res['status'] == 'ok') {
      await _showAccepted(res: res);
      if (!mounted) return;
      // ⭐ После закрытия модалки — на «Меню и акции» ⭐
      MainShell.shellKey.currentState?.switchToMenu();
      return;
    }

    if (res['status'] == 'invalid_items') {
      final invalid = (res['invalid'] as List?) ?? [];
      if (invalid.isEmpty) {
        _snack('Некоторые товары недоступны');
        return;
      }
      final ok = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => AppAlertDialog(
          title: const Text('Товары недоступны'),
          content: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: invalid.map<Widget>((it) {
                final m = it is Map ? it : {};
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Text('• ${m['name'] ?? '—'}: ${m['reason'] ?? ''}'),
                );
              }).toList(),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Отмена'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Убрать и продолжить'),
            ),
          ],
        ),
      );
      if (ok == true) {
        final ids = invalid
            .whereType<Map>()
            .map((e) => e['id'])
            .whereType<int>()
            .toSet();
        for (final item in List.of(cart.items)) {
          if (ids.contains(item.id)) {
            await cart.removeItem(item.itemKey);
          }
        }
        _snack('Корзина обновлена, попробуйте ещё раз');
      }
      return;
    }

    _snack(res['error']?.toString() ?? 'Ошибка');
  }

  Future<void> _handleOnlinePayment({
    required Map<String, dynamic> res,
    required CheckoutState state,
    required CartService cart,
    required Map<String, dynamic> localMeta,
  }) async {
    if (_onlinePaying) return;
    final paymentUrl = res['payment_url']?.toString().trim() ?? '';
    final paymentId = res['payment_id']?.toString().trim() ?? '';
    if (paymentUrl.isEmpty || paymentId.isEmpty) {
      _snack('Не удалось получить ссылку на оплату');
      return;
    }

    final isSandboxPayment = paymentUrl.contains('sandbox.');
    setState(() => _onlinePaying = true);
    try {
      if (!isSandboxPayment) {
        await OnlinePaymentService.initSdk();
        if (!mounted) return;
        if (!OnlinePaymentService.sdkReady) {
          _snack('Онлайн-оплата временно недоступна. Попробуйте позже.');
          return;
        }
      }

      final amount = (res['amount'] is num)
          ? (res['amount'] as num).toDouble()
          : double.tryParse(res['amount']?.toString() ?? '') ?? 0.0;
      final payRes = await showYandexPaySheet(
        context,
        paymentUrl: paymentUrl,
        amount: amount,
      );
      if (!mounted || payRes == null) return;
      final payStatus = payRes['status']?.toString() ?? '';
      if (payStatus == 'cancelled') return;
      if (payStatus != 'success') {
        _snack(payRes['error']?.toString() ?? 'Ошибка оплаты');
        return;
      }

      final paid = await OnlinePaymentService.waitForPaid(
        paymentId: paymentId,
      );
      if (!mounted) return;
      final paidStatus = paid['status']?.toString() ?? '';
      if (paidStatus != 'paid') {
        _snack(
          paid['error']?.toString().trim().isNotEmpty == true
              ? paid['error'].toString()
              : 'Оплата не подтверждена. Попробуйте ещё раз или обратитесь к оператору.',
        );
        return;
      }

      await cart.clear();
      await state.reset();
      await state.init();
      if (!mounted) return;

      final accepted = <String, dynamic>{
        ...res,
        ...localMeta,
        ...paid,
        'payment_method': 'online',
      };
      await _showAccepted(res: accepted);
      if (!mounted) return;
      MainShell.shellKey.currentState?.switchToMenu();
    } finally {
      if (mounted) setState(() => _onlinePaying = false);
    }
  }

  Future<void> _showAccepted({
    required Map<String, dynamic> res,
  }) async {
    final number = res['order_number']?.toString() ?? '';
    final total = (res['total_amount'] is num)
        ? (res['total_amount'] as num).toDouble()
        : 0.0;

    // ⭐ Всё из ответа VPS ⭐
    final deliveryType = res['delivery_type']?.toString() ?? 'delivery';
    final deliveryTimeRaw = res['delivery_time']?.toString() ?? '';
    final paymentMethod = res['payment_method']?.toString() ?? 'cash';
    final addressFromServer = res['address']?.toString() ?? '';

    final isPickup = deliveryType == 'pickup';
    final paymentLabel = paymentMethod == 'cash'
        ? 'Наличными при получении'
        : paymentMethod == 'online'
            ? 'Оплачен онлайн'
            : 'Картой при получении';

    // ⭐ Парсим дату-время: '2026-11-15 14:00' → date='15.11.26', time='14:00' ⭐
    String dateStr = '';
    String timeStr = '';
    if (deliveryTimeRaw.isNotEmpty) {
      final parts = deliveryTimeRaw.split(' ');
      if (parts.length >= 1) {
        final dp = parts[0].split('-');
        if (dp.length == 3) {
          dateStr = '${dp[2]}.${dp[1]}.${dp[0].substring(2)}';
        } else {
          dateStr = parts[0];
        }
      }
      if (parts.length >= 2) {
        timeStr = parts[1];
      }
    }

    // ⭐ Диапазон для доставки: start-end (end = start + 15) ⭐
    String deliveryRange = '';
    if (!isPickup && timeStr.isNotEmpty) {
      final hm = timeStr.split(':');
      if (hm.length == 2) {
        final startMin = (int.tryParse(hm[0]) ?? 0) * 60 +
            (int.tryParse(hm[1]) ?? 0);
        final endMin = startMin + 15;
        final endH = (endMin ~/ 60) % 24;
        final endM = endMin % 60;
        final endStr =
            '${endH.toString().padLeft(2, '0')}:${endM.toString().padLeft(2, '0')}';
        deliveryRange = '$timeStr-$endStr';
      } else {
        deliveryRange = timeStr;
      }
    }

    // ⭐ Адрес заведения для самовывоза ⭐
    final venueAddress = _venueAddressForAccepted();

    // ⭐ Текст ⭐
    String bodyText;
    if (isPickup) {
      bodyText =
          'Ваш заказ №$number оформлен на самовывоз. Ждём вас по адресу: $venueAddress, $dateStr к $timeStr.';
    } else {
      bodyText =
          'Ваш заказ №$number оформлен на доставку по адресу: $addressFromServer, на $dateStr и приедет с $deliveryRange.';
    }

    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => Dialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
        ),
        child: Container(
          constraints: const BoxConstraints(maxWidth: 420),
          padding: const EdgeInsets.fromLTRB(24, 28, 24, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Align(
                alignment: Alignment.topRight,
                child: AppDialogCloseButton(),
              ),
              // ⭐ Галочка ⭐
              Container(
                width: 72,
                height: 72,
                decoration: const BoxDecoration(
                  color: Color(0xFF27AE60),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.check, color: Colors.white, size: 40),
              ),
              const SizedBox(height: 16),

              // ⭐ Заголовок ⭐
              const Text(
                'Заказ оформлен!',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF2C3E50),
                ),
              ),
              const SizedBox(height: 8),

              // ⭐ Номер заказа ⭐
              Text(
                'Заказ №$number',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFFFF9800),
                ),
              ),
              const SizedBox(height: 16),

              // ⭐ Текст с деталями ⭐
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8F9FA),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      bodyText,
                      style: const TextStyle(
                        fontSize: 13,
                        color: Color(0xFF2C3E50),
                        height: 1.55,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text.rich(
                      TextSpan(
                        style: const TextStyle(
                          fontSize: 13,
                          color: Color(0xFF2C3E50),
                          height: 1.55,
                        ),
                        children: [
                          const TextSpan(text: 'Способ оплаты: '),
                          TextSpan(
                            text: paymentLabel,
                            style:
                                const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          const TextSpan(text: '.'),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // ⭐ Сумма ⭐
              Text(
                '${total.toStringAsFixed(2)} ₽',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFFFF9800),
                ),
              ),
              const SizedBox(height: 20),

              // ⭐ Кнопка «Хорошо» ⭐
              SizedBox(
                width: double.infinity,
                height: 52,
                child: FilledButton(
                  onPressed: () => Navigator.pop(context),
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF27AE60),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Text(
                    'Хорошо',
                    style:
                        TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _snack(String msg) {
    SnackService.error(msg);
  }

  /// Выпадающий список персон: открывается от правой границы стрелки.
  Future<void> _showPersonsMenu() async {
    final box =
        _personsFieldKey.currentContext?.findRenderObject() as RenderBox?;
    final overlay =
        Overlay.of(context).context.findRenderObject() as RenderBox?;
    if (box == null || overlay == null) return;

    final topLeft = box.localToGlobal(Offset.zero, ancestor: overlay);
    // Список открывается под полем ввода количества персон, от его левого края
    final anchor = Rect.fromLTWH(
      topLeft.dx,
      topLeft.dy + box.size.height,
      0,
      0,
    );

    final n = await showMenu<int>(
      context: context,
      position: RelativeRect.fromRect(anchor, Offset.zero & overlay.size),
      constraints:
          const BoxConstraints(minWidth: 75, maxWidth: 75, maxHeight: 200),
      items: [
        for (var i = 1; i <= 50; i++)
          PopupMenuItem<int>(
            value: i,
            height: 36,
            padding: EdgeInsets.zero,
            child: Center(
              child: Text('$i',
                  style: const TextStyle(fontSize: 14, color: Colors.black87)),
            ),
          ),
      ],
    );
    if (n != null && mounted) _selectPersons(n);
  }

  /// ⭐ Выбор количества персон: при превышении бесплатного лимита — модалка.
  void _selectPersons(int n) {
    final st = context.read<CheckoutState>();
    final free = st.freePersons;
    if (free != null && n > free) {
      _showPersonsLimitModal(st, n, free);
    } else {
      st.setPersons(n);
    }
  }

  String _formatPriceRub(double value) {
    if (value == value.roundToDouble()) return value.toStringAsFixed(0);
    return value.toStringAsFixed(2);
  }

  void _showPersonsLimitModal(CheckoutState st, int selected, int free) {
    final extra = selected - free;
    final unitPriceText = _formatPriceRub(st.personsProductPrice);
    final totalPriceText = _formatPriceRub(extra * st.personsProductPrice);
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Align(
                alignment: Alignment.topRight,
                child: AppDialogCloseButton(),
              ),
              const Text('👥', style: TextStyle(fontSize: 48)),
              const SizedBox(height: 10),
              const Text(
                'Персон больше лимита',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              Text(
                'Вы выбрали $selected ${pluralPersonsAccusative(selected)}.\n'
                'Бесплатно доступно $free ${pluralPersons(free)} по выбранным блюдам.\n'
                'Добавить больше персон можно платно.\n'
                ' Стоимость 1 шт. $unitPriceText ₽ - товар не участвует в расчёте бесплатной доставки',
                textAlign: TextAlign.center,
                style: const TextStyle(
                    fontSize: 14, height: 1.4, color: Colors.black54),
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () {
                    Navigator.pop(ctx);
                    st.setPersons(selected);
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF27AE60),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10)),
                  ),
                  child: Text('Добавить платных $extra шт. за $totalPriceText ₽',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          fontSize: 15, fontWeight: FontWeight.bold)),
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () {
                    Navigator.pop(ctx);
                    st.setPersons(free);
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFE74C3C),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10)),
                  ),
                  child: const Text('Оставить только бесплатно',
                      style: TextStyle(
                          fontSize: 15, fontWeight: FontWeight.bold)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }


  Widget _buildChoiceFieldsAndComment(CheckoutState state) {
    final fields = state.displayChoiceFields();
    final commentField = Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        const SizedBox(
          height: 30,
          child: Center(
            child: Text('Комментарий к заказу',
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    height: 1.2,
                    color: Colors.black87)),
          ),
        ),
        const SizedBox(height: 4),
        SizedBox(
          width: double.infinity,
          height: 44,
          child: Container(
            alignment: Alignment.centerLeft,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Colors.black87, width: 1),
            ),
            child: TextField(
              controller: _commentCtrl,
              maxLines: 1,
              textAlignVertical: TextAlignVertical.center,
              decoration: const InputDecoration(
                hintText: 'Например: без лука',
                isDense: true,
                contentPadding: EdgeInsets.zero,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                disabledBorder: InputBorder.none,
                errorBorder: InputBorder.none,
                focusedErrorBorder: InputBorder.none,
              ),
              style: const TextStyle(fontSize: 13),
            ),
          ),
        ),
      ],
    );

    final anySelected =
        fields.any((f) => state.choiceFieldCount(f) > 0);
    final sectionColor =
        anySelected ? const Color(0xFF27AE60) : const Color(0xFFE74C3C);
    const heading = Center(
      child: Text(
        'Приборы и дополнения',
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: Colors.black87,
        ),
      ),
    );

    if (fields.length <= 1) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 90,
            child: fields.isEmpty
                ? const SizedBox.shrink()
                : _buildChoiceFieldTile(
                    state, fields.first, showSingleInvalid: true),
          ),
          const SizedBox(width: 10),
          Expanded(child: commentField),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        heading,
        const SizedBox(height: 4),
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: sectionColor, width: 1.5),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (int i = 0; i < fields.length; i++) ...[
                if (i > 0) const SizedBox(width: 8),
                Expanded(child: _buildChoiceFieldTile(state, fields[i])),
              ],
            ],
          ),
        ),
        const SizedBox(height: 10),
        commentField,
      ],
    );
  }

  Widget _buildChoiceFieldTile(
      CheckoutState state, Map<String, dynamic> f,
      {bool showSingleInvalid = false}) {
    final rawTitle = f['title']?.toString().trim() ?? '';
    final isDefault = f['is_default'] == true ||
        f['is_default'] == 1 ||
        f['is_default']?.toString() == '1';
    final title = rawTitle.isNotEmpty
        ? rawTitle
        : (isDefault ? state.defaultFieldTitle : '');
    final count = state.choiceFieldCount(f);
    final free = state.choiceFieldFree(f);
    final invalid = showSingleInvalid && count < 1;

    return Builder(
      builder: (ctx) => Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(
            height: 30,
            child: Center(
              child: Text(title,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      height: 1.2,
                      color: Colors.black87)),
            ),
          ),
          const SizedBox(height: 4),
          InkWell(
            onTap: () => _showChoiceFieldDialog(state, f),
            borderRadius: BorderRadius.circular(10),
            child: Container(
              width: double.infinity,
              height: 44,
              padding: const EdgeInsets.symmetric(horizontal: 2),
              decoration: BoxDecoration(
                color: invalid ? const Color(0xFFFFEAEA) : Colors.white,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.black87, width: 1),
              ),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Center(
                    child: Text(
                      '${count > 0 ? count : 0}',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: Colors.black87),
                    ),
                  ),
                  const Positioned(
                    right: 2,
                    child: IgnorePointer(
                      child: Icon(Icons.arrow_drop_down,
                          size: 22, color: Color(0xFFFF9800)),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (free != null && free > 0)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.card_giftcard,
                      size: 13, color: Color(0xFF27AE60)),
                  const SizedBox(width: 3),
                  Text(
                    '$free',
                    style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF27AE60)),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  /// ⭐ Выбор количества по центру экрана (как выбор даты/времени) ⭐
  Future<void> _showChoiceFieldDialog(
      CheckoutState st, Map<String, dynamic> f) async {
    final count = st.choiceFieldCount(f);
    final picked = await showDialog<int>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        return Dialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          child: Container(
            constraints: const BoxConstraints(maxWidth: 320, maxHeight: 450),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
                  decoration: const BoxDecoration(
                    color: Color(0xFFFF9800),
                    borderRadius:
                        BorderRadius.vertical(top: Radius.circular(16)),
                  ),
                  child: Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Выберите количество',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: Colors.black,
                          ),
                        ),
                      ),
                      IconButton(
                        padding: EdgeInsets.zero,
                        constraints:
                            const BoxConstraints(minWidth: 32, minHeight: 32),
                        icon: const Icon(Icons.close,
                            color: Colors.black, size: 20),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                ),
                // 3 кнопки в ряд, без прокрутки видны 5 строк (до 15),
                // ниже прокрутка до 48 (16 строк).
                SizedBox(
                  height: 5 * 44 + 4 * 6 + 16,
                  child: GridView.builder(
                    padding: const EdgeInsets.all(8),
                    itemCount: 48,
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 3,
                      mainAxisExtent: 44,
                      crossAxisSpacing: 6,
                      mainAxisSpacing: 6,
                    ),
                    itemBuilder: (_, index) {
                      final n = index + 1;
                      final isSelected = n == count;
                      return InkWell(
                        onTap: () => Navigator.pop(ctx, n),
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: isSelected
                                ? const Color(0xFFFFF3E0)
                                : Colors.white,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: isSelected
                                  ? const Color(0xFFFF9800)
                                  : const Color(0xFFE0E0E0),
                              width: isSelected ? 1.5 : 1,
                            ),
                          ),
                          child: Text(
                            '$n',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: isSelected
                                  ? FontWeight.bold
                                  : FontWeight.normal,
                              color: isSelected
                                  ? const Color(0xFFFF9800)
                                  : Colors.black87,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
    if (picked != null && mounted) _selectChoiceField(st, f, picked);
  }

  void _selectChoiceField(
      CheckoutState st, Map<String, dynamic> f, int n) {
    final free = st.choiceFieldFree(f);
    if (free != null && n > free) {
      _showChoiceLimitModal(st, f, n, free);
    } else {
      st.setChoiceFieldCount(st.choiceFieldKey(f), n);
    }
  }

  void _showChoiceLimitModal(
      CheckoutState st, Map<String, dynamic> f, int selected, int free) {
    final key = st.choiceFieldKey(f);
    final rawTitle = f['title']?.toString().trim() ?? '';
    final isDefault = f['is_default'] == true ||
        f['is_default'] == 1 ||
        f['is_default']?.toString() == '1';
    final title = rawTitle.isNotEmpty
        ? rawTitle
        : (isDefault ? st.defaultFieldTitle : '');
    final tp = f['trigger_product'] is Map
        ? Map<String, dynamic>.from(f['trigger_product'] as Map)
        : <String, dynamic>{};
    final price = (tp['price'] is num) ? (tp['price'] as num).toDouble() : 0.0;
    final extra = selected - free;
    final totalPriceText = _formatPriceRub(extra * price);

    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Align(
                alignment: Alignment.topRight,
                child: AppDialogCloseButton(),
              ),
              Text(
                'Вы выбрали товар $title в количестве $selected шт.',
                textAlign: TextAlign.center,
                style: const TextStyle(
                    fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              Text(
                'По выбранным блюдам в корзине можно бесплатно выбрать $free шт.',
                textAlign: TextAlign.center,
                style: const TextStyle(
                    fontSize: 14, height: 1.4, color: Colors.black54),
              ),
              const SizedBox(height: 4),
              Text(
                'Стоимость дополнительных платных позиций - $totalPriceText ₽ за $extra шт.',
                textAlign: TextAlign.center,
                style: const TextStyle(
                    fontSize: 14,
                    height: 1.4,
                    color: Colors.black,
                    fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 4),
              const Text(
                'Данные позиции добавятся в чек как платные. Они не участвуют в расчётах для бесплатной доставки.',
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: 14, height: 1.4, color: Colors.black54),
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () {
                    Navigator.pop(ctx);
                    st.setChoiceFieldCount(key, selected);
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF27AE60),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10)),
                  ),
                  child: Text('Добавить платных $extra шт. за $totalPriceText ₽',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          fontSize: 15, fontWeight: FontWeight.bold)),
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () {
                    Navigator.pop(ctx);
                    st.setChoiceFieldCount(key, free);
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFE74C3C),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10)),
                  ),
                  child: const Text('Оставить только бесплатно',
                      style: TextStyle(
                          fontSize: 15, fontWeight: FontWeight.bold)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// ⭐ Снимает фокус со всех полей ввода в текущем FocusScope ⭐
  /// Используется перед открытием диалогов (адрес, акция), чтобы
  /// FocusScope не восстановил фокус на TextField при закрытии диалога.
  void _unfocus() {
    FocusScope.of(context).unfocus();
  }

  String _venueAddressForAccepted() {
    final status = context.read<SiteStatusService>();
    final addr = status.address;
    final city = (addr['city'] ?? '').toString();
    final street = (addr['street'] ?? '').toString();
    final house = (addr['house'] ?? '').toString();
    final full = [
      street,
      house.isNotEmpty ? 'д. $house' : '',
    ].where((s) => s.isNotEmpty).join(', ');
    final parts = [city, full].where((s) => s.isNotEmpty).join(', ');
    return parts.isNotEmpty ? parts : 'Адрес заведения не указан';
  }

  void _openProfile() {
    debugPrint('[Cart] _openProfile called');
    Navigator.of(context).popUntil((r) => r.isFirst);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final st = MainShell.shellKey.currentState;
      debugPrint('[Cart] MainShell state = $st');
      st?.switchToProfile(profileTab: 2);
      debugPrint('[Cart] switchToProfile called');
    });
  }

  Future<void> _clearCart() async {
    final cart = context.read<CartService>();
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => AppAlertDialog(
        title: const Text('Очистить корзину?'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Отмена')),
          TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Очистить')),
        ],
      ),
    );
    if (ok == true) {
      await cart.clear();
      if (!mounted) return;
      final state = context.read<CheckoutState>();
      await state.reset();
      await state.init();
      if (!mounted) return;

      // ⭐ Переключаемся на «Меню и акции» ⭐
      MainShell.shellKey.currentState?.switchToMenu();
    }
  }

  @override
  Widget build(BuildContext context) {
    debugPrint('[BUILD] CartScreen build, '
        'primaryFocus=${FocusManager.instance.primaryFocus}, '
        'couponFocus.hasFocus=${_couponFocus.hasFocus}, '
        'bonusFocus.hasFocus=${_bonusFocus.hasFocus}, '
        'noFocus.hasFocus=${_noFocus.hasFocus}');
    final cart = context.watch<CartService>();
    final state = context.watch<CheckoutState>();

    if (cart.items.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('Оформление заказа')),
        body: const Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.shopping_cart_outlined, size: 80, color: Colors.grey),
              SizedBox(height: 16),
              Text('Корзина пуста',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
              SizedBox(height: 8),
              Text('Добавьте товары из каталога',
                  style: TextStyle(color: Colors.grey)),
            ],
          ),
        ),
      );
    }

    if (!state.initialized) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text('Оформление заказа (${cart.totalCount})'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          _zoneBox(child: _zone1(state)),
          const SizedBox(height: 12),
          _zoneBox(child: _zone2(state, cart)),
          const SizedBox(height: 12),
          _zoneBox(child: _zone3(state, cart)),
        ],
      ),
    );
  }

  // ═══════════════════════════════════════════════════════
  // ЗОНА 3: Персоны + Комментарий + Дата/Время + Оплата + Кнопки
  // ═══════════════════════════════════════════════════════
  // ═══════════════════════════════════════════════════════
  // ЗОНА 3: Персоны + Комментарий + Дата/Время + Оплата + Кнопки
  // ═══════════════════════════════════════════════════════
  Widget _zone3(CheckoutState state, CartService cart) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── Поля выбора + Комментарий ──
        _buildChoiceFieldsAndComment(state),
        const SizedBox(height: 14),

        // ── Дата и время ──
        const Center(
          child: Text('Дата и время',
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: Colors.black87)),
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            // Дата (календарь)
            Expanded(
              child: InkWell(
                onTap: () async {
                  final now = DateTime.now();
                  final today = DateTime(now.year, now.month, now.day);
                  final picked = await showDialog<DateTime>(
                    context: context,
                    barrierDismissible: false,
                    builder: (_) => _DatePickerDialog(
                      initialDate: state.selectedDate != null
                          ? (DateTime.tryParse(state.selectedDate!) ?? today)
                          : today,
                      firstDate: today,
                      lastDate: today.add(const Duration(days: 30)),
                    ),
                  );
                  if (picked != null) {
                    state.selectDate(
                      '${picked.year}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}',
                    );
                  }
                },
                child: InputDecorator(
                  decoration: InputDecoration(
                    isDense: true,
                    contentPadding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide:
                          const BorderSide(color: Colors.black87, width: 1),
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          state.selectedDate != null
                              ? '${state.selectedDate!.substring(8, 10)}.${state.selectedDate!.substring(5, 7)}.${state.selectedDate!.substring(0, 4)}'
                              : '—',
                          style: const TextStyle(fontSize: 13),
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                        ),
                      ),
                      const Icon(Icons.calendar_today,
                          size: 14, color: Colors.grey),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            // Время (кастомный выбор)
            Expanded(
              child: InkWell(
                onTap: () => _showTimePicker(state),
                borderRadius: BorderRadius.circular(10),
                child: InputDecorator(
                  decoration: InputDecoration(
                    isDense: true,
                    contentPadding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide:
                          const BorderSide(color: Colors.black87, width: 1),
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Text(
                          state.selectedTime != null
                              ? (state.slots.firstWhere(
                                      (s) => s['start'] == state.selectedTime,
                                      orElse: () =>
                                          {'label': state.selectedTime}
                                    )['label']
                                        ?.toString() ??
                                    state.selectedTime!)
                              : '—',
                          style: const TextStyle(fontSize: 13),
                          textAlign: TextAlign.center,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const Icon(Icons.keyboard_arrow_down,
                          size: 16, color: Colors.grey),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),

        // ── Оплата ──
        const Center(
          child: Text('Оплата',
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: Colors.black87)),
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            Expanded(
              child: _paymentBtn(
                label: 'Наличными при получении',
                selected: state.paymentMethod == 'cash',
                onTap: () => state.setPaymentMethod('cash'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _paymentBtn(
                label: 'Картой при получении',
                selected: state.paymentMethod == 'card',
                onTap: () => state.setPaymentMethod('card'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _paymentBtn(
                label: 'Онлайн оплата',
                selected: state.paymentMethod == 'online',
                onTap: () => state.setPaymentMethod('online'),
              ),
            ),
          ],
        ),

        // ── Сдача (если нал) ──
        if (state.paymentMethod == 'cash') ...[
          const SizedBox(height: 14),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Center(
                child: Text('Нужна сдача с:',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: Colors.black87)),
              ),
              const SizedBox(height: 4),
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: TextField(
                      controller: _changeCtrl,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      onChanged: (v) {
                        if (v.isNotEmpty && state.cashNoChange) {
                          setState(() => state.cashNoChange = false);
                        }
                      },
                      decoration: InputDecoration(
                        hintText: state.cashNoChange
                            ? 'Без сдачи'
                            : 'Например: 5000',
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 12),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: const BorderSide(
                              color: Colors.black87, width: 1),
                        ),
                      ),
                      style: const TextStyle(fontSize: 14),
                    ),
                  ),
                  const SizedBox(width: 8),
                  InkWell(
                    onTap: () {
                      setState(() {
                        state.cashNoChange = !state.cashNoChange;
                        if (state.cashNoChange) _changeCtrl.clear();
                      });
                    },
                    borderRadius: BorderRadius.circular(10),
                    child: Container(
                      height: 44,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: state.cashNoChange
                            ? const Color(0xFFFF9800)
                            : Colors.white,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: state.cashNoChange
                              ? const Color(0xFFFF9800)
                              : Colors.black87,
                          width: 1,
                        ),
                      ),
                      child: Text(
                        'Без сдачи',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: state.cashNoChange
                              ? Colors.white
                              : const Color(0xFF2C3E50),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],

        const SizedBox(height: 16),

        // ── Кнопки ──
        Row(
          children: [
            SizedBox(
              height: 52,
              child: OutlinedButton.icon(
                onPressed: _clearCart,
                icon: const Icon(Icons.delete_outline,
                    size: 18, color: Colors.white),
                label: const Text('Очистить',
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: Colors.white)),
                style: OutlinedButton.styleFrom(
                  backgroundColor: const Color(0xFFE74C3C),
                  side: BorderSide.none,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10)),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: SizedBox(
                height: 52,
                child: FilledButton(
                  onPressed: state.submitting || _onlinePaying || state.checkoutDisabled
                      ? null
                      : () => _checkPromotionsBeforeSubmit(state, cart),
                  style: FilledButton.styleFrom(
                    backgroundColor: state.checkoutDisabled
                        ? const Color(0xFF95A5A6)
                        : const Color(0xFF27AE60),
                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10)),
                  ),
                  child: (state.submitting || _onlinePaying)
                      ? const SizedBox(
                          height: 20,
                          width: 20,
                          child: CircularProgressIndicator(
                              color: Colors.white, strokeWidth: 2),
                        )
                      : LayoutBuilder(
                          builder: (context, constraints) => Center(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: SizedBox(
                                width: constraints.maxWidth,
                                child: Text(
                                  state.checkoutBtnText,
                                  textAlign: TextAlign.center,
                                  maxLines: 3,
                                  softWrap: true,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.bold,
                                      height: 1.15),
                                ),
                              ),
                            ),
                          ),
                        ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _paymentBtn({
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 52,
        padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 4),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? const Color(0xFFFF9800) : Colors.white,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected ? const Color(0xFFFF9800) : Colors.black87,
            width: selected ? 2 : 1,
          ),
        ),
        child: Text(
          label,
          textAlign: TextAlign.center,
          maxLines: 2,
          softWrap: true,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 10.5,
            height: 1.15,
            fontWeight: FontWeight.w600,
            color: selected ? Colors.white : const Color(0xFF2C3E50),
          ),
        ),
      ),
    );
  }
  // ═══════════════════════════════════════════════════════
  // ЗОНА 2: Товары + Итоги + Акции
  // ═══════════════════════════════════════════════════════
  Widget _zone2(CheckoutState state, CartService cart) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ...cart.items.map((item) => _productRow(item, cart)),
        _totalsTop(state),
        const SizedBox(height: 12),
        _couponBonus(state),
        const SizedBox(height: 12),
        if (state.availablePromotions.isNotEmpty) ...[
          _promotionsBlock(state),
          const SizedBox(height: 12),
        ],
        _totalsBottom(state),
      ],
    );
  }

  // ═══════════════════════════════════════════════════════
  // ВЕРХНИЕ ИТОГИ (Товары / Акция / Купон / Бонусы / Скидка / После скидок)
  // ═══════════════════════════════════════════════════════
  Widget _totalsTop(CheckoutState state) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        children: [
          _row('Товары:', '${state.itemsTotal.toStringAsFixed(2)} ₽'),
          if (state.promotionDiscount > 0)
            _row('🎁 Акция:',
                '−${state.promotionDiscount.toStringAsFixed(2)} ₽',
                color: const Color(0xFF27AE60)),
          if (state.couponAmount > 0)
            _row(
                'Купон${state.couponCode != null ? ' (${state.couponCode})' : ''}:',
                '−${state.couponAmount.toStringAsFixed(2)} ₽',
                color: const Color(0xFF27AE60)),
          if (state.bonusToApply > 0)
            _row('💰 Бонусы:',
                '−${state.bonusToApply.toStringAsFixed(2)} ₽',
                color: const Color(0xFF27AE60)),
          if (state.personalDiscountRub > 0)
            _row(
                '👤 Личная скидка (${state.personalDiscountPercent.toStringAsFixed(0)}%):',
                '−${state.personalDiscountRub.toStringAsFixed(2)} ₽',
                color: const Color(0xFF27AE60)),
          const SizedBox(height: 6),
          const Divider(height: 1),
          const SizedBox(height: 6),
          if (state.freeDeliveryExcludedTotal > 0) ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Expanded(
                  child: Text(
                    'Не участвует в расчётах для бесплатной доставки:',
                    style: TextStyle(
                        fontSize: 12, color: Color(0xFF7F8C8D)),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '${state.freeDeliveryExcludedTotal.toStringAsFixed(2)} ₽',
                  style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF7F8C8D)),
                ),
              ],
            ),
            const SizedBox(height: 6),
          ],
          Row(
            children: [
              const Text('Стоимость после скидок:',
                  style: TextStyle(
                      fontSize: 13, fontWeight: FontWeight.bold)),
              const Spacer(),
              Text(
                '${(state.finalTotal - state.deliveryCost).toStringAsFixed(2)} ₽',
                style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFFFF9800)),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ═══════════════════════════════════════════════════════
  // КУПОНЫ + БОНУСЫ (2 колонки, или серая плашка если не авторизован)
  // ═══════════════════════════════════════════════════════
  Widget _couponBonus(CheckoutState state) {
    // ⭐ Не авторизован — плашка «Войдите в ЛК» НАД полями, а не вместо ⭐
    final notAuthorized = state.clientBonus == 0 &&
        state.couponCode == null &&
        !state.bonusEnabled;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (notAuthorized)
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: const Color(0xFFF8F9FA),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Text('💡 ', style: TextStyle(fontSize: 14)),
                GestureDetector(
                  onTap: _openProfile,
                  child: const Text(
                    'Войдите в ЛК',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFFFF9800),
                    ),
                  ),
                ),
                const Text(' чтобы использовать бонусы и купоны',
                    style: TextStyle(fontSize: 13, color: Color(0xFF7F8C8D))),
              ],
            ),
          ),
        // ⭐ Поля купона и бонусов ВСЕГДА в дереве ⭐
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: _couponInner(state)),
            if (state.bonusEnabled) ...[
              const SizedBox(width: 10),
              Expanded(child: _bonusInner(state)),
            ],
          ],
        ),
      ],
    );
  }


  void _showCouponDialog(CheckoutState state) {
    final ctrl = TextEditingController();

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AppAlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Введите купон'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          textCapitalization: TextCapitalization.characters,
          inputFormatters: [
            TextInputFormatter.withFunction((oldValue, newValue) =>
                newValue.copyWith(text: newValue.text.toUpperCase())),
          ],
          decoration: const InputDecoration(
            hintText: 'Код',
            border: OutlineInputBorder(),
          ),
          onSubmitted: (_) => Navigator.pop(ctx, ctrl.text),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text),
            child: const Text('Применить'),
          ),
        ],
      ),
    ).then((value) async {
      if (value == null) return;
      final code = value.toString().trim().toUpperCase();
      if (code.isEmpty) return;
      final err = await state.applyCoupon(code);
      if (!mounted) return;
      if (err != null) _snack(err);
    });
  }

  // ⭐ Диалог ввода бонусов ⭐
  void _showBonusDialog(CheckoutState state) {
    final max = state.maxBonusToApply;
    if (max <= 0) return;

    final ctrl = TextEditingController();

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AppAlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Списать бонусы'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Не более $max',
              style: const TextStyle(fontSize: 13, color: Color(0xFF7F8C8D)),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: ctrl,
              autofocus: true,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(
                hintText: 'Количество',
                border: OutlineInputBorder(),
              ),
              onSubmitted: (_) => Navigator.pop(ctx, ctrl.text),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text),
            child: const Text('Применить'),
          ),
        ],
      ),
    ).then((value) {
      if (value == null) return;
      final raw = value.toString().trim();
      if (raw.isEmpty) return;
      final n = int.tryParse(raw) ?? 0;
      if (n <= 0) return;
      final clamped = n > max ? max : n;
      _unfocus();
      state.setBonusToApply(clamped);
    });
  }

  Widget _couponInner(CheckoutState state) {
    final hasCoupon = state.couponCode != null && state.couponAmount > 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('Купон',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
        const SizedBox(height: 4),
        if (hasCoupon)
          Container(
            height: 40,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: const Color(0xFFFFF3E0),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFF27AE60), width: 1),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '✓ ${state.couponCode} −${state.couponAmount.toStringAsFixed(0)} ₽',
                    style: const TextStyle(
                        color: Color(0xFF27AE60),
                        fontSize: 12,
                        fontWeight: FontWeight.w600),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                GestureDetector(
                  onTap: () {
                    _unfocus();
                    state.removeCoupon();
                  },
                  child: const Icon(Icons.close, size: 16, color: Colors.red),
                ),
              ],
            ),
          )
        else
          InkWell(
            onTap: () {
              _unfocus();
              _showCouponDialog(state);
            },
            borderRadius: BorderRadius.circular(8),
            child: Container(
              height: 40,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: const Color(0xFFFFF3E0),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.black87, width: 1),
              ),
              child: const Text(
                'Ввести купон',
                style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF2C3E50)),
              ),
            ),
          ),
      ],
    );
  }

  Widget _bonusInner(CheckoutState state) {
    final max = state.maxBonusToApply;
    final applied = state.bonusToApply;
    final total = state.clientBonus;

    // ⭐ Подсказки об ограничениях списания бонусов (как на сайте) ⭐
    final bs = state.bonusSettings;
    final hintParts = <String>[];
    final minOrder = bs['min_order_for_writeoff'];
    if (minOrder is num && minOrder > 0) {
      hintParts.add('Мин. заказ для списания бонусов: ${minOrder} ₽');
    }
    final wl = bs['writeoff_limit_percent'];
    if (wl is num && wl > 0 && wl < 100) {
      hintParts.add('Лимит списания: ${wl}% от заказа');
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // ⭐ Надпись: «Всего N · Макс: M» ⭐
        Text(
          'Всего $total · Макс: $max',
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        if (applied > 0)
          Container(
            height: 40,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: const Color(0xFFFFF3E0),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFFF9800), width: 1),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '✓ Списано: $applied',
                    style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF27AE60),
                        fontWeight: FontWeight.w600),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                GestureDetector(
                  onTap: () {
                    _unfocus();
                    state.setBonusToApply(0);
                  },
                  child: const Icon(Icons.close, size: 16, color: Colors.red),
                ),
              ],
            ),
          )
        else
          InkWell(
            onTap: max > 0
                ? () {
                    _unfocus();
                    _showBonusDialog(state);
                  }
                : null,
            borderRadius: BorderRadius.circular(8),
            child: Container(
              height: 40,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: max > 0
                    ? const Color(0xFFFFF3E0)
                    : const Color(0xFFF8F9FA),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: max > 0 ? Colors.black87 : const Color(0xFFECF0F1),
                  width: 1,
                ),
              ),
              child: Text(
                max > 0 ? 'Списать бонусы' : 'Нет доступных бонусов',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: max > 0 ? const Color(0xFF2C3E50) : Colors.grey,
                ),
              ),
            ),
          ),
        if (hintParts.isNotEmpty) ...[
          const SizedBox(height: 5),
          Text(
            hintParts.join(' · '),
            style: const TextStyle(
                fontSize: 11, color: Color(0xFF95A5A6), height: 1.4),
          ),
        ],
      ],
    );
  }

  // ═══════════════════════════════════════════════════════
  // АКЦИИ (белая карточка с границей, как на фото)
  // ═══════════════════════════════════════════════════════
  Widget _promotionsBlock(CheckoutState state) {
    final selected = state.selectedPromotion;
    final availableCount = state.availablePromotions
        .where((p) => p['available'] == true)
        .length;

    if (selected == null) {
      return InkWell(
        onTap: () {
          _unfocus();
          _showPromotionsPicker(state);
        },
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
          decoration: BoxDecoration(
            color: const Color(0xFFFFF3E0),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: Colors.black87, width: 1),
          ),
          child: Row(
            children: [
              const Text('🎁 ', style: TextStyle(fontSize: 16)),
              Expanded(
                child: Text(
                  'Акции — доступно ($availableCount)',
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                ),
              ),
              const Icon(Icons.keyboard_arrow_down, size: 20, color: Colors.grey),
            ],
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF3E0),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFFF9800), width: 1),
      ),
      child: Row(
        children: [
          const Text('🎁 ', style: TextStyle(fontSize: 16)),
          Expanded(
            child: Text(
              selected['name']?.toString() ?? 'Акция',
              style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFFE65100)),
            ),
          ),
          IconButton(
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
            icon: const Icon(Icons.close, color: Colors.red, size: 18),
            onPressed: () => state.selectPromotion(null),
          ),
        ],
      ),
    );
  }

  // ⭐ Модалка выбора акций ⭐
  void _showPromotionsPicker(CheckoutState state) {
    debugPrint('[PROMO] _showPromotionsPicker OPEN, '
        'primaryFocus=${FocusManager.instance.primaryFocus}');

    // ⭐ Доступные акции — сверху ⭐
    final sortedPromos = [...state.availablePromotions]
      ..sort((a, b) {
        final av = (a['available'] == true) ? 0 : 1;
        final bv = (b['available'] == true) ? 0 : 1;
        return av.compareTo(bv);
      });

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: Container(
          constraints: const BoxConstraints(maxWidth: 400, maxHeight: 500),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
                decoration: const BoxDecoration(
                  color: Color(0xFFFF9800),
                  borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
                ),
                child: Row(
                  children: [
                    const Expanded(
                      child: Text('Выбор акции',
                          style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: Colors.black)),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close, color: Colors.black),
                      onPressed: () {
                        debugPrint('[PROMO] CLOSE btn');
                        _noFocus.requestFocus();
                        Navigator.pop(ctx);
                        debugPrint('[PROMO] after pop (close)');
                      },
                    ),
                  ],
                ),
              ),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: sortedPromos.length,
                  separatorBuilder: (_, __) =>
                      const Divider(height: 1, thickness: 1),
                  itemBuilder: (_, i) {
                    final p = sortedPromos[i];
                    final id = p['id'] as int;
                    final isAvail = p['available'] == true;
                    final isSel = state.selectedPromotionId == id;

                    return ListTile(
                      enabled: isAvail,
                      dense: true,
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 0),
                      leading: Icon(
                        isSel
                            ? Icons.radio_button_checked
                            : Icons.radio_button_off,
                        color: isSel
                            ? const Color(0xFFFF9800)
                            : Colors.grey,
                      ),
                      title: Text(p['name']?.toString() ?? 'Акция',
                          style: const TextStyle(
                              fontSize: 13, fontWeight: FontWeight.bold)),
                      subtitle: Text(
                        isAvail
                            ? (p['discount_amount'] != null &&
                                    (p['discount_amount'] as num) > 0
                                ? 'Выгода: ${(p['discount_amount'] as num).toStringAsFixed(0)} ₽'
                                : (p['gift_product_name']?.toString() ?? ''))
                            : (p['reason']?.toString() ?? 'Недоступна'),
                        style: TextStyle(
                          color: isAvail ? Colors.green : Colors.red,
                          fontSize: 11,
                        ),
                      ),
                      onTap: isAvail
                          ? () {
                              debugPrint('[PROMO] onTap id=$id START, '
                                  'primaryFocus=${FocusManager.instance.primaryFocus}');
                              _noFocus.requestFocus();
                              debugPrint('[PROMO] after _noFocus.requestFocus, '
                                  'primaryFocus=${FocusManager.instance.primaryFocus}, '
                                  'coupon.hasFocus=${_couponFocus.hasFocus}');
                              Navigator.pop(ctx);
                              debugPrint('[PROMO] after pop');
                              state.selectPromotion(id);
                              debugPrint('[PROMO] after selectPromotion call '
                                  '(async)');
                            }
                          : null,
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


  // ⭐ Красивый выбор времени через BottomSheet ⭐
  // ⭐ Аккуратный выбор времени через Dialog (по центру) ⭐
  void _showTimePicker(CheckoutState state) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        return Dialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          child: Container(
            constraints: const BoxConstraints(maxWidth: 360, maxHeight: 290),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // ⭐ Заголовок ⭐
                Container(
                  padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
                  decoration: const BoxDecoration(
                    color: Color(0xFFFF9800),
                    borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
                  ),
                  child: Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Выберите время',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: Colors.black,
                          ),
                        ),
                      ),
                      IconButton(
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                        icon: const Icon(Icons.close, color: Colors.black, size: 20),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                ),

                // ⭐ Время и диапазоны по 2 в ряд, ниже прокрутка ⭐
                Flexible(
                  child: GridView.builder(
                    padding: const EdgeInsets.all(10),
                    shrinkWrap: true,
                    itemCount: state.slots.length,
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 2,
                      mainAxisExtent: 44,
                      crossAxisSpacing: 8,
                      mainAxisSpacing: 8,
                    ),
                    itemBuilder: (_, i) {
                      final slot = state.slots[i];
                      final val = slot['start'].toString();
                      final label = slot['label'].toString();
                      final isSelected = state.selectedTime == val;

                      return InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () {
                          state.selectSlot(val);
                          Navigator.pop(ctx);
                        },
                        child: Container(
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: isSelected
                                ? const Color(0xFFFFF3E0)
                                : Colors.white,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: isSelected
                                  ? const Color(0xFFFF9800)
                                  : const Color(0xFFE0E0E0),
                              width: isSelected ? 1.5 : 1,
                            ),
                          ),
                          child: Text(
                            label,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: isSelected
                                  ? FontWeight.bold
                                  : FontWeight.normal,
                              color: isSelected
                                  ? const Color(0xFFFF9800)
                                  : const Color(0xFF2C3E50),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  // ═══════════════════════════════════════════════════════
  // НИЖНИЕ ИТОГИ (Доставка / Итого / Начислим бонусов)
  // ═══════════════════════════════════════════════════════
  Widget _totalsBottom(CheckoutState state) {
    final hasDelivery =
        state.deliveryType == 'delivery' && state.zoneId != null;
    final isFreeDelivery = hasDelivery && state.deliveryIsFree;
    final hasPaidDelivery = hasDelivery && state.deliveryCost > 0;
    final leftToFree = state.leftToFreeDelivery;
    final bonusToAccrue = state.bonusToAccrue;

    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        children: [
          if (hasPaidDelivery)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('🚚 Доставка:',
                            style: TextStyle(
                                color: Color(0xFFE67E22),
                                fontSize: 13,
                                fontWeight: FontWeight.w700)),
                        if (leftToFree > 0)
                          Text(
                              '(до бесплатной ${leftToFree.toStringAsFixed(0)} ₽)',
                              style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  color: Colors.black)),
                      ],
                    ),
                  ),
                  Text('+${state.deliveryCost.toStringAsFixed(2)} ₽',
                      style: const TextStyle(
                          color: Color(0xFFE67E22),
                          fontSize: 13,
                          fontWeight: FontWeight.w700)),
                ],
              ),
            ),
          if (isFreeDelivery)
            const Padding(
              padding: EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  Text('🚚 Доставка:',
                      style: TextStyle(
                          color: Color(0xFF27AE60),
                          fontSize: 13,
                          fontWeight: FontWeight.w700)),
                  Spacer(),
                  Text('бесплатно',
                      style: TextStyle(
                          color: Color(0xFF27AE60),
                          fontSize: 13,
                          fontWeight: FontWeight.w700)),
                ],
              ),
            ),
          const Divider(height: 1),
          const SizedBox(height: 6),
          Row(
            children: [
              const Text('Итого:',
                  style: TextStyle(
                      fontSize: 20, fontWeight: FontWeight.w800)),
              const Spacer(),
              Text(
                '${state.finalTotal.toStringAsFixed(2)} ₽',
                style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFFFF9800)),
              ),
            ],
          ),
          if (bonusToAccrue > 0)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  '🎁 Начислим бонусов: $bonusToAccrue',
                  style: const TextStyle(
                      fontSize: 12, color: Color(0xFF27AE60)),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _row(String label, String value, {Color? color}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: [
            Text(label,
                style: TextStyle(
                    fontSize: 13, color: color ?? Colors.black87)),
            const Spacer(),
            Text(value,
                style: TextStyle(
                    fontSize: 13,
                    color: color ?? Colors.black87,
                    fontWeight: FontWeight.w600)),
          ],
        ),
      );


  Widget _productRow(CartItem item, CartService cart) {
    final photoUrl = item.photo != null
        ? '${AppConfig.apiHost}/api/product-photo/${item.photo}'
        : null;

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFFF8F9FA),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.black87, width: 1),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,   // ⭐ центр по вертикали ⭐
        children: [
          // Фото
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: SizedBox(
              width: 56,
              height: 56,
              child: photoUrl != null
                  ? CachedNetworkImage(
                      imageUrl: photoUrl,
                      fit: BoxFit.cover,
                      memCacheWidth: 160,
                      placeholder: (_, __) =>
                          Container(color: Colors.grey.shade200),
                      errorWidget: (_, __, ___) =>
                          Container(color: Colors.grey.shade200),
                    )
                  : Container(
                      color: Colors.grey.shade200,
                      child: const Icon(Icons.image, size: 24),
                    ),
            ),
          ),
          const SizedBox(width: 10),
          // Название — БЕЗ обрезки, растягивается по вертикали
          Expanded(
            child: Text(
              item.displayName,
              // ⭐ maxLines убран — текст переносится полностью ⭐
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: Color(0xFF2C3E50),
              ),
            ),
          ),
          const SizedBox(width: 8),
          // Количество + Цена — центр по вертикали
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: Colors.black87, width: 1),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(minWidth: 20, minHeight: 20),
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.remove, size: 12),
                      onPressed: () => cart.changeQuantity(item.itemKey, -1),
                    ),
                    Text('${item.quantity}',
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                    IconButton(
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(minWidth: 20, minHeight: 20),
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.add, size: 12, color: Color(0xFFFF9800)),
                      onPressed: () => cart.changeQuantity(item.itemKey, 1),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '${_formatPriceRub(item.price * item.quantity)} ₽',
                style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFFFF9800)),
              ),
            ],
          ),
        ],
      ),
    );
  }
  // ═══════════════════════════════════════════════════════
  // ЗОНА 1: Способ получения + Адрес + Зона
  // ═══════════════════════════════════════════════════════
  Widget _zone1(CheckoutState state) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Center(
          child: Text('Способ получения',
              textAlign: TextAlign.center,
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: _deliveryTypeBtn(
                label: '🚚 Доставка',
                selected: state.deliveryType == 'delivery',
                onTap: () => state.setDeliveryType('delivery'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _deliveryTypeBtn(
                label: '🏪 Самовывоз',
                selected: state.deliveryType == 'pickup',
                onTap: () => state.setDeliveryType('pickup'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        if (state.deliveryType == 'delivery') ...[
          _addressBlock(state),
          // ⭐ Плашку зоны показываем ТОЛЬКО когда адрес выбран ⭐
          if (state.selectedAddress != null) ...[
            const SizedBox(height: 10),
            _zoneStatusBlock(state),
          ],
        ] else ...[
          // ⭐ Самовывоз — адрес заведения с городом ⭐
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: const Color(0xFFF8F9FA),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Colors.black87, width: 1),
            ),
            child: Row(
              children: [
                const Icon(Icons.store,
                    size: 18, color: Color(0xFFFF9800)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _venueAddress(),
                    style: const TextStyle(
                        fontSize: 13,
                        color: Color(0xFF2C3E50),
                        height: 1.3),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _deliveryTypeBtn({
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 48,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? const Color(0xFFFF9800) : Colors.white,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected ? const Color(0xFFFF9800) : Colors.black87,
            width: selected ? 2 : 1,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: selected ? Colors.white : const Color(0xFF2C3E50),
          ),
        ),
      ),
    );
  }

  Widget _addressBlock(CheckoutState state) {
    if (state.addressesLoading) {
      return Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: const Color(0xFFF8F9FA),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: Colors.black87, width: 1),
        ),
        child: const Row(
          children: [
            SizedBox(
              height: 16,
              width: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            SizedBox(width: 10),
            Text('Загрузка адресов...',
                style: TextStyle(fontSize: 13, color: Colors.grey)),
          ],
        ),
      );
    }

    if (state.addresses.isEmpty) {
      // ⭐ Авторизован ли клиент? ⭐
      //   clientName по умолчанию 'Клиент'; если AuthService.checkMe()
      //   вернул имя — значит, клиент авторизован.
      final isAuthorized = state.clientName.trim().isNotEmpty &&
          state.clientName.trim() != 'Клиент';

      if (!isAuthorized) {
        // Не авторизован — предлагаем войти
        return Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0xFFFFF8E1),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: const Color(0xFFFF9800), width: 1),
          ),
          child: Row(
            children: [
              const Expanded(
                child: Text(
                  '🔐 Для выбора адреса войдите в ЛК',
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF856404)),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: _openProfile,
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFFFF9800),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  minimumSize: const Size(0, 36),
                ),
                child: const Text('Войти',
                    style:
                        TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
              ),
            ],
          ),
        );
      }

      // Авторизован, но адресов в этом городе нет
      return Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: const Color(0xFFFFF8E1),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: const Color(0xFFFF9800), width: 1),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              '📭 У вас пока нет адресов в этом городе.\n'
              'Добавьте адрес в профиле, чтобы оформить доставку.',
              style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF856404)),
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: 40,
              child: FilledButton.icon(
                onPressed: _openProfile,
                icon: const Icon(Icons.add_location_alt,
                    size: 18, color: Colors.white),
                label: const Text('Добавить адрес',
                    style: TextStyle(
                        fontSize: 13, fontWeight: FontWeight.bold)),
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFFFF9800),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8)),
                ),
              ),
            ),
          ],
        ),
      );
    }

    final current = state.selectedAddress;
    final currentLabel = current == null ? 'Выберите адрес' : _addrLine(current);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Center(
          child: Text('Адрес доставки *',
              textAlign: TextAlign.center,
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
        ),
        const SizedBox(height: 6),
        // ⭐ Кнопка выбора адреса (открывает модалку) ⭐
        InkWell(
          onTap: () {
            _unfocus();
            _showAddressPicker(state);
          },
          borderRadius: BorderRadius.circular(10),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Colors.black87, width: 1),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    currentLabel,
                    style: const TextStyle(fontSize: 13, color: Color(0xFF2C3E50)),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const Icon(Icons.keyboard_arrow_down, size: 20, color: Colors.grey),
              ],
            ),
          ),
        ),
        const SizedBox(height: 6),
        // ⭐ Одна строка (без подчеркивания) ⭐
        Row(
          children: [
            Text(
              '💡 Город: ${_cityName(state)}',
              style: const TextStyle(fontSize: 11, color: Colors.black87),
            ),
            const SizedBox(width: 4),
            GestureDetector(
              onTap: _openProfile,
              child: const Text(
                '· Добавить адрес в ЛК',
                style: TextStyle(
                  fontSize: 11,
                  color: Color(0xFFFF9800),
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  // ⭐ Модалка выбора адреса ⭐
  // ⭐ Модалка выбора адреса ⭐
  void _showAddressPicker(CheckoutState state) {
    debugPrint('[ADDR] _showAddressPicker OPEN, '
        'primaryFocus=${FocusManager.instance.primaryFocus}');

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: Container(
          constraints: const BoxConstraints(maxWidth: 400, maxHeight: 500),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
                decoration: const BoxDecoration(
                  color: Color(0xFFFF9800),
                  borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
                ),
                child: Row(
                  children: [
                    const Expanded(
                      child: Text('Выбор адреса',
                          style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: Colors.black)),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close, color: Colors.black),
                      onPressed: () {
                        debugPrint('[ADDR] CLOSE btn, '
                            'primaryFocus=${FocusManager.instance.primaryFocus}');
                        _noFocus.requestFocus();
                        debugPrint('[ADDR] after _noFocus.requestFocus (close), '
                            'primaryFocus=${FocusManager.instance.primaryFocus}');
                        Navigator.pop(ctx);
                        debugPrint('[ADDR] after pop (close)');
                      },
                    ),
                  ],
                ),
              ),
              Flexible(
                child: state.addresses.isEmpty
                    ? const Padding(
                        padding: EdgeInsets.all(20),
                        child: Text(
                          'У вас пока нет адресов.\nДобавьте адрес в профиле.',
                          style: TextStyle(color: Colors.grey),
                          textAlign: TextAlign.center,
                        ),
                      )
                    : ListView.builder(
                        shrinkWrap: true,
                        itemCount: state.addresses.length,
                        itemBuilder: (_, i) {
                          final a = state.addresses[i];
                          final rawId = a['id'];
                          final id = (rawId is int)
                              ? rawId
                              : (rawId is num ? rawId.toInt() : 0);
                          final isSel = state.selectedAddressId == id;
                          return ListTile(
                            contentPadding: const EdgeInsets.symmetric(
                                horizontal: 16, vertical: 4),
                            title: Text(_addrLine(a),
                                style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600)),
                            leading: Icon(
                              isSel
                                  ? Icons.radio_button_checked
                                  : Icons.radio_button_off,
                              color: isSel
                                  ? const Color(0xFFFF9800)
                                  : Colors.grey,
                            ),
                            onTap: () {
                              debugPrint('[ADDR] onTap id=$id START, '
                                  'primaryFocus=${FocusManager.instance.primaryFocus}');
                              _noFocus.requestFocus();
                              debugPrint('[ADDR] after _noFocus.requestFocus, '
                                  'primaryFocus=${FocusManager.instance.primaryFocus}, '
                                  'coupon.hasFocus=${_couponFocus.hasFocus}');
                              Navigator.pop(ctx);
                              debugPrint('[ADDR] after pop');
                              state.selectAddress(id);
                              debugPrint('[ADDR] after selectAddress call '
                                  '(async)');
                            },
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

  Widget _zoneStatusBlock(CheckoutState state) {
    if (state.zoneLoading) {
      return Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: const Color(0xFFF8F9FA),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: Colors.black87, width: 1),
        ),
        child: const Row(
          children: [
            SizedBox(
              height: 16,
              width: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            SizedBox(width: 10),
            Text('Проверяем зону доставки...',
                style: TextStyle(fontSize: 12, color: Colors.grey)),
          ],
        ),
      );
    }

    if (state.zoneNotFound) {
      return Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: const Color(0xFFFFF3CD),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: const Color(0xFFFFC107), width: 1),
        ),
        child: const Text(
          '⚠️ Адреса нет в зоне доставки. Менеджер уточнит стоимость.',
          style: TextStyle(fontSize: 12, color: Color(0xFF856404)),
        ),
      );
    }

    if (state.zoneId == null) {
      return const SizedBox.shrink();
    }

    // ⭐ Находим зону по улице выбранного адреса ⭐
    final zone = state.selectedAddress != null
        ? StreetService.instance
            .findZoneForStreet(state.selectedAddress!['street']?.toString() ?? '')
        : null;

    // ⭐ Стоимость доставки — из VPS (state.deliveryCost) ⭐
    final hasFreeDelivery = state.deliveryIsFree;
    final deliveryCost = state.deliveryCost;
    final freeFrom = zone?.freeDeliveryFrom ?? 0;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFE8F5E9),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFA5D6A7), width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ⭐ Зона ⭐
          Row(
            children: [
              const Icon(Icons.check_circle_outline,
                  size: 16, color: Color(0xFF1B5E20)),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Зона: ${state.zoneName ?? zone?.zoneName ?? '—'}',
                  style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF1B5E20)),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),

          // ⭐ Стоимость доставки / бесплатно ⭐
          if (hasFreeDelivery) ...[
            const SizedBox(height: 4),
            Text(
              '🎉 Доставка бесплатная'
              '${freeFrom > 0 ? ' (заказ от ${freeFrom.toStringAsFixed(0)} ₽)' : ''}',
              style: const TextStyle(
                  fontSize: 11, color: Color(0xFF1B5E20)),
            ),
          ] else if (deliveryCost > 0) ...[
            const SizedBox(height: 4),
            Text(
              '🚚 Стоимость доставки: ${deliveryCost.toStringAsFixed(2)} ₽',
              style: const TextStyle(
                  fontSize: 11, color: Color(0xFF1B5E20)),
            ),
            if (freeFrom > 0)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  '🎁 Бесплатно от ${freeFrom.toStringAsFixed(0)} ₽',
                  style: const TextStyle(
                      fontSize: 11, color: Color(0xFF1B5E20)),
                ),
              ),
          ],
        ],
      ),
    );
  }

  // ⭐ Адрес заведения из SiteStatusService (для самовывоза) ⭐
  String _venueAddress() {
    final status = context.watch<SiteStatusService>();
    final addr = status.address;
    final city = (addr['city'] ?? '').toString();
    final street = (addr['street'] ?? '').toString();
    final house = (addr['house'] ?? '').toString();
    final full = [
      street,
      house.isNotEmpty ? 'д. $house' : '',
    ].where((s) => s.isNotEmpty).join(', ');
    final parts = [city, full].where((s) => s.isNotEmpty).join(', ');
    return parts.isNotEmpty ? parts : 'Адрес заведения не указан';
  }
  String _cityName(CheckoutState state) {
    // ⭐ Город берём из шапки приложения, а не из адреса ⭐
    try {
      final fromCity =
          Provider.of<CityService>(context, listen: false).currentCityName;
      if (fromCity.isNotEmpty) return fromCity;
    } catch (_) {}
    final city = state.selectedAddress?['city_name'] ??
        state.selectedAddress?['city'] ??
        '';
    return city.toString();
  }

  String _addrLine(Map<String, dynamic> a) {
    // ⭐ Компактно: только улица, дом, подъезд, этаж, кв. (без label) ⭐
    final parts = [
      a['street']?.toString() ?? '',
      (a['house']?.toString().isNotEmpty ?? false) ? 'д. ${a['house']}' : '',
      (a['entrance']?.toString().isNotEmpty ?? false)
          ? 'под. ${a['entrance']}'
          : '',
      (a['floor']?.toString().isNotEmpty ?? false) ? 'эт. ${a['floor']}' : '',
      (a['apartment']?.toString().isNotEmpty ?? false)
          ? 'кв. ${a['apartment']}'
          : '',
    ].where((e) => e.isNotEmpty).join(', ');
    return parts;
  }
  /// ⭐ Белый блок с тонкой чёрной границей (как CardTheme) ⭐
  Widget _zoneBox({required Widget child}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.black87, width: 1),
      ),
      child: child,
    );
  }
}


// ⭐ Свой календарь (рус, по центру, без прошлых дат) ⭐
class _DatePickerDialog extends StatefulWidget {
  final DateTime initialDate;
  final DateTime firstDate;
  final DateTime lastDate;

  const _DatePickerDialog({
    required this.initialDate,
    required this.firstDate,
    required this.lastDate,
  });

  @override
  State<_DatePickerDialog> createState() => _DatePickerDialogState();
}

class _DatePickerDialogState extends State<_DatePickerDialog> {
  late DateTime _selected;
  late DateTime _displayMonth;

  @override
  void initState() {
    super.initState();
    _selected = widget.initialDate;
    _displayMonth = DateTime(widget.initialDate.year, widget.initialDate.month);
  }

  static const _monthNames = [
    'Январь', 'Февраль', 'Март', 'Апрель', 'Май', 'Июнь',
    'Июль', 'Август', 'Сентябрь', 'Октябрь', 'Ноябрь', 'Декабрь'
  ];

  static const _weekDays = ['Пн', 'Вт', 'Ср', 'Чт', 'Пт', 'Сб', 'Вс'];

  int get _daysInMonth =>
      DateTime(_displayMonth.year, _displayMonth.month + 1, 0).day;

  int get _firstWeekDay {
    // 1 = Пн, 7 = Вс (в DateTime: 1 = Пн, 7 = Вс)
    return DateTime(_displayMonth.year, _displayMonth.month, 1).weekday;
  }

  void _prevMonth() {
    final prev = DateTime(_displayMonth.year, _displayMonth.month - 1);
    if (prev.isBefore(
        DateTime(widget.firstDate.year, widget.firstDate.month))) {
      return;
    }
    setState(() => _displayMonth = prev);
  }

  void _nextMonth() {
    final next = DateTime(_displayMonth.year, _displayMonth.month + 1);
    if (next.isAfter(
        DateTime(widget.lastDate.year, widget.lastDate.month))) {
      return;
    }
    setState(() => _displayMonth = next);
  }

  bool _isDisabled(DateTime d) {
    return d.isBefore(widget.firstDate) || d.isAfter(widget.lastDate);
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Container(
        width: 320,
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Align(
              alignment: Alignment.topRight,
              child: AppDialogCloseButton(),
            ),
            // Заголовок: месяц + стрелки
            Row(
              children: [
                IconButton(
                  icon: const Icon(Icons.chevron_left),
                  onPressed: _prevMonth,
                ),
                Expanded(
                  child: Text(
                    '${_monthNames[_displayMonth.month - 1]} ${_displayMonth.year}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.chevron_right),
                  onPressed: _nextMonth,
                ),
              ],
            ),
            const SizedBox(height: 8),
            // Дни недели
            Row(
              children: _weekDays
                  .map((d) => Expanded(
                        child: Center(
                          child: Text(d,
                              style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.grey)),
                        ),
                      ))
                  .toList(),
            ),
            const SizedBox(height: 4),
            // Сетка дней
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 7,
                childAspectRatio: 1,
              ),
              itemCount: (_firstWeekDay - 1) + _daysInMonth,
              itemBuilder: (_, i) {
                if (i < _firstWeekDay - 1) return const SizedBox.shrink();
                final day = i - _firstWeekDay + 2;
                final date =
                    DateTime(_displayMonth.year, _displayMonth.month, day);
                final isSelected = date.year == _selected.year &&
                    date.month == _selected.month &&
                    date.day == _selected.day;
                final disabled = _isDisabled(date);
                return InkWell(
                  onTap: disabled
                      ? null
                      : () {
                          setState(() => _selected = date);
                        },
                  borderRadius: BorderRadius.circular(20),
                  child: Container(
                    decoration: BoxDecoration(
                      color: isSelected ? const Color(0xFFFF9800) : null,
                      shape: BoxShape.circle,
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      '$day',
                      style: TextStyle(
                        fontSize: 14,
                        color: disabled
                            ? Colors.grey.shade300
                            : (isSelected ? Colors.white : Colors.black87),
                        fontWeight:
                            isSelected ? FontWeight.bold : FontWeight.normal,
                      ),
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 12),
            // Кнопки
            Row(
              children: [
                Expanded(
                  child: TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Отмена',
                        style: TextStyle(color: Colors.grey)),
                  ),
                ),
                Expanded(
                  child: FilledButton(
                    onPressed: () => Navigator.pop(context, _selected),
                    style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFFFF9800)),
                    child: const Text('Выбрать',
                        style: TextStyle(color: Colors.white)),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
