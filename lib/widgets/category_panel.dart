import 'package:flutter/material.dart';

import '../models/category.dart';

/// Закреплённая сверху панель с деревом категорий
/// (в стиле нижнего меню: серый фон #E8E8E8).
class CategoryPanel extends StatefulWidget {
  final List<AppCategory> tree;
  final int? selectedId;
  final ValueChanged<int?> onSelect;
  final ValueChanged<String> onSearch;
  final String search;

  static const double collapsedHeight = 64;

  const CategoryPanel({
    super.key,
    required this.tree,
    required this.selectedId,
    required this.onSelect,
    required this.onSearch,
    this.search = '',
  });

  @override
  State<CategoryPanel> createState() => CategoryPanelState();
}

class CategoryPanelState extends State<CategoryPanel> {
  bool expanded = false;
  bool _searchOpen = false;
  final _searchCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();
  final Set<int> _expandedCats = <int>{};

  // ── Цвета в стиле нижнего меню ──
  static const Color _bg = Color(0xFFE8E8E8);
  static const Color _border = Color(0xFFD0D0D0);
  static const Color _iconInactive = Color(0xFF666666);
  static const Color _text = Color(0xFF333333);
  static const Color _orange = Color(0xFFFF9800);

  @override
  void initState() {
    super.initState();
    _searchCtrl.text = widget.search;
    if (widget.selectedId != null) _expandParents(widget.selectedId!);
  }

