import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../models/product.dart';
import '../../services/cart_service.dart';
import '../../services/catalog_service.dart';
import '../../services/snack_service.dart';

class ProductSheet extends StatefulWidget {
  final Product product;
  const ProductSheet({super.key, required this.product});

  @override
  State<ProductSheet> createState() => _ProductSheetState();
}

class _ProductSheetState extends State<ProductSheet> {
  final Map<int, List<Modifier>> _selected = {};
  final ScrollController _listCtrl = ScrollController();
  bool _showScrollHint = false;

  int get _totalQty => _selected.values.fold(0, (s, l) => s + l.length);

  double get _totalPrice {
    var price = widget.product.price;
    for (final list in _selected.values) {
      price += list.fold(0.0, (s, m) => s + m.price);
    }
    return price;
  }

  @override
  void initState() {
    super.initState();
    _listCtrl.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkScroll());
  }

  @override
  void dispose() {
    _listCtrl.removeListener(_onScroll);
    _listCtrl.dispose();
    super.dispose();
  }

  void _onScroll() => _checkScroll();

  void _checkScroll() {
    if (!_listCtrl.hasClients) return;
    final pos = _listCtrl.position;
    final needsScroll = pos.maxScrollExtent > 4;
    final atBottom = pos.pixels >= pos.maxScrollExtent - 4;
    final show = needsScroll && !atBottom;
    if (show != _showScrollHint) {
      setState(() => _showScrollHint = show);
    }
  }

  void _toggle(ModifierGroup group, Modifier mod) {
    final list = _selected.putIfAbsent(group.id, () => []);
    final idx = list.indexWhere((m) => m.id == mod.id);
    if (idx != -1) {
      list.removeAt(idx);
    } else {
      if (group.maxSelect > 0 && list.length >= group.maxSelect) {
        SnackService.error('Максимум ${group.maxSelect} в группе "${group.name}"');
        return;
      }
      list.add(mod);
    }
    setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkScroll());
  }

  void _add() {
    for (final group in widget.product.modifierGroups) {
      final selected = _selected[group.id] ?? [];
      if (group.minSelect > 0 && selected.length < group.minSelect) {
        SnackService.error('В группе "${group.name}" выберите минимум ${group.minSelect}');
        return;
      }
    }
    final all = <Modifier>[];
    for (final list in _selected.values) {
      all.addAll(list);
    }
    context.read<CartService>().addWithModifiers(widget.product, all);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    // ⭐ Берём актуальный Product из CatalogService (по id) ⭐
    final catalog = context.watch<CatalogService>();
    final product = catalog.products.firstWhere(
      (p) => p.id == widget.product.id,
      orElse: () => widget.product,
    );
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      backgroundColor: Colors.transparent,
      elevation: 0,
      child: Container(
        constraints: BoxConstraints(
          maxWidth: 400,
          maxHeight: MediaQuery.of(context).size.height * 0.8,
        ),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // ── Заголовок ──
            Container(
              padding: const EdgeInsets.fromLTRB(16, 2, 4, 2),
              decoration: const BoxDecoration(color: Color(0xFFFF9800)),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      product.displayName,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                        color: Colors.black,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  IconButton(
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
                    icon: const Icon(Icons.close, color: Colors.black, size: 20),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),

            // ── Список модификаторов ──
            Flexible(
              child: ListView(
                controller: _listCtrl,
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
                shrinkWrap: true,
                children: [
                  if (product.modifierGroups.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 24),
                      child: Center(
                        child: Text('Нет модификаторов',
                            style: TextStyle(color: Colors.grey)),
                      ),
                    ),
                  for (final group in product.modifierGroups)
                    _groupBlock(group),
                ],
              ),
            ),

            // ── Плашка "Листайте вниз" ──
            if (_showScrollHint)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 12),
                color: const Color(0xFFFF9800),
                child: const Text(
                  '⇅ Листайте вниз ⇅',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: Colors.black,
                  ),
                ),
              ),

            // ── Низ: цена + кнопка ──
            Container(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              decoration: BoxDecoration(
                color: Colors.white,
                border: Border(top: BorderSide(color: Colors.grey.shade200)),
              ),
              child: Row(
                children: [
                  Text(
                    '${_totalPrice.toStringAsFixed(0)} ₽',
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFFFF9800),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: FilledButton(
                      onPressed: _add,
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF27AE60),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                      child: Text(
                        'Добавить${_totalQty > 0 ? " ($_totalQty)" : ""}',
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _groupBlock(ModifierGroup group) {
    final selectedCount = (_selected[group.id] ?? []).length;
    final maxS = group.maxSelect;
    final minS = group.minSelect;

    String counter;
    if (maxS > 0) {
      counter = '$selectedCount из $maxS';
    } else if (minS > 0) {
      counter = '$selectedCount (мин. $minS)';
    } else {
      counter = '$selectedCount';
    }

    bool minOk = minS == 0 || selectedCount >= minS;
    Color counterColor = minOk ? const Color(0xFF27AE60) : const Color(0xFFE67E22);

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ── Серый заголовок группы ──
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
            decoration: BoxDecoration(
              color: const Color(0xFFF0F4F8),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    group.name,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                      color: Color(0xFF2C3E50),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  counter,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: counterColor,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 2),

          // ── Чекбоксы: одна строка (название слева, цена справа) ──
          for (final mod in group.modifiers)
            CheckboxListTile(
              dense: true,
              contentPadding: const EdgeInsets.symmetric(horizontal: 4),
              visualDensity: const VisualDensity(horizontal: -4, vertical: -4),
              title: Row(
                children: [
                  Expanded(
                    child: Text(
                      mod.name,
                      style: const TextStyle(fontSize: 14),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '+${mod.price.toStringAsFixed(0)} ₽',
                    style: TextStyle(fontSize: 13, color: Colors.grey.shade600),
                  ),
                ],
              ),
              value: (_selected[group.id] ?? []).any((m) => m.id == mod.id),
              onChanged: (_) => _toggle(group, mod),
              activeColor: const Color(0xFFFF9800),
            ),
        ],
      ),
    );
  }
}
