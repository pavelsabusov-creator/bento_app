import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/site_status_service.dart';

class DeliveryBar extends StatelessWidget {
  const DeliveryBar({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SiteStatusService>();

    if (s.zonesCount == 0) {
      return const SizedBox.shrink();
    }

    // ⭐ Строка 1: доставка от / бесплатно от ⭐
    final row1 = <Widget>[];

    if (s.minDeliveryPrice > 0) {
      row1.add(_item(
        Icons.local_shipping,
        'Доставка от',
        '${s.minDeliveryPrice.toStringAsFixed(0)} ₽',
      ));
    } else {
      row1.add(_item(
        Icons.local_shipping,
        'Доставка',
        'бесплатная',
      ));
    }

    if (s.minFreeFrom > 0) {
      row1.add(_item(
        Icons.card_giftcard,
        'Бесплатно от',
        '${s.minFreeFrom.toStringAsFixed(0)} ₽',
      ));
    }

    // ⭐ Строка 2: самовывоз от / доставка от (мин) ⭐
    final row2 = <Widget>[];

    if (s.timeShift > 0) {
      row2.add(_item(
        Icons.storefront_outlined,
        'Самовывоз от:',
        _formatMinutes(s.timeShift),
      ));
    }

    if (s.timeShiftDelivery > 0) {
      row2.add(_item(
        Icons.delivery_dining_outlined,
        'Доставка от:',
        _formatMinutes(s.timeShiftDelivery),
      ));
    }

    return Container(
      width: double.infinity,
      color: const Color(0xFFFF9800),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // ⭐ Строка 1 ⭐
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 12,
            runSpacing: 4,
            children: row1,
          ),
          // ⭐ Строка 2 ⭐
          if (row2.isNotEmpty) ...[
            const SizedBox(height: 4),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 12,
              runSpacing: 4,
              children: row2,
            ),
          ],
        ],
      ),
    );
  }

  /// ⭐ Формат минут: 50 → «50 ⏱», 75 → «75 ⏱» ⭐
  /// ⭐ Формат: всегда в минутах, значок часов ⏱ ⭐
  String _formatMinutes(int minutes) => '$minutes ⏱';

  Widget _item(IconData icon, String label, String value) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: Colors.black),
        const SizedBox(width: 4),
        Text(
          label,
          style: const TextStyle(
            fontSize: 11,
            color: Colors.black,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(width: 4),
        Text(
          value,
          style: const TextStyle(
            fontSize: 12,
            color: Colors.white,
            fontWeight: FontWeight.bold,
          ),
        ),
      ],
    );
  }
}