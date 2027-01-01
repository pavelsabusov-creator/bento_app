import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:bento_app/config.dart';
import 'package:bento_app/services/city_service.dart';
import 'package:bento_app/services/push_service.dart';
import 'package:bento_app/services/reminder_service.dart';

void main() {
  const branchCache = [
    {
      'id': '00000000',
      'name': 'Мурманск',
      'apiUrl': 'https://aero51.ru',
      'isSelf': true,
    },
    {
      'id': '00000001',
      'name': 'ТЕСТ Североморск',
      'apiUrl': 'http://severomorsk.test',
      'isSelf': false,
    },
  ];

  setUp(() {
    AppConfig.apiHost = AppConfig.bootstrapHost;
    APP_CITIES.clear();
  });

  test('первый запуск не выбирает город автоматически', () async {
    SharedPreferences.setMockInitialValues({
      'branches_cache': jsonEncode(branchCache),
    });

    final service = CityService();
    await service.loadSaved();

    expect(service.currentCityId, isEmpty);
    expect(service.currentCityName, isEmpty);
    expect(AppConfig.apiHost, AppConfig.bootstrapHost);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.get('city_id'), isNull);
  });

  test('сохранённый последний город восстанавливается при старте', () async {
    SharedPreferences.setMockInitialValues({
      'branches_cache': jsonEncode(branchCache),
      'city_id': '00000001',
      'city_name': 'ТЕСТ Североморск',
      'api_host': 'http://severomorsk.test',
    });

    final service = CityService();
    await service.loadSaved();

    expect(service.currentCityId, '00000001');
    expect(service.currentCityName, 'ТЕСТ Североморск');
    expect(AppConfig.apiHost, 'http://severomorsk.test');
  });

  test('пуш приходит только для выбранного филиала', () {
    expect(
      pushDataMatchesCity(
        {'branch_id': '00000000', 'city': 'Мурманск'},
        currentCityId: '00000001',
        currentCityName: 'ТЕСТ Североморск',
      ),
      isFalse,
    );
    expect(
      pushDataMatchesCity(
        {'branch_id': '00000001', 'city': 'Мурманск'},
        currentCityId: '00000001',
        currentCityName: 'ТЕСТ Североморск',
      ),
      isTrue,
    );
    expect(
      pushDataMatchesCity(
        {'city': 'Мурманск'},
        currentCityId: '',
        currentCityName: '',
      ),
      isFalse,
    );
  });

  test('напоминание об отзыве привязано к host филиала', () {
    AppConfig.apiHost = 'https://aero51.ru';
    final first = ReminderService.reviewNotificationId(123);
    AppConfig.apiHost = 'http://severomorsk.test';
    final second = ReminderService.reviewNotificationId(123);
    expect(first, isNot(second));
    AppConfig.apiHost = 'https://aero51.ru';
    expect(ReminderService.reviewNotificationId(123), first);
  });

  test('смена города применяется сразу, не дожидаясь сетевых колбэков', () async {
    SharedPreferences.setMockInitialValues({});
    final service = CityService();
    CityService.addOnCityChanged(() async {
      await Future.delayed(const Duration(milliseconds: 300));
    });
    const city = AppCity(
      id: '00000000',
      name: 'Мурманск',
      apiUrl: 'https://aero51.ru',
      isSelf: true,
    );

    final future = service.selectCity(city);
    expect(service.currentCityId, '00000000');
    expect(AppConfig.apiHost, 'https://aero51.ru');
    await future;
  });
}
