import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config.dart';
import '../../services/city_service.dart';
import '../../widgets/city_picker_modal.dart';
import '../../widgets/app_dialog_close.dart';
import '../web_view_screen.dart';
import 'bot_login_screen.dart';
import 'oauth_login_screen.dart';
import 'phone_login_screen.dart';

const String _privacyUrl = 'https://aero51.ru/privacy';
const String _termsUrl = 'https://aero51.ru/terms';

class LoginScreen extends StatefulWidget {
  final String initialPhone;

  const LoginScreen({
    super.key,
    this.initialPhone = '',
  });

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  bool _loading = false;
  String _error = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _showFirstLaunchCityPicker();
    });
  }

  Future<void> _showFirstLaunchCityPicker() async {
    final cityService = context.read<CityService>();
    if (cityService.currentCityId.isNotEmpty) return;
    if (APP_CITIES.isEmpty) {
      try {
        await cityService.loadBranches();
      } catch (e) {
        debugPrint('LoginScreen: loadBranches error: $e');
      }
    }
    if (!mounted) return;
    if (cityService.currentCityId.isNotEmpty || APP_CITIES.isEmpty) return;
    await CityPickerModal.show(context, allowClose: false);
  }

  void _openLegal(String title, String url) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => WebViewScreen(title: title, url: url),
      ),
    );
  }

  Future<void> _startOAuth(String provider) async {
    if (_loading) return;
    setState(() {
      _error = '';
      _loading = true;
    });
    String? result;
    try {
      final isBot = provider == 'max' || provider == 'telegram';
      result = await Navigator.of(context).push<String>(
        MaterialPageRoute(
          builder: (_) => isBot
              ? BotLoginScreen(provider: provider)
              : OAuthLoginScreen(provider: provider),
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
    const titles = {
      'vk': 'Вход через VK ID',
      'yandex': 'Вход через Яндекс ID',
      'max': 'Вход через MAX',
      'telegram': 'Вход через Telegram',
    };
    final accepted = await _showLegalAcceptDialog(
      title: titles[provider] ?? 'Вход',
    );
    if (accepted == true && mounted) {
      await _startOAuth(provider);
    }
  }

  Future<void> _onPhoneLoginTap() async {
    if (_loading) return;
    final accepted = await _showLegalAcceptDialog(
      title: 'Вход по телефону',
    );
    if (accepted == true && mounted) {
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => PhoneLoginScreen(
            initialPhone: widget.initialPhone,
          ),
        ),
      );
    }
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
        builder: (context, setLocalState) => AppAlertDialog(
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

  Widget _oauthButton({
    required String label,
    String badge = '',
    IconData? icon,
    required Color color,
    required VoidCallback? onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: OutlinedButton(
        onPressed: onTap,
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
          backgroundColor: Colors.white,
          side: BorderSide(color: color.withValues(alpha: 0.35)),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              padding: const EdgeInsets.symmetric(horizontal: 4),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(8),
              ),
              child: icon != null
                  ? Icon(icon, color: Colors.white, size: 20)
                  : FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        badge,
                        maxLines: 1,
                        softWrap: false,
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: badge.length > 2 ? 11 : 14,
                        ),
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
            _oauthButton(
              label: 'Войти через MAX',
              badge: 'MAX',
              color: const Color(0xFF0A84FF),
              onTap: _loading ? null : () => _onOAuthTap('max'),
            ),
            _oauthButton(
              label: 'Войти по телефону',
              icon: Icons.phone_android,
              color: const Color(0xFFFF9800),
              onTap: _loading ? null : _onPhoneLoginTap,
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
