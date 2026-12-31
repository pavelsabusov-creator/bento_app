import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../services/auth_service.dart';
import '../../services/auth_state.dart';
import '../../services/checkout_state.dart';
import '../../services/fcm_service.dart';
import '../main_shell.dart';
import 'login_screen.dart';
import 'register_screen.dart';

class SmsCodeScreen extends StatefulWidget {
  final String phone;
  final String method; // 'reverse_flash_call' | 'pass_call' | 'flash_call' | 'telegram_otp' | 'max_bot' | 'mts_id'
  final String requestId;
  final String deepLink; // для max_bot
  final String numberToCall; // для reverse_flash_call
  final int codeLength;
  final bool agree;

  const SmsCodeScreen({
    super.key,
    required this.phone,
    this.method = 'flash_call',
    this.requestId = '',
    this.deepLink = '',
    this.numberToCall = '',
    this.codeLength = 4,
    this.agree = false,
  });

  @override
  State<SmsCodeScreen> createState() => _SmsCodeScreenState();
}

class _SmsCodeScreenState extends State<SmsCodeScreen> {
  final _codeCtrl = TextEditingController();
  bool _loading = false;
  String _error = '';
  bool _awaitingCode = false; // mts_id: пришёл SMS-фолбэк → показываем ввод кода
  Timer? _pollTimer;
  int _pollCount = 0;

  bool get _isMax => widget.method == 'max_bot';
  bool get _isReverseCall => widget.method == 'reverse_flash_call';
  bool get _isPolling =>
      widget.method == 'reverse_flash_call' || widget.method == 'mts_id';
  bool get _showCodeInput => !_isPolling || _awaitingCode;

  String get _title {
    switch (widget.method) {
      case 'reverse_flash_call':
        return 'Вход по телефону';
      case 'flash_call':
        return 'Код из звонка';
      case 'pass_call':
        return 'Голосовой код';
      case 'telegram_otp':
        return 'Код из Telegram';
      case 'max_bot':
        return 'Код из MAX';
      case 'mts_id':
        return 'МТС ID';
      default:
        return 'Код из SMS';
    }
  }

  IconData get _icon {
    switch (widget.method) {
      case 'reverse_flash_call':
        return Icons.phone_forwarded;
      case 'flash_call':
        return Icons.phone_callback;
      case 'pass_call':
        return Icons.record_voice_over;
      case 'telegram_otp':
        return Icons.send;
      case 'max_bot':
        return Icons.chat_bubble;
      case 'mts_id':
        return Icons.sim_card;
      default:
        return Icons.sms;
    }
  }

  String get _hint {
    switch (widget.method) {
      case 'reverse_flash_call':
        return '📱 Позвоните на номер ${widget.numberToCall.isNotEmpty ? widget.numberToCall : '—'}.\nВход подтвердится автоматически.';
      case 'flash_call':
        return '📞 Вам поступит короткий звонок-сброс. Код — последние цифры входящего номера (трубку брать не нужно).';
      case 'pass_call':
        return '🔊 Вам позвонит робот и продиктует код.';
      case 'telegram_otp':
        return '✈️ Код придёт в Telegram-бота.';
      case 'max_bot':
        return '📨 Код придёт сообщением от бота в мессенджере MAX.\nЕсли не пришёл — проверьте чат с ботом.';
      case 'mts_id':
        return '📲 Подтвердите вход на SIM.\nЕсли не получится — придёт SMS с кодом.';
      default:
        return '📩 СМС могут приходить с задержкой и попадать в «Спам».';
    }
  }

  @override
  void initState() {
    super.initState();
    if (_isPolling) _startPolling();
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _codeCtrl.dispose();
    super.dispose();
  }

  void _startPolling() {
    _pollTimer?.cancel();
    _pollCount = 0;
    _pollTimer = Timer.periodic(const Duration(seconds: 2), (_) => _poll());
  }

  Future<void> _poll() async {
    _pollCount++;
    if (_pollCount > 75) {
      _pollTimer?.cancel();
      if (mounted) {
        setState(() => _error = 'Время подтверждения истекло. Попробуйте снова.');
      }
      return;
    }
    try {
      final data = await AuthService.verifyStatus(widget.requestId);
      if (!mounted) return;
      final st = (data['status']?.toString() ?? '').toLowerCase();
      if (st == 'verified') {
        _pollTimer?.cancel();
        await _confirmVerified();
      } else if (st == 'expired' || st == 'failed') {
        _pollTimer?.cancel();
        setState(() => _error = 'Подтверждение не удалось. Попробуйте снова.');
      } else if (data['awaiting_code'] == true || st == 'awaiting_code') {
        _pollTimer?.cancel();
        setState(() {
          _awaitingCode = true;
          _error = '';
        });
      }
    } catch (_) {
      // сеть моргнула — следующий тик
    }
  }

  Future<void> _confirmVerified() async {
    setState(() {
      _error = '';
      _loading = true;
    });
    try {
      final data = await AuthService.verifyCode(
        phone: widget.phone,
        code: '__verified__',
        requestId: widget.requestId,
      );
      if (!mounted) return;
      await _afterVerify(data);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openMax() async {
    final link = widget.deepLink.trim();
    if (link.isEmpty) return;
    final uri = Uri.parse(link);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri);
    }
  }

