import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:yandex_pay_auth/yandex_pay_auth.dart';
import 'package:yandex_pay_inapp/yandex_pay_inapp.dart';
import 'package:yandex_pay_pay_with_redirect/yandex_pay_pay_with_redirect.dart';

import 'order_service.dart';

/// Встроенная оплата Яндекс Пэй через официальный Flutter SDK:
/// виджет выбора способа оплаты + запуск платежа без внешнего браузера.
class OnlinePaymentService {
  static const String merchantId = 'a5f49c84-0baa-41e1-814f-6f99746a6987';

  // Пока сервер работает в тестовом режиме Яндекс Пэй.
  // При переводе магазина в боевой режим заменить на YPayEnvironment.production.
  static const YPayEnvironment _environment = YPayEnvironment.sandbox;

  static bool _sdkReady = false;
  static bool get sdkReady => _sdkReady && YPay.isInitialized;

  /// Авторизован ли пользователь в Яндекс Пэй (для сохранённых карт и тестовых данных).
  static final ValueNotifier<bool> yandexAuthorized = ValueNotifier<bool>(false);

  static StreamSubscription<YPayPayAuthState>? _authStateSub;
  static StreamSubscription<YPayAuthResult>? _authResultSub;

  static Completer<Map<String, dynamic>>? _pendingCompleter;

  /// Проверяет, что Яндекс Пэй готов открыть встроенную форму (BottomSheet),
  /// а не редирект в браузер/отдельную страницу.
  static Future<bool> isInAppAvailable({
    int attempts = 20,
    Duration interval = const Duration(milliseconds: 250),
  }) async {
    if (!sdkReady) return false;
    for (var i = 0; i < attempts; i++) {
      try {
        final state = await YInApp.instance.getState();
        if (state is YInAppEnabled) return true;
        if (state is YInAppDisabled) return false;
      } catch (e) {
        debugPrint('YPay getState error: $e');
      }
      if (i < attempts - 1) await Future.delayed(interval);
    }
    return false;
  }

  static Future<void> initSdk() async {
    if (_sdkReady) return;
    if (kIsWeb || !(Platform.isAndroid || Platform.isIOS)) return;
    try {
      await YPay.initialize(
        environment: _environment,
        modules: [
          payWithRedirectModule(
            merchantId: merchantId,
            environment: _environment,
          ),
          authModule(merchantId: merchantId),
          inAppModule(
            merchantId: merchantId,
          ),
        ],
      );
      _sdkReady = YPay.isInitialized;
      debugPrint('YPay SDK initialized: $_sdkReady');
      _setupAuthStreams();
    } catch (e) {
      debugPrint('YPay SDK init error: $e');
      _sdkReady = false;
    }
  }

  static void _setupAuthStreams() {
    try {
      _authResultSub?.cancel();
      _authResultSub = YPayAuth.instance.authResultStream.listen((result) {
        if (result is YPayAuthResultSuccess) {
          yandexAuthorized.value = true;
          unawaited(
            YPayAuth.instance
                .setPartnerAuthState(isAuthorized: true)
                .catchError((Object e) { debugPrint('YPay setPartnerAuthState: $e'); }),
          );
        } else if (result is YPayAuthResultCancelled) {
          debugPrint('YPay auth cancelled');
        } else if (result is YPayAuthResultError) {
          debugPrint('YPay auth error: ${result.message}');
        }
      });
      _authStateSub?.cancel();
      _authStateSub = YPayAuth.instance.authStateStream.listen((state) {
        yandexAuthorized.value = state == YPayPayAuthState.authorized;
        debugPrint('YPay auth state: $state');
      });
      unawaited(
        YPayAuth.instance.getAuthState().then((state) {
          yandexAuthorized.value = state == YPayPayAuthState.authorized;
        }).catchError((Object e) { debugPrint('YPay getAuthState: $e'); }),
      );
    } catch (e) {
      debugPrint('YPay auth streams error: $e');
    }
  }

