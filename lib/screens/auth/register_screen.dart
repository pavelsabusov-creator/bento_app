import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../config.dart';
import '../../services/auth_service.dart';
import '../../services/auth_state.dart';
import '../../services/checkout_state.dart';
import '../../services/city_service.dart';
import '../main_shell.dart';
import '../../utils/birthday_input_formatter.dart';
import '../../widgets/city_picker_sheet.dart';

class RegisterScreen extends StatefulWidget {
  final String phone;
  final String requestId;

  const RegisterScreen({
    super.key,
    required this.phone,
    this.requestId = '',
  });

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final _nameCtrl = TextEditingController();
  final _birthdayCtrl = TextEditingController();

  String? _selectedCityName;
  bool _loading = false;
  String _error = '';

  @override
  void initState() {
    super.initState();
    // Стартовый город — текущий из шапки, иначе «Кандалакша», иначе первый
    try {
      final cur =
          Provider.of<CityService>(context, listen: false).currentCityName;
      if (cur.isNotEmpty) _selectedCityName = cur;
    } catch (_) {}
    if (_selectedCityName == null) {
      if (APP_CITIES.isNotEmpty) {
        _selectedCityName = APP_CITIES.first.name;
      }
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _birthdayCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() => _error = '');

    final name = _nameCtrl.text.trim();
    final birthdayRaw = _birthdayCtrl.text.trim();

    if (name.isEmpty) {
      setState(() => _error = 'Введите имя');
      return;
    }

    if (_selectedCityName == null || _selectedCityName!.isEmpty) {
      setState(() => _error = 'Выберите город');
      return;
    }

    // Дата рождения: ДД.ММ.ГГГГ → ГГГГ-ММ-ДД
    String birthday = '';
    if (birthdayRaw.isNotEmpty) {
      final parts = birthdayRaw.split('.');
      if (parts.length == 3 &&
          parts[0].length == 2 &&
          parts[1].length == 2 &&
          parts[2].length == 4) {
        birthday = '${parts[2]}-${parts[1]}-${parts[0]}';
      } else {
        setState(() => _error = 'Дата рождения в формате ДД.ММ.ГГГГ');
        return;
      }
    }

    setState(() => _loading = true);

    try {
      // ⭐ 1. Переключаем город на выбранный (меняет apiHost) ⭐
      try {
        final city = APP_CITIES.firstWhere(
              (c) => c.name == _selectedCityName,
          orElse: () => APP_CITIES.first,
        );
        await Provider.of<CityService>(context, listen: false)
            .selectCity(city);
      } catch (e) {
        debugPrint('RegisterScreen: selectCity error: $e');
      }

      // ⭐ 2. Регистрируем (без адреса) ⭐
      final res = await AuthService.register(
        phone: widget.phone,
        name: name,
        birthday: birthday,
        street: '',
        house: '',
        entrance: '',
        floor: '',
        apartment: '',
        addressComment: '',
      );

      if (!mounted) return;

      if (res['status'] == 'ok') {
        // ⭐ Отмечаем, что первый запуск пройден (город выбран при регистрации) ⭐
        final prefs = await SharedPreferences.getInstance();
        await prefs.setBool('first_launch_done', true);

        // ⭐ Обновляем состояние авторизации после регистрации ⭐
        try {
          final client = res['client'];
          if (client is Map && client.isNotEmpty) {
            Provider.of<AuthState>(context, listen: false)
                .setClient(Map<String, dynamic>.from(client));
          }
        } catch (e) {
          debugPrint('RegisterScreen: auth set error: $e');
        }

        // ⭐ 3. Перечитываем адреса на новом хосте ⭐
        try {
          final checkout = Provider.of<CheckoutState>(context, listen: false);
          await checkout.reset();
          await checkout.init();
        } catch (e) {
          debugPrint('RegisterScreen: checkout reset error: $e');
        }

        if (!mounted) return;
        Navigator.of(context).pushAndRemoveUntil(
          MaterialPageRoute(
            builder: (_) => MainShell(key: MainShell.shellKey),
          ),
              (_) => false,
        );
      } else {
        setState(() =>
        _error = res['error']?.toString() ?? 'Ошибка регистрации');
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cities = APP_CITIES;

    return Scaffold(
      appBar: AppBar(title: const Text('Регистрация')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 12),
            const Icon(Icons.person_add, size: 64, color: Color(0xFFFF9800)),
            const SizedBox(height: 16),
            const Text(
              'Заполните данные для регистрации',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 20),

            // Телефон (только для чтения)
            TextField(
              enabled: false,
              controller: TextEditingController(text: widget.phone),
              decoration: const InputDecoration(
                labelText: 'Телефон',
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.phone),
              ),
            ),
            const SizedBox(height: 16),

            // Имя
            TextField(
              controller: _nameCtrl,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Имя *',
                hintText: 'Ваше имя',
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.person),
              ),
            ),
            const SizedBox(height: 16),

            // Дата рождения
            TextField(
              controller: _birthdayCtrl,
              keyboardType: TextInputType.number,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                BirthdayInputFormatter(),
              ],
              maxLength: 10,
              decoration: const InputDecoration(
                labelText: 'Дата рождения',
                hintText: 'дд.мм.гггг',
                counterText: '',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 16),

            // ⭐ Город ⭐
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Text(
                'Выберите город, в котором хотите сделать первый заказ',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: Colors.black87,
                ),
              ),
            ),
            InkWell(
              onTap: () async {
                final picked = await showCityPicker(context);
                if (picked != null) {
                  setState(() => _selectedCityName = picked);
                }
              },
              borderRadius: BorderRadius.circular(10),
              child: Container(
                padding: const EdgeInsets.symmetric(
                    horizontal: 16, vertical: 16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.black87, width: 1),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.location_city,
                        color: Color(0xFFFF9800), size: 20),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _selectedCityName ?? 'Выберите город',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: _selectedCityName == null
                              ? Colors.grey
                              : const Color(0xFF2C3E50),
                        ),
                      ),
                    ),
                    const Icon(Icons.keyboard_arrow_down,
                        color: Colors.grey, size: 20),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFFFF8E1),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFFFC107), width: 1),
              ),
              child: const Text(
                'Ваш профиль и бонусы — едины во всех городах.',
                style: TextStyle(fontSize: 12, color: Color(0xFF856404)),
              ),
            ),
            const SizedBox(height: 20),

            // Ошибка
            if (_error.isNotEmpty) ...[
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
              const SizedBox(height: 16),
            ],

            // Кнопка
            FilledButton(
              onPressed: _loading ? null : _submit,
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
                'Зарегистрироваться',
                style: TextStyle(fontSize: 16),
              ),
            ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }
}
