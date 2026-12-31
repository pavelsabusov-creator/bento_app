import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/auth_service.dart';
import '../web_view_screen.dart';
import 'oauth_login_screen.dart';
import 'sms_code_screen.dart';

// ⭐ бэнто.рф = xn--90aydp7c.xn--p1ai (punycode) ⭐
const String _privacyUrl = 'https://xn--90aydp7c.xn--p1ai/privacy';
const String _termsUrl = 'https://xn--90aydp7c.xn--p1ai/terms';

class LoginScreen extends StatefulWidget {
  final String initialPhone;
  final bool initialAgree;

  const LoginScreen({super.key, this.initialPhone = '', this.initialAgree = false});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _phoneCtrl = TextEditingController();
  bool _loading = false;
  bool _agree = false;
  String _error = '';
  String _method = 'flash_call'; // 'reverse_flash_call' | 'flash_call'

  @override
  void initState() {
    super.initState();
    final p = widget.initialPhone.replaceAll(RegExp(r'\D'), '');
    if (p.length == 11 && p.startsWith('7')) {
      _phoneCtrl.text = p.substring(1);
    } else if (p.length == 10) {
      _phoneCtrl.text = p;
    }
    _agree = widget.initialAgree;
  }

  @override
  void dispose() {
    _phoneCtrl.dispose();
    super.dispose();
  }

  String _digits(String s) => s.replaceAll(RegExp(r'\D'), '');

  String _normalizePhone(String raw) {
    var val = _digits(raw);
    if (val.length > 10) val = val.substring(0, 10);
    if (val.isEmpty) return '';
    return '+7$val';
  }

