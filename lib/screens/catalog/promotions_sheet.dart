import 'package:flutter/material.dart';

import '../../config.dart';
import '../../services/order_service.dart';
import '../../widgets/product_image.dart';

/// Модальный список активных акций (аналог promotionsModal на сайте).
Future<void> showPromotionsSheet(BuildContext context) {
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    isDismissible: false,
    enableDrag: false,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (context) => const PromotionsSheet(),
  );
}

class PromotionsSheet extends StatefulWidget {
  const PromotionsSheet({super.key});

  @override
  State<PromotionsSheet> createState() => _PromotionsSheetState();
}

class _PromotionsSheetState extends State<PromotionsSheet> {
  List<Map<String, dynamic>> _promos = [];
  List<Map<String, dynamic>> _coupons = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final results = await Future.wait([
      OrderService.fetchActivePromotions(),
      OrderService.fetchActiveCoupons(),
    ]);
    if (mounted) {
      setState(() {
        _promos = results[0];
        _coupons = results[1];
        _loading = false;
      });
    }
  }

  String _icon(String? type) {
    if (type == null) return '🎁';
    if (type.contains('birthday')) return '🎂';
    if (type.contains('delivery')) return '🚚';
    if (type.contains('percent')) return '%';
    if (type.contains('gift')) return '🎁';
    return '🎁';
  }

  String _clean(dynamic v) => (v?.toString() ?? '').trim();

  /// Дата в формате дд.мм.гггг (из YYYY-MM-DD или ISO).
  String _fmtDate(dynamic v) {
    final s = _clean(v);
    if (s.isEmpty) return '';
    final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(s);
    if (m != null) return '${m.group(3)}.${m.group(2)}.${m.group(1)}';
    return s;
  }

  /// Время "HH:MM[:SS]" → "HH:MM" (как на сайте).
  String _cleanTime(dynamic v) {
    final s = _clean(v);
    if (s.isEmpty) return '';
    final parts = s.split(':');
    if (parts.length >= 2) return '${parts[0]}:${parts[1]}';
    return s;
  }

  /// Число без лишних нулей: 1000.0 → "1000", 10.5 → "10.5".
  String _fmtNum(double v) {
    if (v == v.roundToDouble()) return v.toStringAsFixed(0);
    return v.toString();
  }

  double _num(dynamic v) => (v is num) ? v.toDouble() : 0;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.75,
      child: Column(
        children: [
          const SizedBox(height: 12),
          Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: Colors.grey.shade300,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Align(
            alignment: Alignment.topRight,
            child: IconButton(
              padding: EdgeInsets.zero,
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
              icon: const Icon(Icons.close, size: 20),
              onPressed: () => Navigator.pop(context),
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : (_promos.isEmpty && _coupons.isEmpty)
                    ? const Center(
                        child: Text('Акций и купонов пока нет',
                            style: TextStyle(color: Colors.grey)))
                    : ListView(
                        padding: const EdgeInsets.only(bottom: 16),
                        children: [
                          if (_coupons.isNotEmpty) ...[
                            const Padding(
                              padding: EdgeInsets.fromLTRB(16, 8, 16, 4),
                              child: Text('🎟 Купоны',
                                  style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold)),
                            ),
                            for (final c in _coupons) _couponCard(c),
                          ],
                          if (_promos.isNotEmpty) ...[
                            if (_coupons.isNotEmpty)
                              const Padding(
                                padding: EdgeInsets.fromLTRB(16, 12, 16, 4),
                                child: Text('🎁 Акции',
                                    style: TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.bold)),
                              ),
                            for (final p in _promos) _promoCard(p),
                          ],
                        ],
                      ),
          ),
        ],
      ),
    );
  }

  Widget _couponCard(Map<String, dynamic> c) {
    final code = _clean(c['code']).toUpperCase();
    final dtype = _clean(c['discount_type']).toLowerCase();
    final value = _num(c['value']);
    final gives = dtype.contains('percent')
        ? 'скидка ${_fmtNum(value)}%'
        : 'скидка ${_fmtNum(value)} ₽';
    final desc = _clean(c['description']);
    final bannerImage = _clean(c['banner_image']);
    final terms = <String>[];

    final minOrder = _num(c['min_order_amount']);
    if (minOrder > 0) {
      terms.add('Минимальная сумма заказа: ${_fmtNum(minOrder)} ₽');
    }
    final dateStart = _fmtDate(c['date_start']);
    final dateEnd = _fmtDate(c['date_end']);
    final expiry = _fmtDate(c['expiry_date']);
    if (dateStart.isNotEmpty) terms.add('Действует с: $dateStart');
    if (dateEnd.isNotEmpty) {
      terms.add('Действует до: $dateEnd');
    } else if (expiry.isNotEmpty) {
      terms.add('Действует до: $expiry');
    }
    final timeStart = _cleanTime(c['time_start']);
    final timeEnd = _cleanTime(c['time_end']);
    if (timeStart.isNotEmpty || timeEnd.isNotEmpty) {
      terms.add(
          'Время: ${timeStart.isEmpty ? '00:00' : timeStart} - ${timeEnd.isEmpty ? '23:59' : timeEnd}');
    }

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (bannerImage.isNotEmpty)
            AspectRatio(
              aspectRatio: 2120 / 945,
              child: ProductImage(
                url: '${AppConfig.apiHost}/static/banners/$bannerImage',
                fit: BoxFit.cover,
                memCacheWidth: 800,
              ),
            ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Text('🎟', style: TextStyle(fontSize: 22)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text('Купон $code — $gives',
                          style: const TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 15)),
                    ),
                  ],
                ),
                if (desc.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(desc,
                        style: const TextStyle(
                            fontSize: 13, color: Colors.black87)),
                  ),
                if (terms.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final t in terms)
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text(t,
                                style: const TextStyle(
                                    fontSize: 12, color: Color(0xFF7f8c8d))),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _promoCard(Map<String, dynamic> p) {
    final name = p['name']?.toString() ?? 'Акция';
    final desc = _clean(p['description']);
    final comment = _clean(p['comment']);
    final icon = _icon(p['promo_type']?.toString());
    final bannerImage = _clean(p['banner_image']);

    // Условия — в том же порядке и с теми же формулировками, что на сайте.
    final terms = <String>[];

    final minOrder = _num(p['min_order_amount']);
    if (minOrder > 0) {
      terms.add('Минимальная сумма заказа: ${_fmtNum(minOrder)} ₽');
    }
    final sumFrom = _num(p['sum_from']);
    final sumTo = _num(p['sum_to']);
    if (sumFrom > 0) terms.add('Сумма от: ${_fmtNum(sumFrom)} ₽');
    if (sumTo > 0) terms.add('Сумма до: ${_fmtNum(sumTo)} ₽');

    final dateStart = _fmtDate(p['date_start']);
    final dateEnd = _fmtDate(p['date_end']);
    if (dateStart.isNotEmpty) terms.add('Действует с: $dateStart');
    if (dateEnd.isNotEmpty) terms.add('Действует до: $dateEnd');

    final timeStart = _cleanTime(p['time_start']);
    final timeEnd = _cleanTime(p['time_end']);
    if (timeStart.isNotEmpty || timeEnd.isNotEmpty) {
      terms.add(
          'Время: ${timeStart.isEmpty ? '00:00' : timeStart} - ${timeEnd.isEmpty ? '23:59' : timeEnd}');
    }

    final giftName = _clean(p['gift_product_name']);
    if (giftName.isNotEmpty) terms.add('🎁 Подарок: $giftName');

    final discount = _num(p['discount_value']);
    if (discount > 0) {
      final type = p['promo_type']?.toString() ?? '';
      terms.add(type.contains('percent')
          ? 'Скидка: ${_fmtNum(discount)}%'
          : 'Скидка: ${_fmtNum(discount)} ₽');
    }

    final onlyAuth = p['only_authorized'];
    if (onlyAuth == true || onlyAuth == 1) {
      terms.add('Только для авторизованных');
    }

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ⭐ Картинка акции (как на сайте, на всю ширину карточки).
          if (bannerImage.isNotEmpty)
            AspectRatio(
              aspectRatio: 2120 / 945,
              child: ProductImage(
                url: '${AppConfig.apiHost}/static/banners/$bannerImage',
                fit: BoxFit.cover,
                memCacheWidth: 800,
              ),
            ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(icon, style: const TextStyle(fontSize: 22)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(name,
                          style: const TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 15)),
                    ),
                  ],
                ),
                if (desc.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(desc,
                        style: const TextStyle(
                            fontSize: 13, color: Colors.black87)),
                  ),
                if (comment.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text('💬 $comment',
                        style: const TextStyle(
                            fontSize: 12, color: Color(0xFFe67e22))),
                  ),
                if (terms.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final t in terms)
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text(t,
                                style: const TextStyle(
                                    fontSize: 12,
                                    color: Color(0xFF7f8c8d))),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