  Future<void> _callPhone() async {
    final raw = widget.numberToCall.trim();
    if (raw.isEmpty) return;
    final number = raw.replaceAll(RegExp(r'[^\d+]'), '');
    if (number.isEmpty) return;
    final uri = Uri(scheme: 'tel', path: number);
    try {
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri);
      }
    } catch (_) {}
  }

  Future<void> _verify() async {
    setState(() {
      _error = '';
      _loading = true;
    });
    try {
      final code = _codeCtrl.text.trim();
      if (code.length != widget.codeLength) {
        setState(() => _error = 'Введите ${widget.codeLength}-значный код');
        return;
      }
      final data = await AuthService.verifyCode(
        phone: widget.phone,
        code: code,
        requestId: widget.requestId,
      );
      if (!mounted) return;
      await _afterVerify(data);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _afterVerify(Map<String, dynamic> data) async {
    if (data['status'] != 'ok') {
      setState(() {
        _error = data['error']?.toString() ?? 'Неверный код';
        _codeCtrl.clear();
      });
      return;
    }

    // ⭐ Обновляем состояние авторизации и корзины сразу после входа,
    // чтобы корзина не показывала «Войдите в ЛК» у вошедшего клиента.
    try {
      final client = data['client'];
      if (client is Map && client.isNotEmpty) {
        context.read<AuthState>().setClient(Map<String, dynamic>.from(client));
      }
    } catch (e) {
      debugPrint('afterVerify: auth set error: $e');
    }
    try {
      final checkout = context.read<CheckoutState>();
      await checkout.reset();
      await checkout.init();
    } catch (e) {
      debugPrint('afterVerify: checkout reset error: $e');
    }

    // ⭐ FCM — в фоне, чтобы не висеть на устройствах без Google Play Services ⭐
    unawaited(FcmService.init(phone: widget.phone));

    if (!mounted) return;
    if (data['is_new_client'] == true) {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => RegisterScreen(
            phone: widget.phone,
            requestId: widget.requestId,
          ),
        ),
      );
    } else {
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(
          builder: (_) => MainShell(key: MainShell.shellKey),
        ),
        (_) => false,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(_title)),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 20),
            Icon(_icon, size: 80, color: const Color(0xFFFF9800)),
            const SizedBox(height: 24),
            if (_isReverseCall) ...[
              const Text(
                'Чтобы авторизоваться, нужно позвонить по номеру',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 15, color: Color(0xFF2C3E50), height: 1.4),
              ),
              const SizedBox(height: 10),
              InkWell(
                onTap: _callPhone,
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
                  child: Text(
                    widget.numberToCall.isNotEmpty ? widget.numberToCall : '—',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFFFF9800),
                      decoration: TextDecoration.underline,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              const Text(
                'и сбросить звонок. Вход подтвердится автоматически.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 14, color: Color(0xFF2C3E50), height: 1.4),
              ),
              const SizedBox(height: 16),
              if (!_awaitingCode)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Center(
                    child: CircularProgressIndicator(color: Color(0xFFFF9800)),
                  ),
                ),
            ] else ...[
              Text(
                _isPolling
                    ? 'Подтверждение для\n${widget.phone}'
                    : 'Код отправлен на\n${widget.phone}',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 16, color: Colors.grey),
              ),
              const SizedBox(height: 16),
              if (_isMax && widget.deepLink.isNotEmpty) ...[
                FilledButton(
                  onPressed: _openMax,
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFFFF9800),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  child: const Text('Открыть MAX'),
                ),
                const SizedBox(height: 16),
              ],
              if (_isPolling && !_awaitingCode) ...[
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Center(
                    child: CircularProgressIndicator(color: Color(0xFFFF9800)),
                  ),
                ),
                const SizedBox(height: 8),
              ],
            ],
            if (_showCodeInput) ...[
              TextField(
                controller: _codeCtrl,
                keyboardType: TextInputType.number,
                maxLength: widget.codeLength,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 28, letterSpacing: 12),
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(
                  labelText: 'Код',
                  hintText: '0000',
                  border: OutlineInputBorder(),
                  counterText: '',
                ),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _loading ? null : _verify,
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
                    : const Text('Войти', style: TextStyle(fontSize: 16)),
              ),
            ],
            const SizedBox(height: 12),
            TextButton(
              onPressed: () {
                Navigator.of(context).pushReplacement(
                  MaterialPageRoute(
                    builder: (_) => LoginScreen(
                      initialPhone: widget.phone,
                      initialAgree: widget.agree,
                      initialMethod: 'reverse_flash_call',
                    ),
                  ),
                );
              },
              child: const Text('← Выбрать другой способ'),
            ),
            if (!_isReverseCall) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFF8E1),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFFFCC80)),
                ),
                child: Text(
                  _awaitingCode
                      ? '📩 Пришло SMS с кодом. Введите его ниже.'
                      : _hint,
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFF856404),
                  ),
                ),
              ),
            ],
            if (_error.isNotEmpty) ...[
              const SizedBox(height: 16),
              Container(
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
              ),
            ],
          ],
        ),
      ),
    );
  }
}