  void _openLegal(String title, String url) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => WebViewScreen(title: title, url: url),
      ),
    );
  }

  Future<void> _sendCode() async {
    if (!_agree) {
      setState(() => _error =
      'Необходимо принять Политику конфиденциальности и Пользовательское соглашение');
      return;
    }

    setState(() {
      _error = '';
      _loading = true;
    });
    try {
      final raw = _phoneCtrl.text.trim();
      final digits = _digits(raw);
      if (digits.length != 10) {
        setState(() => _error = 'Введите 10 цифр номера (без +7)');
        return;
      }

      final normalized = _normalizePhone(raw);

      final data = await AuthService.sendCode(normalized, method: _method);
      if (!mounted) return;

      if (data['status'] == 'ok') {
        final phone = data['phone']?.toString() ?? normalized;
        final method = data['method']?.toString() ?? _method;
        final requestId = data['request_id']?.toString() ?? '';
        final deepLink = data['deep_link']?.toString() ?? '';
        final numberToCall = data['number_to_call']?.toString() ?? '';
        final codeLength =
            int.tryParse(data['code_length']?.toString() ?? '') ?? 4;

        Navigator.of(context).pushReplacement(
          MaterialPageRoute(
            builder: (_) => SmsCodeScreen(
              phone: phone,
              method: method,
              requestId: requestId,
              deepLink: deepLink,
              numberToCall: numberToCall,
              codeLength: codeLength,
              agree: _agree,
            ),
          ),
        );
      } else {
        setState(() =>
        _error = data['error']?.toString() ?? 'Ошибка отправки кода');
      }
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _startOAuth(String provider) async {
    if (!_agree) {
      setState(() => _error =
          'Необходимо принять Политику конфиденциальности и Пользовательское соглашение');
      return;
    }
    if (_loading) return;
    setState(() {
      _error = '';
      _loading = true;
    });
    String? result;
    try {
      result = await Navigator.of(context).push<String>(
        MaterialPageRoute(
          builder: (_) => OAuthLoginScreen(provider: provider),
        ),
      );
    } catch (e) {
      result = e.toString();
    } finally {
      if (mounted) setState(() => _loading = false);
    }
    if (!mounted) return;
    if (result != null && result.isNotEmpty) {
      setState(() => _error = result!);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(result)),
      );
    }
  }

  Widget _oauthButton({
    required String label,
    required String badge,
    required Color color,
    required VoidCallback? onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: OutlinedButton(
        onPressed: onTap,
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
          backgroundColor: Colors.white,
          side: BorderSide(color: color.withValues(alpha: 0.35)),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 28,
              height: 28,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                badge,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                label,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF2C3E50),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _methodButton({
    required String value,
    required IconData icon,
    required String title,
    required String subtitle,
  }) {
    final active = _method == value;
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: _loading ? null : () => setState(() => _method = value),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        margin: const EdgeInsets.only(bottom: 8),
        decoration: BoxDecoration(
          color: active ? const Color(0xFFFFF3E0) : Colors.white,
          border: Border.all(
            color: active ? const Color(0xFFFF9800) : const Color(0xFFECF0F1),
            width: 2,
          ),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          children: [
            Icon(icon, color: active ? const Color(0xFFE65100) : Colors.grey),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                      color: active
                          ? const Color(0xFFE65100)
                          : const Color(0xFF2C3E50),
                    ),
                  ),
                  Text(
                    subtitle,
                    style: const TextStyle(fontSize: 11, color: Colors.grey),
                  ),
                ],
              ),
            ),
            if (active)
              const Icon(Icons.check_circle, color: Color(0xFFFF9800)),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Вход в Bento')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 12),
            const Icon(Icons.lunch_dining, size: 64, color: Color(0xFFFF9800)),
            const SizedBox(height: 16),
            const Text(
              'Вход через',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: Color(0xFF2C3E50),
              ),
            ),
            const SizedBox(height: 10),
            _oauthButton(
              label: 'Войти через VK ID',
              badge: 'VK',
              color: const Color(0xFF0077FF),
              onTap: _loading ? null : () => _startOAuth('vk'),
            ),
            _oauthButton(
              label: 'Войти через Яндекс ID',
              badge: 'Я',
              color: const Color(0xFFFC3F1D),
              onTap: _loading ? null : () => _startOAuth('yandex'),
            ),
            const SizedBox(height: 12),
            const Row(
              children: [
                Expanded(child: Divider()),
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: 8),
                  child: Text(
                    'Или по телефону',
                    style: TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                ),
                Expanded(child: Divider()),
              ],
            ),
            const SizedBox(height: 12),
            const Text(
              'Введите номер телефона',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            const Text(
              '10 цифр, без +7',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: Colors.grey),
            ),
            const SizedBox(height: 16),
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
            const SizedBox(height: 16),
            const Text(
              'Выберите способ подтверждения',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: Color(0xFF2C3E50),
              ),
            ),
            const SizedBox(height: 10),
            _methodButton(
              value: 'reverse_flash_call',
              icon: Icons.phone_forwarded,
              title: 'Обратный флеш-звонок',
              subtitle: 'Позвоните на указанный номер',
            ),
            _methodButton(
              value: 'flash_call',
              icon: Icons.phone_callback,
              title: 'Флеш-звонок',
              subtitle: 'Код — последние цифры входящего номера',
            ),
            const SizedBox(height: 4),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Checkbox(
                  value: _agree,
                  activeColor: const Color(0xFFFF9800),
                  onChanged: _loading
                      ? null
                      : (v) => setState(() => _agree = v ?? false),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Wrap(
                      children: [
                        const Text('Я принимаю ',
                            style: TextStyle(fontSize: 12, color: Colors.grey)),
                        GestureDetector(
                          onTap: () => _openLegal(
                              'Политика конфиденциальности', _privacyUrl),
                          child: const Text(
                            'Политику конфиденциальности',
                            style: TextStyle(
                              fontSize: 12,
                              color: Color(0xFFFF9800),
                              decoration: TextDecoration.underline,
                            ),
                          ),
                        ),
                        const Text(' и ',
                            style: TextStyle(fontSize: 12, color: Colors.grey)),
                        GestureDetector(
                          onTap: () => _openLegal(
                              'Пользовательское соглашение', _termsUrl),
                          child: const Text(
                            'Пользовательское соглашение',
                            style: TextStyle(
                              fontSize: 12,
                              color: Color(0xFFFF9800),
                              decoration: TextDecoration.underline,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            FilledButton(
              onPressed: _loading ? null : _sendCode,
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
                  : const Text('Получить код', style: TextStyle(fontSize: 16)),
            ),
            if (_error.isNotEmpty) ...[
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.red.shade50,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.red),
                ),
                child:
                Text(_error, style: TextStyle(color: Colors.red.shade900)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
