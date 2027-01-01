import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/auth_service.dart';
import 'sms_code_screen.dart';

class PhoneLoginScreen extends StatefulWidget {
  final String initialPhone;

  const PhoneLoginScreen({super.key, this.initialPhone = ''});

  @override
  State<PhoneLoginScreen> createState() => _PhoneLoginScreenState();
}

class _PhoneLoginScreenState extends State<PhoneLoginScreen> {
  final _phoneCtrl = TextEditingController();
  bool _loading = false;
  String _error = '';

  @override
  void initState() {
    super.initState();
    final p = widget.initialPhone.replaceAll(RegExp(r'\D'), '');
    if (p.length == 11 && p.startsWith('7')) {
      _phoneCtrl.text = p.substring(1);
    } else if (p.length == 10) {
      _phoneCtrl.text = p;
    }
  }

  @override
  void dispose() {
    _phoneCtrl.dispose();
    super.dispose();
  }

  String _digits(String s) => s.replaceAll(RegExp(r'\D'), '');

  Future<void> _sendCode() async {
    setState(() {
      _error = '';
      _loading = true;
    });
    try {
      final digits = _digits(_phoneCtrl.text);
      if (digits.length != 10) {
        setState(() => _error = 'Введите 10 цифр номера (без +7)');
        return;
      }

      final normalized = '+7$digits';
      final data = await AuthService.sendCode(
        normalized,
        method: 'reverse_flash_call',
      );
      if (!mounted) return;

      if (data['status'] == 'ok') {
        final phone = data['phone']?.toString() ?? normalized;
        final method = data['method']?.toString() ?? 'reverse_flash_call';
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
              agree: true,
            ),
          ),
        );
      } else {
        setState(() =>
            _error = data['error']?.toString() ?? 'Ошибка отправки кода');
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Вход по телефону')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 20),
            const Icon(Icons.phone_android, size: 64, color: Color(0xFFFF9800)),
            const SizedBox(height: 16),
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
            const SizedBox(height: 12),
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
                  : const Text(
                      'Продолжить',
                      style: TextStyle(fontSize: 16),
                    ),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: _loading ? null : () => Navigator.of(context).pop(),
              child: const Text('← Выбрать другой способ'),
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
