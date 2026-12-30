import 'dart:async';
import 'dart:ui' show PlatformDispatcher;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'config.dart';
import 'screens/splash_screen.dart';
import 'services/auth_state.dart';
import 'services/snack_service.dart';
import 'services/ws_service.dart';
import 'services/cart_service.dart';
import 'services/city_service.dart';
import 'services/catalog_service.dart';
import 'services/checkout_state.dart';
import 'services/site_status_service.dart';
import 'services/street_service.dart';
import 'services/photo_cache_service.dart';
import 'services/local_notif_service.dart';
import 'services/push_service.dart';
import 'widgets/app_block_alert_dialog.dart';
import 'services/reminder_service.dart';

// ⭐ Глобальные ссылки для WS-подписки ⭐
AuthState? _authStateRef;
SiteStatusService? _siteStatusRef;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // ⭐ Глобальные обработчики: необработанные ошибки не должны ронять приложение ⭐
  FlutterError.onError = (FlutterErrorDetails details) {
    debugPrint('FLUTTER ERROR: ${details.exceptionAsString()}\n${details.stack}');
    FlutterError.presentError(details);
  };
  PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
    debugPrint('UNHANDLED ERROR: $error\n$stack');
    return true;
  };
  debugPrint('=== MAIN START ===');

  // ⭐ Firebase / FCM ⭐
  try {
    await Firebase.initializeApp();
  } catch (e) {
    debugPrint('Firebase init error (продолжаем без FCM): $e');
  }

  // ⭐ ГОРОД: только быстрые локальные шаги до runApp ⭐
  await AppConfig.loadSavedCity();
  debugPrint('=== MAIN: city loaded, host=${AppConfig.apiHost} ===');

  final cityService = CityService();
  await cityService.loadBranchesFromCache();   // из кэша — мгновенно
  await cityService.loadSaved();
  debugPrint('=== MAIN: city from cache, city=${cityService.currentCityName}, host=${AppConfig.apiHost} ===');

  // ⭐ Локальные быстрые загрузки (без сети) ⭐
  try {
    await LocalNotifService.init();
  } catch (e) {
    debugPrint('LocalNotifService init error: $e');
  }
  await CartService.instance.load();
  await StreetService.instance.loadSaved();
  await PhotoCacheService.instance.init();

  // ⭐ Сервисы создаём ДО runApp ⭐
  final siteStatus = SiteStatusService.instance;
  _siteStatusRef = siteStatus;
  final authState = AuthState();
  _authStateRef = authState;
  final checkoutState = CheckoutState();

  // ⭐ КОЛБЭК СМЕНЫ ГОРОДА ⭐
  CityService.addOnCityChanged(() async {
    try { await siteStatus.load(); } catch (e) { debugPrint('[city changed] SiteStatus error: $e'); }
    try { WsService.instance.reconnect(); } catch (e) { debugPrint('[city changed] WS error: $e'); }
    try { CatalogService.instance.reload(); } catch (e) { debugPrint('[city changed] Catalog error: $e'); }
    try { StreetService.instance.refresh(); } catch (_) {}
    try { await authState.onCityChanged(); } catch (e) { debugPrint('[city changed] Auth error: $e'); }
    try {
      await checkoutState.resetForNewCity(AppConfig.getCurrentCity()?.name ?? '');
      await checkoutState.init();
    } catch (e) { debugPrint('[city changed] CheckoutState error: $e'); }
  });

  // ⭐ ГЛОБАЛЬНАЯ подписка на db_update ⭐
  WsService.instance.events.listen((event) {
    final table = event['table']?.toString() ?? '';

    if (table == 'site_settings' || table == 'delivery_zones' || table == 'zone_streets' ||
        table == 'zone_cities' || table == 'cities' || table == 'city_streets' || table == 'app_settings') {
      try { _siteStatusRef?.load(); } catch (_) {}
      if (table == 'city_streets') { try { StreetService.instance.refresh(); } catch (_) {} }
    }

    if (table == 'products' || table == 'categories' || table == 'banners' ||
        table == 'promotions' || table == 'promotion_categories' ||
        table == 'promotion_products' || table == 'promotion_cross_categories' ||
        table == 'coupons' ||
        table == 'stop_list_products' || table == 'stop_list_categories' ||
        table == 'product_photos' || table == 'modifiers' || table == 'modifier_groups' ||
        table == 'product_modifier_groups' || table == 'labels' || table == 'product_labels' ||
        table == 'catalog_reloaded') {
      try { CatalogService.instance.refreshFromServer(); } catch (_) {}
    }

    if (table == 'clients') {
      try { _authStateRef?.refresh(); } catch (_) {}
    }
  });

  // ⭐ СРАЗУ показываем интерфейс — сеть грузим в фоне, не блокируем запуск ⭐
  runApp(
    RestartWidget(
      child: MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: CartService.instance),
          ChangeNotifierProvider.value(value: CatalogService.instance),
          ChangeNotifierProvider.value(value: checkoutState),
          ChangeNotifierProvider.value(value: siteStatus),
          ChangeNotifierProvider.value(value: authState),
          ChangeNotifierProvider.value(value: cityService),
        ],
        child: BentoApp(onSplashFinished: _runStartupModals),
      ),
    ),
  );
  debugPrint('=== MAIN: runApp done ===');

  // ⭐ ФОНОВЫЕ СЕТЕВЫЕ ЗАГРУЗКИ (не блокируют показ UI) ⭐
  unawaited(cityService.loadBranches());          // свежий список филиалов
  unawaited(StreetService.instance.refresh());    // улицы
  unawaited(siteStatus.load());                   // настройки/статус/часы
  unawaited(PushService.init());                  // FCM
  unawaited(ReminderService.init());
  ReminderService.checkReviewReminders();
  unawaited(checkoutState.init());                // бонусы/адреса/статус
  unawaited(siteStatus.loadAllCitiesPhones());
  WsService.instance.connect();

  // ⭐ Авторизация — единственный вызов checkMe, но в фоне;
  // сплэш дождётся результата через authState.load() (идемпотентный).
  unawaited(authState.load());
}

