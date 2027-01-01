import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:provider/provider.dart';

import '../api/api_client.dart';
import '../config.dart';
import '../services/auth_state.dart';
import '../services/catalog_service.dart';
import '../services/city_service.dart';
import '../services/site_status_service.dart';
import '../services/reminder_service.dart';
import '../services/ws_service.dart';
import '../services/update_service.dart';
import '../widgets/update_dialog.dart';
import '../widgets/city_picker_modal.dart';
import 'auth/login_screen.dart';
import 'main_shell.dart';

class SplashScreen extends StatefulWidget {
  final Future<void> Function()? onFinished;
  const SplashScreen({super.key, this.onFinished});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  String _status = 'Подготовка...';
  double _progress = 0.0;
  bool _noConnection = false;
  Map<String, String> _cachedPhones = {};
  bool _checkingConnection = false;

  @override
  void initState() {
    super.initState();
    _logPrefs();
    _bootstrap();
  }

  Future<bool> _checkConnection() async {
    try {
      await ApiClient.get('/api/catalog/version', withAuth: false)
          .timeout(const Duration(seconds: 5));
      return true;
    } catch (e) {
      debugPrint('SPLASH: connection check failed: $e');
      return false;
    }
  }

  Future<void> _logPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    final keys = prefs.getKeys().where((k) => k.startsWith('phone_')).toList();
    debugPrint('🎁 [prefs] phone keys: $keys');
    for (final k in keys) {
      debugPrint('🎁 [prefs] $k = ${prefs.getString(k)}');
    }
  }

  // ⭐ Проверка обновления приложения (с флагом сессии) ⭐
  Future<void> _checkForUpdates() async {
    if (updateDialogShown) return;

    final remote = await UpdateService.checkForUpdate();
    if (remote == null) return;
    if (!mounted) return;

    updateDialogShown = true;

    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => UpdateDialog(remote: remote, forceUpdate: remote.forceUpdate),
    );
  }

  Future<void> _bootstrap() async {
    // ⭐ ШАГ 0: Проверка интернета ⭐
    setState(() {
      _status = 'Проверка соединения...';
      _progress = 0.1;
      _noConnection = false;
    });

    final hasConnection = await _checkConnection();
    if (!mounted) return;

    if (!hasConnection) {
      final prefs = await SharedPreferences.getInstance();
      final Map<String, String> cachedPhones = {};
      for (final city in APP_CITIES) {
        final p = prefs.getString('phone_${city.apiUrl}');
        if (p != null && p.isNotEmpty) {
          cachedPhones[city.name] = p;
        }
      }
      if (!mounted) return;
      setState(() {
        _noConnection = true;
        _cachedPhones = cachedPhones;
        _status = 'Нет соединения';
        _progress = 0.0;
      });
      return;
    }

    // ⭐ ШАГ 1: Кэш каталога ⭐
    setState(() {
      _status = 'Загрузка каталога...';
      _progress = 0.3;
    });
    await context.read<CatalogService>().loadWithCache();
    if (!mounted) return;

    // ⭐ ШАГ 1.5: Настройки сайта ⭐
    // (уже грузятся в фоне из main() — просто дожидаемся завершения)
    setState(() {
      _status = 'Загрузка настроек...';
      _progress = 0.4;
    });
    try {
      final ss = context.read<SiteStatusService>();
      if (ss.loading) {
        var tries = 0;
        while (ss.loading && tries < 100 && mounted) {
          await Future.delayed(const Duration(milliseconds: 100));
          tries++;
        }
      }
    } catch (e) {
      debugPrint('SPLASH: site status wait error: $e');
    }
    if (!mounted) return;

    // ⭐ ШАГ 2: АВТОРИЗАЦИЯ ⭐
    // (authState.load() уже запущен в фоне из main() — дожидаемся результата,
    //  второй checkMe не делаем)
    setState(() {
      _status = 'Проверка авторизации...';
      _progress = 0.5;
    });
    final authState = context.read<AuthState>();
    await authState.load();
    if (!mounted) return;
    final client = authState.client;
    if (client != null) {
      unawaited(ReminderService.checkReviewReminders());
    } else {
      unawaited(ReminderService.cancelAll());
    }

    // ⭐ ШАГ 2.5: Проверка обновлений ⭐
    setState(() {
      _status = 'Проверка обновлений...';
      _progress = 0.6;
    });
    await _checkForUpdates();
    if (!mounted) return;

    // ⭐ ШАГ 3: ВЫБОР ГОРОДА НА ПЕРВОМ ЗАПУСКЕ ⭐
    // Город не выбирается автоматически: показываем модалку без выбранного
    // города, пока клиент сам не выберет филиал.
    final cityService = context.read<CityService>();
    if (APP_CITIES.isEmpty) {
      try {
        await cityService.loadBranches();
      } catch (e) {
        debugPrint('SPLASH: loadBranches error: $e');
      }
      if (!mounted) return;
    }
    // Если пользователь ещё не авторизован, выбор города показываем уже
    // поверх экрана входа (LoginScreen), а не на сплэше.
    if (client != null &&
        cityService.currentCityId.isEmpty &&
        APP_CITIES.isNotEmpty) {
      setState(() {
        _status = 'Выбор города...';
        _progress = 0.7;
      });
      await CityPickerModal.show(context, allowClose: false);
      if (!mounted) return;
    }

    // ⭐ ШАГ 4: Открываем UI ⭐
    setState(() {
      _status = 'Готово!';
      _progress = 1.0;
    });
    await Future.delayed(const Duration(milliseconds: 200));

    if (!mounted) return;
    if (client != null) {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => MainShell(key: MainShell.shellKey),
        ),
      );
    } else {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => const LoginScreen()),
      );
    }

    // ⭐ Сплэш закрылся — сразу модалки (разрешения → блокировка), без таймера ⭐
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await widget.onFinished?.call();
    });

    _backgroundSync();
  }

  Future<void> _retry() async {
    if (_checkingConnection) return;
    setState(() => _checkingConnection = true);
    await _bootstrap();
    if (mounted) setState(() => _checkingConnection = false);
  }

  Future<void> _backgroundSync() async {
    try {
      await CatalogService.instance.refreshFromServer();
    } catch (e) {
      debugPrint('SPLASH: catalog refresh error: $e');
    }

    try {
      WsService.instance.connect();
    } catch (e) {
      debugPrint('SPLASH: WS error: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_noConnection) {
      return _noConnectionScreen(context.watch<SiteStatusService>());
    }

    return const Scaffold(
      backgroundColor: Color(0xFFFF9800),
      body: Center(
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 24),
          child: Text(
            'Бэнто — суши и роллы',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 32,
              fontWeight: FontWeight.bold,
              color: Colors.white,
              letterSpacing: 1.2,
              height: 1.25,
            ),
          ),
        ),
      ),
    );
  }

  Widget _noConnectionScreen(SiteStatusService status) {
    return Scaffold(
      backgroundColor: const Color(0xFFFF9800),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.wifi_off_rounded, size: 80, color: Colors.white),
              const SizedBox(height: 20),
              const Text(
                'Нет соединения с интернетом!',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: Colors.white),
              ),
              const SizedBox(height: 10),
              const Text(
                'Проверьте соединение и повторите попытку!',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 15, color: Colors.white70, height: 1.4),
              ),
              const SizedBox(height: 32),
              SizedBox(
                width: double.infinity,
                height: 52,
                child: FilledButton.icon(
                  onPressed: _checkingConnection ? null : _retry,
                  icon: _checkingConnection
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                      : const Icon(Icons.refresh_rounded, size: 20),
                  label: Text(_checkingConnection ? 'Проверка...' : 'Повторить', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: const Color(0xFFFF9800),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ),
              const SizedBox(height: 24),
              if (_cachedPhones.isNotEmpty) ...[
                const Text('Позвонить и сделать заказ', textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: Colors.white70, fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                ..._cachedPhones.entries.map((e) {
                  final tel = e.value.replaceAll(RegExp(r'[^\d+]'), '');
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: SizedBox(
                      width: double.infinity,
                      height: 52,
                      child: OutlinedButton(
                        onPressed: () async {
                          final uri = Uri.parse('tel:$tel');
                          await launchUrl(uri);
                        },
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.black,
                          backgroundColor: Colors.white,
                          side: const BorderSide(color: Colors.black, width: 2),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const Icon(Icons.phone_rounded, size: 20, color: Colors.black),
                            const SizedBox(width: 8),
                            Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(e.value, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold, color: Colors.black)),
                                Text(e.key, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Colors.black)),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
