import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../config.dart';
import 'app_dialog_close.dart';

/// Встроенное окно оплаты Яндекс Пэй, как на сайте:
/// страница сайта с Яндекс Пэй Web SDK монтирует виджет выбора способа оплаты
/// и запускает платёжную форму внутри этого же окна.
Future<Map<String, dynamic>?> showYandexPayWebSheet(
  BuildContext context, {
  required String paymentUrl,
  required double amount,
}) {
  return showGeneralDialog<Map<String, dynamic>>(
    context: context,
    barrierDismissible: false,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: Colors.black54,
    transitionDuration: const Duration(milliseconds: 160),
    transitionBuilder: (context, animation, secondaryAnimation, child) {
      return FadeTransition(
        opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
        child: child,
      );
    },
    pageBuilder: (dialogContext, animation, secondaryAnimation) {
      return _YandexPayWebSheet(
        paymentUrl: paymentUrl,
        amount: amount,
      );
    },
  );
}

class _YandexPayWebSheet extends StatefulWidget {
  final String paymentUrl;
  final double amount;

  const _YandexPayWebSheet({
    required this.paymentUrl,
    required this.amount,
  });

  @override
  State<_YandexPayWebSheet> createState() => _YandexPayWebSheetState();
}

class _YandexPayWebSheetState extends State<_YandexPayWebSheet> {
  late final WebViewController _controller;
  bool _loading = true;
  bool _finished = false;
  String? _error;

  Uri get _pageUri {
    final base = AppConfig.bootstrapHost.replaceAll(RegExp(r'/+$'), '');
    return Uri.parse('$base/pay/app-widget').replace(
      queryParameters: {
        'payment_url': widget.paymentUrl,
        'amount': widget.amount.toStringAsFixed(2),
      },
    );
  }

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..addJavaScriptChannel(
        'BentoPay',
        onMessageReceived: _onPayMessage,
      )
      ..setBackgroundColor(Colors.white)
      // Яндекс Пэй может блокировать платёжную форму во встроенном WebView,
      // если в User-Agent есть пометка браузера приложения (`wv` / Version/4.0).
      // Передаём обычный мобильный браузерный User-Agent, как на сайте.
      ..setUserAgent(
        Platform.isIOS
            ? 'Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1'
            : 'Mozilla/5.0 (Linux; Android 14; SM-G991B) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Mobile Safari/537.36',
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (request) {
            if (_handleResultUrl(request.url)) {
              return NavigationDecision.prevent;
            }
            return NavigationDecision.navigate;
          },
          onPageStarted: (url) {
            if (mounted) setState(() => _loading = true);
            _handleResultUrl(url);
          },
          onPageFinished: (url) {
            if (mounted) setState(() => _loading = false);
            _handleResultUrl(url);
          },
          onWebResourceError: (e) {
            if (e.isForMainFrame != true || !mounted) return;
            setState(() {
              _loading = false;
              _error = 'Не удалось загрузить форму оплаты. Попробуйте ещё раз.';
            });
          },
        ),
      )
      ..loadRequest(_pageUri);
  }

  void _onPayMessage(JavaScriptMessage message) {
    if (_finished) return;
    Map<String, dynamic> data = <String, dynamic>{};
    try {
      final decoded = jsonDecode(message.message);
      if (decoded is Map) data = Map<String, dynamic>.from(decoded);
    } catch (_) {}
    final event = (data['event'] ?? '').toString().trim().toLowerCase();
    if (event.isEmpty) return;
    // Высота окна оплаты фиксированная и компактная на всех шагах
    // (выбор способа, форма подтверждения, экран успешной оплаты).
    if (event == 'height' || event == 'expanded' || event == 'compact') {
      return;
    }
    if (event == 'success') {
      _finish('success');
    } else if (event == 'cancelled' || event == 'cancel') {
      _finish('cancelled');
    } else if (event == 'failed') {
      _finish('failed', error: (data['error'] ?? '').toString());
    }
  }

  bool _handleResultUrl(String url) {
    if (_finished) return true;
    final uri = Uri.tryParse(url);
    if (uri == null || uri.path != '/payment/result') return false;
    final result = (uri.queryParameters['result'] ?? '').trim().toLowerCase();
    if (result.isEmpty) return false;
    _finish(result);
    return true;
  }

  void _finish(String result, {String? error}) {
    if (_finished) return;
    _finished = true;
    final Map<String, dynamic> response;
    if (result == 'success') {
      response = {'status': 'success'};
    } else if (result == 'abort' || result == 'cancel' || result == 'cancelled') {
      response = {'status': 'cancelled'};
    } else {
      final msg = (error ?? '').trim();
      response = {
        'status': 'failed',
        'error': msg.isNotEmpty ? msg : 'Оплата не прошла',
      };
    }
    Future.microtask(() {
      if (mounted) Navigator.of(context).pop(response);
    });
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    const preferredHeight = 420.0;
    final availableHeight =
        media.size.height - media.padding.vertical - media.viewInsets.bottom - 32;
    final modalHeight = math.min(preferredHeight, math.max(240.0, availableHeight));
    final modalWidth = math.min(media.size.width - 24, 520.0);

    return Center(
      child: Material(
        color: Colors.white,
        elevation: 12,
        shadowColor: Colors.black45,
        clipBehavior: Clip.antiAlias,
        borderRadius: BorderRadius.circular(16),
        child: SizedBox(
          width: modalWidth,
          height: modalHeight,
          child: Stack(
            children: [
              WebViewWidget(controller: _controller),
              if (_loading)
                const Positioned.fill(
                  child: ColoredBox(
                    color: Colors.white,
                    child: Center(
                      child: CircularProgressIndicator(
                        color: Color(0xFFFF9800),
                      ),
                    ),
                  ),
                ),
              if (_error != null)
                Positioned.fill(
                  child: ColoredBox(
                    color: Colors.white,
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              _error!,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 14,
                                color: Color(0xFF7F8C8D),
                              ),
                            ),
                            const SizedBox(height: 16),
                            OutlinedButton(
                              onPressed: () {
                                setState(() {
                                  _error = null;
                                  _loading = true;
                                });
                                _controller.loadRequest(_pageUri);
                              },
                              child: const Text('Повторить'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              Positioned(
                top: 6,
                right: 6,
                child: Material(
                  color: Colors.white,
                  shape: const CircleBorder(),
                  elevation: 3,
                  shadowColor: Colors.black26,
                  child: AppDialogCloseButton(
                    onPressed: () => _finish('cancelled'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
