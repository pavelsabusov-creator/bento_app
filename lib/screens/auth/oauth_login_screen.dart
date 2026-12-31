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
  bool _finishing = false;
  bool _sessionRequested = false;

  String get _baseUrl => AppConfig.bootstrapHost;
  bool get _isVk => widget.provider == 'vk';

  @override
  void initState() {
    super.initState();
    final startUrl =
        '$_baseUrl/auth/${widget.provider}?next=${Uri.encodeQueryComponent('/api/auth/mobile_session')}';
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageStarted: (_) {
            if (mounted) setState(() => _loading = true);
          },
          onPageFinished: (url) async {
            if (mounted) setState(() => _loading = false);
            await _handleUrl(url);
          },
          onWebResourceError: (e) {
            if (mounted) setState(() => _loading = false);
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

    if (uri.path == '/api/auth/mobile_session') {
      await _consumeMobileSession();
      return;
    }

    if ((uri.path == '/profile' || uri.path == '/') && !_sessionRequested) {
      _sessionRequested = true;
      await _controller
          .loadRequest(Uri.parse('$_baseUrl/api/auth/mobile_session'));
    }
  }

  Future<void> _consumeMobileSession() async {
    if (_finishing) return;
    _finishing = true;
    try {
      final raw = await _controller
          .runJavaScriptReturningResult('document.body.innerText');
      var text = raw.toString();
      if (text.startsWith('"') && text.endsWith('"')) {
        try {
          final decoded = jsonDecode(text);
          if (decoded is String) text = decoded;
        } catch (_) {}
      }

      final data = jsonDecode(text);
      if (data is! Map || data['is_authenticated'] != true) {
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

      context.read<AuthState>().setClient(Map<String, dynamic>.from(me));
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => MainShell(key: MainShell.shellKey)),
        (route) => false,
      );
    } catch (_) {
      _popWithError('Не удалось завершить вход');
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
          if (_loading)
            const Center(
              child: CircularProgressIndicator(color: Color(0xFFFF9800)),
            ),
        ],
      ),
    );
  }
}