const String _permsIntroVersion = '3.1';

Future<void> _requestAllPermissions() async {
  // 1. Уведомления
  try {
    if (await Permission.notification.isDenied) {
      await Permission.notification.request();
    }
  } catch (_) {}

  // 2. Уведомления через плагин уведомлений (если ещё не выданы)
  try {
    await LocalNotifService.requestPermissions();
  } catch (_) {}
}

Future<void> _showPermissionsIntroIfNeeded() async {
  SharedPreferences? prefs;
  try {
    prefs = await SharedPreferences.getInstance();
    if (prefs.getString('permissions_intro_version') == _permsIntroVersion) {
      return;   // уже показывали для этой версии
    }
  } catch (_) {}

  final nav = SnackService.navigatorKey.currentState;
  if (nav == null) return;

  const boldBlack = TextStyle(color: Colors.black, fontWeight: FontWeight.bold);

  await showDialog(
    context: nav.context,
    barrierDismissible: false,
    builder: (_) => PopScope(
      canPop: false,
      child: AlertDialog(
        title: const Text(
          'Спасибо за установку!',
          style: boldBlack,
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              RichText(
                text: const TextSpan(
                  style: TextStyle(color: Colors.black, fontSize: 15, height: 1.4),
                  children: [
                    TextSpan(
                      text: 'Для корректной работы приложения необходимо выдать разрешение:\n\n',
                    ),
                    TextSpan(
                      text: '«Разрешение на уведомления»',
                      style: boldBlack,
                    ),
                    TextSpan(
                      text: ' — чтобы получать в шторке уведомления о статусе заказа, акциях и напоминания о корзине и отзыве.',
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFFF9800),
                  foregroundColor: Colors.black,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  textStyle: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onPressed: () {
                  Navigator.of(nav.context).pop();
                  prefs?.setString('permissions_intro_version', _permsIntroVersion);
                  _requestAllPermissions();
                },
                child: const Text('Дать разрешения'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

Future<void> _showBlockModalIfNeeded() async {
  // ⭐ На старте показываем только авторизованным (возвращающийся пользователь) ⭐
  if (_authStateRef?.isAuthenticated != true) return;
  if (AppConfig.getCurrentCity() == null) return;
  final nav = SnackService.navigatorKey.currentState;
  if (nav == null) return;

  var attempts = 0;
  while (_siteStatusRef?.loading == true && attempts < 30) {
    await Future.delayed(const Duration(milliseconds: 100));
    attempts++;
  }
  final msg = _siteStatusRef?.consumeBlockModal();
  if (msg == null || msg.isEmpty) return;
  await showDialog(
    context: nav.context,
    barrierDismissible: false,
    builder: (_) => AppBlockAlertDialog(message: msg),
  );
}

// ⭐ Вызов модалок сразу после закрытия сплэша (без таймера) ⭐
Future<void> _runStartupModals() async {
  await _showPermissionsIntroIfNeeded();
  await _showBlockModalIfNeeded();
}

// ⭐ Обёртка для перезапуска приложения.
class RestartWidget extends StatefulWidget {
  final Widget child;
  const RestartWidget({super.key, required this.child});

  static void restart(BuildContext context) {
    final st = context.findAncestorStateOfType<_RestartWidgetState>();
    st?.restartApp();
  }

  @override
  State<RestartWidget> createState() => _RestartWidgetState();
}

class _RestartWidgetState extends State<RestartWidget> {
  Key _key = UniqueKey();

  void restartApp() {
    setState(() { _key = UniqueKey(); });
  }

  @override
  Widget build(BuildContext context) => KeyedSubtree(key: _key, child: widget.child);
}

class BentoApp extends StatefulWidget {
  final Future<void> Function()? onSplashFinished;
  const BentoApp({super.key, this.onSplashFinished});

  @override
  State<BentoApp> createState() => _BentoAppState();
}

class _BentoAppState extends State<BentoApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.detached) {
      // В фоне не держим WebSocket и его переподключения — меньше нагрузка и сбоев.
      WsService.instance.disconnect();
    } else if (state == AppLifecycleState.resumed) {
      WsService.instance.connect();
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: SnackService.navigatorKey,
      title: 'Bento',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFFFF9800)),
        useMaterial3: true,
        cardTheme: CardTheme(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: const BorderSide(color: Colors.black87, width: 1),
          ),
        ),
        scaffoldBackgroundColor: const Color(0xFFF5F5F5),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFFFF9800),
          foregroundColor: Colors.black,
          elevation: 0,
          centerTitle: true,
        ),
      ),
      home: SplashScreen(onFinished: widget.onSplashFinished),
    );
  }
}
