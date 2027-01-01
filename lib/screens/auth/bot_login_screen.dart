import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../services/auth_service.dart';
import '../../services/auth_state.dart';
import '../main_shell.dart';

class BotLoginScreen extends StatefulWidget {
  final String provider; // 'max'

  const BotLoginScreen({super.key, required this.provider});

  @override
  State<BotLoginScreen> createState() => _BotLoginScreenState();
}

class _BotLoginScreenState extends State<BotLoginScreen>
    with WidgetsBindingObserver {
  final _phoneCtrl = TextEditingController();

  Timer? _pollTimer;
  bool _checking = false;
  bool _loading = false;
  bool _finishing = false;
  String _step = 'starting'; // starting | phone | wait
  bool _phoneAfterBotStart = false;
  String _loginId = '';
  String _deepLink = '';
  String _phone = '';
  String _error = '';
  String _hint = '';

  String get _label => widget.provider == 'max' ? 'MAX' : 'MAX';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _startMaxAuto();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pollTimer?.cancel();
    _phoneCtrl.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        _step == 'wait' &&
        _loginId.isNotEmpty) {
      _checkStatus();
    }
  }

  String _digits(String s) => s.replaceAll(RegExp(r'\D'), '');

  String _toMaxAppLink(String link) {
    final uri = Uri.tryParse(link.trim());
    if (uri == null) return '';
    final host = uri.host.toLowerCase();
    if ((uri.scheme == 'https' || uri.scheme == 'http') &&
        (host == 'max.ru' || host.endsWith('.max.ru'))) {
      return uri.replace(scheme: 'max').toString();
    }
    return '';
  }

  Future<bool> _openExternal(String link) async {
    final raw = link.trim();
    final uri = Uri.tryParse(raw);
    if (uri == null) return false;

    // На мобильных сначала пробуем открыть MAX его схемой max://max.ru/...
    // Официальная HTTPS-ссылка остаётся запасным вариантом.
    if (Platform.isAndroid || Platform.isIOS) {
      final appLink = _toMaxAppLink(raw);
      final appUri = appLink.isNotEmpty ? Uri.tryParse(appLink) : null;
      if (appUri != null) {
        try {
          if (await launchUrl(appUri, mode: LaunchMode.externalApplication)) {
            return true;
          }
        } catch (_) {}
      }
    }

    try {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      return false;
    }
  }

  Future<void> _startMaxAuto() async {
    if (_loading || _finishing) return;
    setState(() {
      _loading = true;
      _error = '';
      _step = 'starting';
    });
    try {
      final data = await AuthService.startBotLogin(widget.provider);
      if (!mounted) return;
      final loginId = data['login_id']?.toString() ?? '';
      final deepLink = data['deep_link']?.toString() ?? '';
      if (data['status'] != 'ok' || loginId.isEmpty || deepLink.isEmpty) {
        setState(() {
          _error = data['error']?.toString() ?? 'Не удалось начать вход';
          _step = 'phone';
        });
        return;
      }

      _loginId = loginId;
      _deepLink = deepLink;
      _phone = '';
      _phoneAfterBotStart = false;

      setState(() {
        _step = 'wait';
        _hint = 'Открываем MAX…';
        _loading = false;
      });

      // Не проверяем max:// — на Android/iOS эта проверка даёт ложное
      // «приложение не найдено». Открываем официальный https-диплинк MAX.
      final opened = await _openExternal(_deepLink);
      if (!mounted) return;
      if (!opened) {
        setState(() {
          _step = 'phone';
          _error = 'Не удалось открыть MAX. Введите номер телефона.';
          _hint = '';
        });
        return;
      }
      setState(() {
        _hint = 'Запустите бота в MAX — вход подтвердится автоматически.';
      });
      _startPolling();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _step = 'phone';
      });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _submitPhone() async {
    if (_loading) return;
    FocusScope.of(context).unfocus();
    final digits = _digits(_phoneCtrl.text);
    if (digits.length != 10) {
      setState(() => _error = 'Введите 10 цифр номера (без +7)');
      return;
    }
    final normalized = '+7$digits';
    setState(() {
      _loading = true;
      _error = '';
    });
    try {
      if (_phoneAfterBotStart && _loginId.isNotEmpty) {
        final data = await AuthService.botLoginSendPhone(
          loginId: _loginId,
          phone: normalized,
        );
        if (!mounted) return;
        if (data['status'] == 'ok') {
          setState(() {
            _phone = data['phone']?.toString() ?? normalized;
            _step = 'wait';
            _hint = 'Код отправлен в чат MAX. Подтверждаем вход…';
          });
          _startPolling();
        } else {
          setState(() {
            _error = data['error']?.toString() ?? 'Не удалось отправить код';
          });
        }
        return;
      }

      final data = await AuthService.startBotLogin(
        widget.provider,
        phone: normalized,
      );
      if (!mounted) return;
      if (data['status'] == 'ok' &&
          (data['login_id']?.toString() ?? '').isNotEmpty &&
          (data['deep_link']?.toString() ?? '').isNotEmpty) {
        setState(() {
          _loginId = data['login_id'].toString();
          _deepLink = data['deep_link'].toString();
          _phone = data['phone']?.toString() ?? normalized;
          _step = 'wait';
          _hint = 'Откройте MAX, запустите бота и нажмите «Получить код».';
        });
        _startPolling();
        await _openExternal(_deepLink);
      } else {
        setState(() {
          _error = data['error']?.toString() ?? 'Не удалось начать вход';
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _startPolling() {
    _pollTimer?.cancel();
    _checkStatus();
    _pollTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      _checkStatus();
    });
  }

  Future<void> _checkStatus() async {
    if (_checking || _finishing || _loginId.isEmpty) return;
    _checking = true;
    try {
      final data = await AuthService.botLoginStatus(
        _loginId,
        includeCode: true,
      );
      if (!mounted) return;
      final status = data['status']?.toString() ?? '';
      if (status == 'ok') {
        _pollTimer?.cancel();
        _pollTimer = null;
        await _finishLogin();
      } else if (status == 'phone_ready') {
        if (_step != 'wait') return;
        setState(() {
          _hint = 'Номер передан в MAX. Нажмите «Получить код» в чате бота.';
        });
      } else if (status == 'code_sent') {
        final code = data['code']?.toString() ?? '';
        if (code.length == 4) {
          _pollTimer?.cancel();
          _pollTimer = null;
          await _autoVerify(code);
        } else if (_step == 'wait') {
          setState(() {
            _hint =
                'Код отправлен в чат MAX. Вернитесь в приложение после сообщения бота.';
          });
        }
      } else if (status == 'need_phone') {
        _pollTimer?.cancel();
        _pollTimer = null;
        if (!mounted) return;
        setState(() {
          _step = 'phone';
          _phoneAfterBotStart = true;
          _hint = 'Введите номер телефона — код придёт в чат MAX.';
          _error = '';
        });
      } else if (status == 'error') {
        _pollTimer?.cancel();
        _pollTimer = null;
        setState(() {
          _error = data['error']?.toString() ?? 'Ссылка устарела';
        });
      }
    } catch (_) {
      // сеть моргнула — следующий тик
    } finally {
      _checking = false;
    }
  }

  Future<void> _autoVerify(String code) async {
    if (_loading || _finishing) return;
    setState(() {
      _loading = true;
      _error = '';
    });
    try {
      final data = await AuthService.botLoginVerify(
        loginId: _loginId,
        code: code,
      );
      if (!mounted) return;
      if (data['status'] == 'ok') {
        await _finishLogin();
      } else {
        setState(() {
          _error = data['error']?.toString() ?? 'Неверный код';
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openBot() async {
    if (_deepLink.trim().isEmpty) return;
    final ok = await _openExternal(_deepLink);
    if (!ok && mounted) {
      setState(() => _error = 'Не удалось открыть $_label');
    }
  }

  Future<void> _finishLogin() async {
    if (_finishing) return;
    _finishing = true;
    _pollTimer?.cancel();
    _pollTimer = null;
    try {
      final me = await AuthService.checkMe();
      if (!mounted) return;
      if (me == null) {
        _finishing = false;
        setState(() => _error = 'Не удалось получить профиль клиента');
        return;
      }
      context.read<AuthState>().setClient(Map<String, dynamic>.from(me));
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => MainShell(key: MainShell.shellKey)),
        (route) => false,
      );
    } catch (e) {
      if (mounted) {
        _finishing = false;
        setState(() => _error = 'Не удалось завершить вход');
      }
    }
  }

  Widget _errorBox() {
    if (_error.isEmpty) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.only(top: 16),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.red.shade50,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.red),
      ),
      child: Text(
        _error,
        style: TextStyle(color: Colors.red.shade900),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Вход через MAX'),
        backgroundColor: const Color(0xFFFF9800),
        foregroundColor: Colors.white,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 12),
            const Icon(Icons.chat_bubble_outline,
                size: 64, color: Color(0xFF0A84FF)),
            const SizedBox(height: 16),
            if (_step == 'starting') ...[
              const Text(
                'Открываем MAX…',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 18),
              const Center(
                child: CircularProgressIndicator(color: Color(0xFFFF9800)),
              ),
            ] else if (_step == 'phone') ...[
              const Text(
                'Вход через MAX',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 6),
              Text(
                _hint.isNotEmpty
                    ? _hint
                    : (_phoneAfterBotStart
                        ? 'Введите номер телефона — код придёт в чат MAX.'
                        : 'Введите номер телефона — он будет передан в MAX.'),
                textAlign: TextAlign.center,
                style:
                    const TextStyle(fontSize: 13, color: Colors.grey, height: 1.35),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _phoneCtrl,
                keyboardType: TextInputType.phone,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(10),
                ],
                decoration: const InputDecoration(
                  labelText: 'Телефон',
                  hintText: '999 123-45-67',
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.phone),
                  prefixText: '+7 ',
                  prefixStyle: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFFFF9800),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              FilledButton(
                onPressed: _loading ? null : _submitPhone,
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFFFF9800),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                ),
                child: _loading
                    ? const SizedBox(
                        height: 20,
                        width: 20,
                        child: CircularProgressIndicator(
                          color: Colors.white,
                          strokeWidth: 2,
                        ),
                      )
                    : const Text('Продолжить'),
              ),
            ] else ...[
              Text(
                _phone.isNotEmpty
                    ? 'Номер $_phone передан в MAX.'
                    : 'Открываем MAX…',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                _hint,
                textAlign: TextAlign.center,
                style:
                    const TextStyle(fontSize: 13, color: Colors.grey, height: 1.35),
              ),
              const SizedBox(height: 20),
              FilledButton(
                onPressed: _loading || _deepLink.isEmpty ? null : _openBot,
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFFFF9800),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 15),
                ),
                child: const Text('Открыть MAX'),
              ),
              const SizedBox(height: 16),
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Center(
                  child: CircularProgressIndicator(color: Color(0xFFFF9800)),
                ),
              ),
            ],
            _errorBox(),
            const SizedBox(height: 8),
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('← Выбрать другой способ'),
            ),
          ],
        ),
      ),
    );
  }
}
