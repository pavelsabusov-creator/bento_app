# Bento Mobile App — контекст проекта

## Стек
- Flutter 3.29.2 (Dart 3.7.2) — откатили с 3.47.7 из-за несовместимости AGP/Kotlin
- Gradle 8.14, AGP 8.11.1, Kotlin 2.2.20
- NDK 28.2.13676358 (вместо требуемой 27 — сломанная установка)
- Firebase (google-services.json в android/app/)
- Backend: VPS Flask (server_backup.py), API на https://xn--90aydp7c.xn--p1ai (Punycode Кандалакши)

## Структура
C:\projects\bento_app\
├── lib\
│   ├── main.dart — bootstrap (город → логин → MainShell)
│   ├── config.dart — AppConfig, APP_CITIES, SharedPreferences
│   ├── api\api_client.dart — HTTP + JWT
│   ├── models\
│   │   ├── banner_item.dart
│   │   ├── cart_item.dart
│   │   ├── category.dart (AppCategory, hide Category)
│   │   └── product.dart (Product, Modifier, ModifierGroup, ProductLabel)
│   ├── services\
│   │   ├── auth_service.dart — логин/регистрация/логаут/checkMe
│   │   ├── cart_service.dart — корзина (SharedPreferences)
│   │   ├── catalog_service.dart — загрузка категорий/товаров/баннеров
│   │   └── order_service.dart — создание заказа
│   └── screens\
│       ├── main_shell.dart — нижняя навигация (Каталог/Корзина/Профиль)
│       ├── auth\login_screen.dart
│       ├── cart\cart_screen.dart + checkout_screen.dart
│       ├── catalog\catalog_screen.dart + product_sheet.dart
│       ├── city\city_picker_screen.dart
│       └── profile\profile_screen.dart
└── android\
    ├── app\build.gradle.kts (applicationId = ru.bento.app, ndkVersion = 28.2.13676358)
    ├── app\google-services.json (Firebase)
    └── settings.gradle.kts (AGP 8.11.1, Kotlin 2.2.20)

## Что работает
- ✅ Каталог: 4 категории, 159 товаров, 2 баннера (загрузка через /api/categories/tree, /api/products, /api/banners)
- ✅ Корзина: добавление простых товаров и с модификаторами, изменение количества
- ✅ Нижняя навигация: Каталог / Корзина / Профиль
- ✅ Авторизация через VPS (SMS через Verificahub) — JWT возвращается
- ⚠️ Профиль: показывает "Не авторизован" (потому что обошли логин)

## Что НЕ работает / TODO
- ❌ FCM-токен (нужен google-services.json + сервисный ключ Firebase на VPS)
- ❌ Checkout: не протестирован с JWT (нужен реальный логин)
- ❌ Splash screen, иконка приложения
- ❌ Уведомления (локальные + push)
- ❌ Заказы в профиле (после логина)
- ❌ Бонусы: история, списание

## Известные проблемы
- `generateLockfiles` — решено через `flutter clean` + `flutter pub get` + откат Flutter до 3.29.2
- `flutter_lints ^6` требует Dart 3.8+ → понижен до ^5.0.0
- `coreLibraryDesugaring` → добавлен в build.gradle.kts + `desugar_jdk_libs:2.1.4`
- `Category` конфликт с Flutter → `hide Category` в import + `AppCategory`
- UTF-8 BOM в файлах → запись через `[System.IO.File]::WriteAllText($path, $content, UTF8NoBOM)`
- `apiHost` пустой → задан по умолчанию в `config.dart` = `https://xn--90aydp7c.xn--p1ai`
- NDK 27 не устанавливается → используем 28.2.13676358

## Полезные команды
```powershell
# Запуск
cd C:\projects\bento_app
flutter run -d emulator-5554

# Список устройств
flutter devices

# Запуск эмулятора
flutter emulators --launch Pixel_7

# Горячая перезагрузка: r (hot reload), R (hot restart)
# Выход: q

# Удалить все копии приложения с эмулятора
adb shell pm list packages | Select-String "bento" | ForEach-Object { adb uninstall (($_ -split ":")[1].Trim()) }

# Логи VPS (через SSH)
ssh root@<IP_VPS>
tail -f /var/log/bentosoft-sync.log