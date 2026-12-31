import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/auth_service.dart';
import '../web_view_screen.dart';
import 'oauth_login_screen.dart';
import 'sms_code_screen.dart';

const String _privacyUrl = 'https://aero51.ru/privacy';
const String _termsUrl = 'https://aero51.ru/terms';

class LoginScreen extends StatefulWidget {
  final String initialPhone;
  final bool initialAgree;
  final String initialMethod;
  final bool openPhoneMethodDialog;

  const LoginScreen({
    super.key,
    this.initialPhone = '',
    this.initialAgree = false,
    this.initialMethod = 'flash_call',
    this.openPhoneMethodDialog = false,
  });

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _phoneCtrl = TextEditingController();
  bool _loading = false;
  bool _showPhoneForm = false;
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
    if (widget.initialMethod == 'reverse_flash_call' ||
        widget.initialMethod == 'flash_call') {
      _method = widget.initialMethod;
    }
    _showPhoneForm = widget.openPhoneMethodDialog;
    if (widget.openPhoneMethodDialog) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _openMethodDialogFromBack();
      });
    }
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

  String _methodTitle(String value) =>
      value == 'reverse_flash_call' ? 'Обратный флеш-звонок' : 'Флеш-звонок';

  String _methodDescription(String value) => value == 'reverse_flash_call'
      ? 'Позвоните на указанный номер — вход подтвердится автоматически, код вводить не нужно.'
      : 'Поступит короткий звонок-сброс. Код — последние 4 цифры входящего номера, трубку брать не нужно.';

  void _openLegal(String title, String url) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => WebViewScreen(title: title, url: url),
      ),
    );
  }

  Future<void> _sendCode() async {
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
              agree: true,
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

  Future<void> _onOAuthTap(String provider) async {
    if (_loading) return;
    final accepted = await _showLegalAcceptDialog(
      title: provider == 'vk' ? 'Вход через VK ID' : 'Вход через Яндекс ID',
    );
    if (accepted == true && mounted) {
      await _startOAuth(provider);
    }
  }

  Future<void> _onPhoneLoginTap() async {
    if (_loading) return;
    final selected = await _showPhoneMethodDialog();
    if (!mounted || selected == null) return;
    setState(() {
      _method = selected;
      _showPhoneForm = true;
      _error = '';
    });
  }

  Future<void> _openMethodDialogFromBack() async {
    if (_loading) return;
    final selected = await _showPhoneMethodDialog(prechecked: true);
    if (!mounted || selected == null) return;
    setState(() {
      _method = selected;
      _showPhoneForm = true;
      _error = '';
    });
  }

  Widget _legalAcceptance({
    required bool accepted,
    required ValueChanged<bool?> onChanged,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Checkbox(
          value: accepted,
          activeColor: const Color(0xFFFF9800),
          onChanged: _loading ? null : onChanged,
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const Text(
                  'Я принимаю ',
                  style: TextStyle(fontSize: 12, color: Colors.grey),
                ),
                GestureDetector(
                  onTap: () => _openLegal(
                    'Политика конфиденциальности',
                    _privacyUrl,
                  ),
                  child: const Text(
                    'Политику конфиденциальности',
                    style: TextStyle(
                      fontSize: 12,
                      color: Color(0xFFFF9800),
                      decoration: TextDecoration.underline,
                    ),
                  ),
                ),
                const Text(
                  ' и ',
                  style: TextStyle(fontSize: 12, color: Colors.grey),
                ),
                GestureDetector(
                  onTap: () => _openLegal(
                    'Пользовательское соглашение',
                    _termsUrl,
                  ),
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
    );
  }

  Future<bool?> _showLegalAcceptDialog({required String title}) {
    bool accepted = false;
    return showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setLocalState) => AlertDialog(
          title: Text(title),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Перед продолжением нужно принять Политику конфиденциальности и Пользовательское соглашение.',
                  style: TextStyle(fontSize: 14, height: 1.35),
                ),
                const SizedBox(height: 8),
                _legalAcceptance(
                  accepted: accepted,
                  onChanged: (v) => setLocalState(() => accepted = v ?? false),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Отмена'),
            ),
            FilledButton(
              onPressed: accepted
                  ? () => Navigator.of(dialogContext).pop(true)
                  : null,
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFFF9800),
                foregroundColor: Colors.white,
              ),
              child: const Text('Продолжить'),
            ),
          ],
        ),
      ),
    );
  }

  Future<String?> _showPhoneMethodDialog({bool prechecked = false}) {
    String selected = _method;
    bool accepted = prechecked;
    return showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setLocalState) => AlertDialog(
          title: const Text('Вход по телефону'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Выберите способ подтверждения',
                  style: TextStyle(fontSize: 12, color: Colors.grey),
                ),
                const SizedBox(height: 8),
                _methodOption(
                  icon: Icons.phone_forwarded,
                  title: 'Обратный флеш-звонок',
                  subtitle: 'Позвоните на указанный номер',
                  selected: selected == 'reverse_flash_call',
                  onTap: () => setLocalState(
                    () => selected = 'reverse_flash_call',
                  ),
                ),
                _methodOption(
                  icon: Icons.phone_callback,
                  title: 'Флеш-звонок',
                  subtitle: 'Код — последние цифры входящего номера',
                  selected: selected == 'flash_call',
                  onTap: () => setLocalState(() => selected = 'flash_call'),
                ),
                const SizedBox(height: 4),
                _legalAcceptance(
                  accepted: accepted,
                  onChanged: (v) => setLocalState(() => accepted = v ?? false),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Отмена'),
            ),
            FilledButton(
              onPressed: accepted
                  ? () => Navigator.of(dialogContext).pop(selected)
                  : null,
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFFF9800),
                foregroundColor: Colors.white,
              ),
              child: const Text('Продолжить'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _methodOption({
    required IconData icon,
    required String title,
    required String subtitle,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        margin: const EdgeInsets.only(bottom: 8),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFFFFF3E0) : Colors.white,
          border: Border.all(
            color: selected ? const Color(0xFFFF9800) : const Color(0xFFECF0F1),
            width: 2,
          ),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          children: [
            Icon(icon, color: selected ? const Color(0xFFE65100) : Colors.grey),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: selected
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
            if (selected)
              const Icon(Icons.check_circle, color: Color(0xFFFF9800)),
          ],
        ),
      ),
    );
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Вход в Bento'),
        leading: _showPhoneForm
            ? IconButton(
                icon: const Icon(Icons.arrow_back),
                onPressed: _loading ? null : _openMethodDialogFromBack,
              )
            : null,
      ),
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
              onTap: _loading ? null : () => _onOAuthTap('vk'),
            ),
            _oauthButton(
              label: 'Войти через Яндекс ID',
              badge: 'Я',
              color: const Color(0xFFFC3F1D),
              onTap: _loading ? null : () => _onOAuthTap('yandex'),
            ),
            const SizedBox(height: 4),
            if (!_showPhoneForm) ...[
              OutlinedButton.icon(
                onPressed: _loading ? null : _onPhoneLoginTap,
                icon: const Icon(Icons.phone_android),
                label: const Text(
                  'Вход по телефону',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                ),
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFFFF9800),
                  side: const BorderSide(color: Color(0xFFFF9800), width: 1.5),
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
            ] else ...[
              const SizedBox(height: 6),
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
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(10),
                margin: const EdgeInsets.only(bottom: 10),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8F9FA),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Способ: ${_methodTitle(_method)}',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF2C3E50),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _methodDescription(_method),
                      style: const TextStyle(
                        fontSize: 12,
                        color: Colors.grey,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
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
                        'Получить код',
                        style: TextStyle(fontSize: 16),
                      ),
              ),
              TextButton(
                onPressed: _loading ? null : _openMethodDialogFromBack,
                child: const Text('← Назад'),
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
