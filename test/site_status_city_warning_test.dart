import 'package:flutter_test/flutter_test.dart';
import 'package:bento_app/services/checkout_state.dart';
import 'package:bento_app/services/site_status_service.dart';

void main() {
  test('предупреждение повторно показывается при смене города', () {
    final service = SiteStatusService()
      ..isWorkingNow = true
      ..kassaBlocked = true
      ..kassaReason = 'Ведутся технические работы';

    final first = service.consumeBlockModal(forceCurrent: true);
    expect(first, 'Ведутся технические работы');

    // Флаг «уже показано за сессию» теперь не скрывает окно при смене города.
    final afterCityChange = service.consumeBlockModal(forceCurrent: true);
    expect(afterCityChange, 'Ведутся технические работы');

    // Обычный стартовый показ по-прежнему одноразовый.
    expect(service.consumeBlockModal(), isNull);
  });

  test('полный текст техработ в уведомлении, кнопка остаётся короткой', () {
    final service = SiteStatusService()
      ..isWorkingNow = true
      ..kassaBlocked = true
      ..kassaReason = SiteStatusService.vpsAutoTechReason
      ..phone = '+7 999 000-00-00';

    expect(
      service.currentNotificationMessage,
      'Ведутся технические работы!\n'
      'Приносим извинения за возможные неудобства!\n\n'
      'Сделать заказ или узнать статус заказа можно по телефону +7 999 000-00-00',
    );
    expect(service.currentBlockMessage, 'Технические работы. Позвоните нам!');
  });

  test('произвольный текст ручной блокировки CRM не сокращается', () {
    final service = SiteStatusService()
      ..isWorkingNow = true
      ..siteClosed = true
      ..siteClosedReason = 'Санитарный час: зал закрыт до 12:00'
      ..phone = '+70000000000';

    expect(
      service.currentNotificationMessage,
      'Санитарный час: зал закрыт до 12:00\n\n'
      'Сделать заказ или узнать статус заказа можно по телефону +70000000000',
    );
    expect(service.currentBlockMessage, 'Санитарный час: зал закрыт до 12:00');
  });

  test('длинный текст ручной блокировки в кнопке заменяется короткой фразой', () {
    final status = SiteStatusService.instance
      ..isWorkingNow = true
      ..kassaBlocked = false
      ..siteClosed = true
      ..siteClosedReason = 'Санитарный час: зал закрывается на уборку до 12:00';
    final checkout = CheckoutState();

    expect(
      checkout.checkoutBtnText,
      '🚫 Сайт временно не работает. Позвоните в кафе',
    );

    status.siteClosedReason = 'Санитарный час: зал закрыт до 12:00';
    expect(
      checkout.checkoutBtnText,
      '🚫 Санитарный час: зал закрыт до 12:00',
    );
  });
}