  /// Вход в Яндекс ID внутри SDK, чтобы виджет показал сохранённые карты и тестовые данные.
  static Future<Map<String, dynamic>> signInYandex() async {
    await initSdk();
    if (!sdkReady) {
      return {'status': 'failed', 'error': 'Платёжный модуль Яндекс Пэй не инициализирован'};
    }
    final completer = Completer<Map<String, dynamic>>();
    StreamSubscription<YPayAuthResult>? sub;
    try {
      sub = YPayAuth.instance.authResultStream.listen((result) {
        if (completer.isCompleted) return;
        if (result is YPayAuthResultSuccess) {
          yandexAuthorized.value = true;
          unawaited(
            YPayAuth.instance
                .setPartnerAuthState(isAuthorized: true)
                .catchError((Object e) { debugPrint('YPay setPartnerAuthState: $e'); }),
          );
          completer.complete({'status': 'success'});
        } else if (result is YPayAuthResultCancelled) {
          completer.complete({'status': 'cancelled'});
        } else if (result is YPayAuthResultError) {
          completer.complete({'status': 'failed', 'error': 'Не удалось войти в Яндекс'});
        }
      });
      final res = await YPayAuth.instance.authorize();
      if (res is YPayAuthResultError && !completer.isCompleted) {
        completer.complete({'status': 'failed', 'error': 'Не удалось войти в Яндекс'});
      } else if (res is YPayAuthResultCancelled && !completer.isCompleted) {
        completer.complete({'status': 'cancelled'});
      }
      return await completer.future.timeout(
        const Duration(minutes: 5),
        onTimeout: () => {'status': 'failed', 'error': 'Время ожидания входа истекло'},
      );
    } catch (e) {
      if (!completer.isCompleted) {
        return {'status': 'failed', 'error': e.toString()};
      }
      return completer.future;
    } finally {
      await sub?.cancel();
    }
  }

  /// Запускает оплату выбранным в виджете способом.
  /// Результат приходит через onPaymentResult модуля «Редирект».
  static Future<Map<String, dynamic>> startWidgetPayment({
    required String paymentUrl,
  }) async {
    await initSdk();
    if (!sdkReady) {
      return {
        'status': 'failed',
        'error': 'Платёжный модуль Яндекс Пэй не инициализирован',
      };
    }
    final inAppReady = await isInAppAvailable();
    if (!inAppReady) {
      return {
        'status': 'failed',
        'error': 'Встроенная оплата Яндекс Пэй сейчас недоступна. Попробуйте позже.',
      };
    }

    final completer = Completer<Map<String, dynamic>>();
    final prev = _pendingCompleter;
    if (prev != null && !prev.isCompleted) {
      prev.complete({'status': 'cancelled'});
    }
    _pendingCompleter = completer;

    try {
      YPayWithRedirect.instance.onPaymentResult = (result) {
        if (completer.isCompleted) return;
        if (result is PayWithRedirectSuccess) {
          completer.complete({
            'status': 'success',
            'order_id': result.orderId,
          });
        } else if (result is PayWithRedirectCancelled) {
          completer.complete({'status': 'cancelled'});
        } else if (result is PayWithRedirectFailure) {
          final msg = (result.message ?? '').trim();
          completer.complete({
            'status': 'failed',
            'error': msg.isNotEmpty ? msg : result.error.name,
          });
        }
      };

      try {
        await YPayWithRedirect.instance.startPayment(url: paymentUrl);
      } catch (e) {
        if (!completer.isCompleted) {
          completer.complete({'status': 'failed', 'error': e.toString()});
        }
      }

      return await completer.future.timeout(
        const Duration(minutes: 15),
        onTimeout: () => {'status': 'failed', 'error': 'Время ожидания оплаты истекло'},
      );
    } finally {
      if (identical(_pendingCompleter, completer)) {
        _pendingCompleter = null;
      }
    }
  }

  /// Опрашивает сервер, пока платёж не перейдёт в paid/failed или не истечёт таймаут.
  static Future<Map<String, dynamic>> waitForPaid({
    required String paymentId,
    int attempts = 45,
    Duration interval = const Duration(seconds: 2),
  }) async {
    Map<String, dynamic> last = {'status': 'pending', 'payment_id': paymentId};
    for (var i = 0; i < attempts; i++) {
      try {
        final res = await OrderService.getPaymentStatus(paymentId);
        last = res;
        final status = (res['status'] ?? '').toString();
        if (status == 'paid' ||
            status == 'failed' ||
            status == 'error' ||
            status == 'cancelled') {
          return res;
        }
      } catch (e) {
        last = {'status': 'error', 'error': e.toString()};
      }
      if (i < attempts - 1) await Future.delayed(interval);
    }
    return last;
  }
}