  @override
  void didUpdateWidget(covariant CategoryPanel old) {
    super.didUpdateWidget(old);
    if (old.search != widget.search && _searchCtrl.text != widget.search) {
      _searchCtrl.text = widget.search;
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _expandParents(int catId) {
    final path = <int>[];
    bool find(List<AppCategory> list, int target, List<int> acc) {
      for (final c in list) {
        final newAcc = [...acc, c.id];
        if (c.id == target) { path.addAll(newAcc); return true; }
        if (find(c.children, target, newAcc)) return true;
      }
      return false;
    }
    if (find(widget.tree, catId, [])) {
      for (var i = 0; i < path.length - 1; i++) _expandedCats.add(path[i]);
    }
  }

  void toggleExpanded() => setState(() => expanded = !expanded);

  /// ⭐ Сброс при смене города: свернуть панель, закрыть все категории,
  ///    выключить поиск. Вызывается из CatalogScreen через GlobalKey.
  void reset() {
    if (!mounted) return;
    setState(() {
      expanded = false;
      _expandedCats.clear();
      _searchOpen = false;
      _searchCtrl.clear();
    });
  }

  void _toggleCat(int id) {
    setState(() {
      if (_expandedCats.contains(id)) { _expandedCats.remove(id); }
      else { _expandedCats.add(id); }
    });
  }

  void _collapseAfterSelect() {
    if (expanded) setState(() => expanded = false);
  }

  void _collapseParentsOf(int catId) {
    final path = <int>[];
    bool find(List<AppCategory> list, int target, List<int> acc) {
      for (final c in list) {
        final newAcc = [...acc, c.id];
        if (c.id == target) { path.addAll(newAcc); return true; }
        if (find(c.children, target, newAcc)) return true;
      }
      return false;
    }
    if (find(widget.tree, catId, [])) {
      for (var i = 0; i < path.length - 1; i++) {
        _expandedCats.remove(path[i]);
      }
    }
  }

  String get _selectedName {
    if (widget.search.isNotEmpty) return '🔍 Поиск: «${widget.search}»';
    if (widget.selectedId == null) return '';
    final c = _find(widget.tree, widget.selectedId!);
    return c == null ? '' : 'Выбрана категория: «${c.name}»';
  }

  AppCategory? _find(List<AppCategory> list, int id) {
    for (final c in list) {
      if (c.id == id) return c;
      final f = _find(c.children, id);
      if (f != null) return f;
    }
    return null;
  }

  void _toggleSearch() {
    setState(() {
      _searchOpen = !_searchOpen;
      if (!_searchOpen) { _searchCtrl.clear(); widget.onSearch(''); }
    });
  }

  @override
  Widget build(BuildContext context) {
    final hint = _selectedName;
    return Container(
      decoration: const BoxDecoration(
        color: _bg,
        border: Border(
          top: BorderSide(color: _border, width: 1),
          bottom: BorderSide(color: _border, width: 1),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // ── Заголовок + лупа + стрелка ──
          InkWell(
            onTap: toggleExpanded,
            child: Container(
              constraints: const BoxConstraints(minHeight: CategoryPanel.collapsedHeight),
              padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 8),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: IconButton(
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                      icon: Icon(_searchOpen ? Icons.close : Icons.search,
                          color: _iconInactive, size: 22),
                      onPressed: _toggleSearch,
                    ),
                  ),
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text('КАТЕГОРИИ И ТОВАРЫ',
                          style: TextStyle(color: Colors.black, fontSize: 15,
                              fontWeight: FontWeight.w800, letterSpacing: 0.5)),
                      const SizedBox(height: 2),
                      Text(
                        expanded ? 'Нажмите для скрытия меню' : 'Нажмите для показа меню',
                        style: const TextStyle(color: _text, fontSize: 10,
                            fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: Icon(
                      expanded ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down,
                      color: _iconInactive, size: 22,
                    ),
                  ),
                ],
              ),
            ),
          ),

          // ── Подпись выбранной категории — ОРАНЖЕВАЯ ──
          if (hint.isNotEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 3),
              decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: _border)),
              ),
              child: Text(hint,
                  style: const TextStyle(color: _orange, fontSize: 11,
                      fontWeight: FontWeight.w700),
                  maxLines: 1, overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center),
            ),

          // ── Поле поиска ──
          if (_searchOpen)
            Padding(
              padding: const EdgeInsets.fromLTRB(15, 8, 15, 8),
              child: TextField(
                controller: _searchCtrl,
                autofocus: true,
                onChanged: widget.onSearch,
                decoration: InputDecoration(
                  hintText: 'Поиск товаров...',
                  isDense: true,
                  filled: true,
                  fillColor: Colors.white,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(20),
                    borderSide: BorderSide.none,
                  ),
                ),
                style: const TextStyle(fontSize: 14, color: _text),
              ),
            ),

          // ── Дерево ──
          AnimatedSize(
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeInOut,
            alignment: Alignment.topCenter,
            child: expanded
                ? ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 360),
                    child: SingleChildScrollView(
                      controller: _scrollCtrl,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _allRow(),
                          ..._buildTree(widget.tree, 0),
                        ],
                      ),
                    ),
                  )
                : const SizedBox(width: double.infinity, height: 0),
          ),
        ],
      ),
    );
  }

  Widget _allRow() {
    final active = widget.selectedId == null;
    return InkWell(
      onTap: () {
        widget.onSelect(null);
        _collapseAfterSelect();
      },
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 10),
        decoration: BoxDecoration(
          color: active ? _orange.withOpacity(0.15) : Colors.transparent,
          border: const Border(bottom: BorderSide(color: _border)),
        ),
        child: Row(
          children: [
            Icon(Icons.grid_view,
                color: active ? _orange : _iconInactive, size: 14),
            const SizedBox(width: 6),
            Text('Все товары',
                style: TextStyle(
                    color: active ? _orange : _text,
                    fontSize: 14,
                    fontWeight: FontWeight.w700)),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildTree(List<AppCategory> list, int depth) {
    final out = <Widget>[];
    for (final c in list) {
      out.add(_node(c, depth));
      if (c.children.isNotEmpty && _expandedCats.contains(c.id)) {
        out.addAll(_buildTree(c.children, depth + 1));
      }
    }
    return out;
  }

  Widget _node(AppCategory c, int depth) {
    final hasKids = c.children.isNotEmpty;
    final active = widget.selectedId == c.id;
    final isRoot = depth == 0;
    final isOpen = _expandedCats.contains(c.id);

    return Container(
      decoration: BoxDecoration(
        color: active ? _orange.withOpacity(0.15) : Colors.transparent,
        border: const Border(bottom: BorderSide(color: _border)),
      ),
      child: Row(
        children: [
          if (hasKids)
            InkWell(
              onTap: () => _toggleCat(c.id),
              child: SizedBox(
                width: 32, height: 40,
                child: Center(
                  child: Text(
                    isOpen ? '▼' : '▶',
                    style: TextStyle(color: active ? _orange : _iconInactive,
                        fontSize: 11, fontWeight: FontWeight.bold),
                  ),
                ),
              ),
            )
          else
            const SizedBox(width: 32),

          Expanded(
            child: InkWell(
              onTap: () {
                if (hasKids) {
                  _toggleCat(c.id);
                } else {
                  _collapseParentsOf(c.id);
                  widget.onSelect(c.id);
                  _collapseAfterSelect();
                }
              },
              child: Padding(
                padding: EdgeInsets.only(
                  left: depth == 0 ? 0 : (depth * 16.0),
                  right: 15, top: 10, bottom: 10,
                ),
                child: Row(
                  children: [
                    Icon(Icons.local_offer,
                        color: active ? _orange : _iconInactive, size: 13),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        c.name,
                        style: TextStyle(
                          color: active ? _orange : _text,
                          fontSize: 14,
                          fontWeight: isRoot ? FontWeight.w700 : FontWeight.w400,
                        ),
                        maxLines: 1, overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}