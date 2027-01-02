import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../config.dart';
import '../../services/auth_service.dart';
import '../../services/auth_state.dart';
import '../main_shell.dart';

class OAuthLoginScreen extends StatefulWidget {
  final String provider;

  const OAuthLoginScreen({super.key, required this.provider});

  @override
  State<OAuthLoginScreen> createState() => _OAuthLoginScreenState();
}

class _OAuthLoginScreenState extends State<OAuthLoginScreen> {
  late final WebViewController _controller;
  bool _loading = true;
  bool _hideWebView = false;
  bool _finishing = false;
  bool _sessionRequested = false;
  String? _channelSessionText;

  String get _baseUrl => AppConfig.bootstrapHost;
  bool get _isVk => widget.provider == 'vk';

  bool _isMobileSessionUrl(String url) {
    final uri = Uri.tryParse(url);
    return uri != null &&
        (uri.path == '/api/auth/mobile_session' ||
            uri.path == '/auth/mobile-complete');
  }

  @override
  void initState() {
    super.initState();
    final startUrl =
        '$_baseUrl/auth/${widget.provider}?next=${Uri.encodeQueryComponent('/api/auth/mobile_finish')}';
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..addJavaScriptChannel(
        'BentoAuthSession',
        onMessageReceived: (message) {
          final text = message.message.trim();
          if (text.isNotEmpty) _channelSessionText = text;
        },
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (request) {
            final uri = Uri.tryParse(request.url);
            if (mounted &&
                uri != null &&
                uri.path == '/auth/mobile-complete' &&
                !_finishing) {
              final params = Uri.splitQueryString(uri.fragment);
              final hasCookie =
                  (params['session_cookie'] ?? '').trim().isNotEmpty;
              if (hasCookie) {
                setState(() {
                  _loading = true;
                  _hideWebView = true;
                });
                Future.microtask(() => _consumeMobileComplete(uri));
                return NavigationDecision.prevent;
              }
            }
            if (mounted && _isMobileSessionUrl(request.url)) {
              // Служебная страница завершения входа не должна мелькать в WebView.
              setState(() {
                _loading = true;
                _hideWebView = true;
              });
            }
            return NavigationDecision.navigate;
          },
          onPageStarted: (url) {
            if (!mounted) return;
            final isSession = _isMobileSessionUrl(url);
            setState(() {
              _loading = true;
              _hideWebView = isSession || _hideWebView;
            });
          },
          onPageFinished: (url) async {
            if (!mounted) return;
            // Сначала снимаем только спиннер, но оставляем белую заглушку,
            // пока не прочитаем сессию. Так сохраняется прежний рабочий порядок
            // обработки страницы и не виден JSON.
            setState(() => _loading = false);
            await _handleUrl(url);
          },
          onWebResourceError: (e) {
            if (mounted) {
              setState(() {
                _loading = false;
                _hideWebView = false;
              });
            }
            if (e.isForMainFrame == true) {
              _finishWithError('Не удалось загрузить страницу входа');
            }
          },
        ),
      )
      ..loadRequest(Uri.parse(startUrl));
  }

  Future<void> _handleUrl(String url) async {
    if (_finishing) return;
    final uri = Uri.tryParse(url);
    if (uri == null) return;

    final oauthError = uri.queryParameters['oauth_error'];
    if (oauthError != null && oauthError.trim().isNotEmpty) {
      _finishWithError(oauthError.trim());
      return;
    }

    if (uri.path == '/auth/mobile-complete') {
      await _consumeMobileComplete(uri);
      return;
    }

    if (uri.path == '/api/auth/mobile_session') {
      await _consumeMobileSession();
      return;
    }

    if ((uri.path == '/profile' || uri.path == '/') && !_sessionRequested) {
      _sessionRequested = true;
      if (mounted) {
        setState(() {
          _loading = true;
          _hideWebView = true;
        });
      }
      await _controller
          .loadRequest(Uri.parse('$_baseUrl/api/auth/mobile_session'));
    }
  }

  String _decodeJsString(dynamic raw) {
    var text = raw.toString();
    if (text == 'null' || text == 'undefined') return '';
    if (text.startsWith('"') && text.endsWith('"')) {
      try {
        final decoded = jsonDecode(text);
        if (decoded is String) return decoded;
      } catch (_) {}
    }
    return text;
  }

  Map<String, dynamic>? _parseSessionJson(String text) {
    if (text.trim().isEmpty) return null;
    dynamic decoded;
    try {
      decoded = jsonDecode(text);
    } catch (_) {
      // Иногда WebView может обернуть JSON в лишний текст/разметку.
      final start = text.indexOf('{');
      final end = text.lastIndexOf('}');
      if (start >= 0 && end > start) {
        try {
          decoded = jsonDecode(text.substring(start, end + 1));
        } catch (_) {}
      }
    }
    if (decoded is Map) return Map<String, dynamic>.from(decoded);
    return null;
  }

  Future<String> _readSessionBody() async {
    const js = "(function(){try{var b=document.body;"
        "return (b && (b.innerText && b.innerText.trim() ? b.innerText : (b.textContent||'')))"
        " || (document.documentElement && document.documentElement.textContent) || '';"
        "}catch(e){return '';}})()";
    for (var attempt = 0; attempt < 24; attempt++) {
      final channelText = (_channelSessionText ?? '').trim();
      if (channelText.isNotEmpty) return channelText;
      try {
        final raw = await _controller.runJavaScriptReturningResult(js);
        final text = _decodeJsString(raw);
        if (text.trim().isNotEmpty) return text;
      } catch (e) {
        debugPrint('OAuth session JS read error: $e');
      }
      await Future.delayed(const Duration(milliseconds: 150));
    }
    return (_channelSessionText ?? '').trim();
  }

  Future<void> _consumeMobileComplete(Uri uri) async {
    if (_finishing) return;
    _finishing = true;
    try {
      final params = Uri.splitQueryString(uri.fragment);
      var cookie = (params['session_cookie'] ?? '').trim();
      var phone = (params['phone'] ?? '').trim();

      // Резерв: если fragment не дошёл, читаем HTML-страницу завершения входа.
      if (cookie.isEmpty) {
        final text = await _readSessionBody();
        final data = _parseSessionJson(text);
        if (data != null && data['is_authenticated'] == true) {
          cookie = (data['session_cookie'] ?? '').toString().trim();
          if (phone.isEmpty) {
            phone = (data['phone'] ?? '').toString().trim();
          }
        }
      }

      if (cookie.isEmpty) {
        _popWithError('Сервер не передал сессию входа');
        return;
      }

      await AppConfig.saveSessionCookie(cookie);
      if (phone.isNotEmpty) await AppConfig.saveClientPhone(phone);

      final me = await AuthService.checkMe();
      if (!mounted) return;
      if (me == null) {
        _popWithError('Не удалось получить профиль клиента');
        return;
      }

      _applyClientInBackground(me);
      if (!mounted) return;
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => MainShell(key: MainShell.shellKey)),
        (route) => false,
      );
    } catch (e) {
      debugPrint('OAuth mobile complete error: $e');
      _popWithError('Не удалось завершить вход');
    }
  }

  Future<void> _consumeMobileSession() async {
    if (_finishing) return;
    _finishing = true;
    try {
      final text = await _readSessionBody();
      final data = _parseSessionJson(text);
      if (data == null || data['is_authenticated'] != true) {
        _popWithError('Не удалось подтвердить вход');
        return;
      }

      final cookie = (data['session_cookie'] ?? '').toString();
      if (cookie.isEmpty) {
        _popWithError('Сервер не передал сессию входа');
        return;
      }

      await AppConfig.saveSessionCookie(cookie);
      final phone = (data['phone'] ?? '').toString();
      if (phone.isNotEmpty) await AppConfig.saveClientPhone(phone);

      final me = await AuthService.checkMe();
      if (!mounted) return;
      if (me == null) {
        _popWithError('Не удалось получить профиль клиента');
        return;
      }

      _applyClientInBackground(me);
      if (!mounted) return;
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => MainShell(key: MainShell.shellKey)),
        (route) => false,
      );
    } catch (e) {
      debugPrint('OAuth secure login error: $e');
      _popWithError('Не удалось завершить вход');
    }
  }

  /// FCM и напоминания запускаются в фоне: на устройствах без Google Play
  /// Services получение push-токена может затянуться и не должно блокировать вход.
  void _applyClientInBackground(Map<String, dynamic> me) {
    try {
      unawaited(
        context.read<AuthState>().setClient(Map<String, dynamic>.from(me)).catchError((e) {
          debugPrint('OAuth setClient background error: $e');
        }),
      );
    } catch (e) {
      debugPrint('OAuth setClient start error: $e');
    }
  }

  void _finishWithError(String message) {
    if (_finishing) return;
    _finishing = true;
    _popWithError(message);
  }

  void _popWithError(String message) {
    if (!mounted) return;
    Navigator.of(context).pop(message);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_isVk ? 'Вход через VK ID' : 'Вход через Яндекс ID'),
        backgroundColor: const Color(0xFFFF9800),
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            icon: const Icon(Icons.close),
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      ),
      body: Stack(
        children: [
          WebViewWidget(controller: _controller),
          if (_loading || _hideWebView)
            Positioned.fill(
              child: ColoredBox(
                color: _hideWebView ? Colors.white : Colors.transparent,
                child: const Center(
                  child: CircularProgressIndicator(color: Color(0xFFFF9800)),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
