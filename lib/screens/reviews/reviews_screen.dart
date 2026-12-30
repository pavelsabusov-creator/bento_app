import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config.dart';
import '../../services/auth_service.dart';
import '../../services/auth_state.dart';
import '../../widgets/no_refresh.dart';
import '../../widgets/product_image.dart';

class ReviewsScreen extends StatefulWidget {
  final VoidCallback? onOpenProfile;
  const ReviewsScreen({super.key, this.onOpenProfile});

  @override
  State<ReviewsScreen> createState() => _ReviewsScreenState();
}

class _ReviewsScreenState extends State<ReviewsScreen> {
  List<Map<String, dynamic>> _reviews = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final data = await AuthService.getPublicReviews();
      if (!mounted) return;
      setState(() => _reviews = data);
    } catch (e) {
      debugPrint('Reviews error: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _sentimentLabel(String s) {
    switch (s) {
      case 'positive':
        return '👍 Положительный';
      case 'negative':
        return '👎 Отрицательный';
      default:
        return '😐 Нейтральный';
    }
  }

  Color _sentimentColor(String s) {
    switch (s) {
      case 'positive':
        return Colors.green;
      case 'negative':
        return Colors.red;
      default:
        return Colors.grey;
    }
  }

  String _formatOrderDate(Map<String, dynamic> rv) {
    dynamic raw;
    final snap = rv['order_snapshot'];
    if (snap is Map) raw = snap['created_at'];
    raw ??= rv['created_at'];
    if (raw == null) return '';
    try {
      final d = DateTime.parse(raw.toString().replaceAll(' ', 'T'));
      final date =
          '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.${d.year}';
      return date;
    } catch (_) {
      return raw.toString();
    }
  }

  void _openPhoto(String currentPhoto, List<String> allPhotos) {
    final currentIndex = allPhotos.indexOf(currentPhoto);
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => _PhotoViewer(
          photos: allPhotos
              .map((p) => '${AppConfig.apiHost}/api/review-photo/$p')
              .toList(),
          initialIndex: currentIndex >= 0 ? currentIndex : 0,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthState>();
    final isAuth = auth.isAuthenticated;

    return Scaffold(
      appBar: AppBar(title: const Text('Отзывы и оценки')),
      body: _loading
          ? const Center(
              child: CircularProgressIndicator(color: Color(0xFFFF9800)))
          : _reviews.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(Icons.star_border,
                            size: 80, color: Colors.grey),
                        const SizedBox(height: 16),
                        const Text('Пока нет отзывов',
                            style: TextStyle(
                                fontSize: 18, fontWeight: FontWeight.w600)),
                        const SizedBox(height: 8),
                        const Text('Станьте первым, кто оставит отзыв!',
                            style: TextStyle(color: Colors.grey)),
                        const SizedBox(height: 24),
                        _reviewHint(isAuth),
                      ],
                    ),
                  ),
                )
              : NoRefresh(
                  onRefresh: _load,
                  child: ListView(
                    padding: const EdgeInsets.all(12),
                    children: [
                      _reviewHint(isAuth),
                      const SizedBox(height: 12),
                      ..._reviews.map(_reviewCard),
                    ],
                  ),
                ),
    );
  }

  Widget _reviewHint(bool isAuth) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF8E1),
        border: Border.all(color: const Color(0xFFFFCC80)),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          const Icon(Icons.info_outline, size: 20, color: Color(0xFFE65100)),
          const SizedBox(width: 8),
          Expanded(
            child: isAuth
                ? Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      const Text(
                        'Оставить отзыв можно в ',
                        style: TextStyle(
                            fontSize: 13, color: Color(0xFF856404)),
                      ),
                      GestureDetector(
                        onTap: widget.onOpenProfile,
                        child: const Text(
                          'История и профиль → Заказы',
                          style: TextStyle(
                            fontSize: 13,
                            color: Color(0xFFFF9800),
                            fontWeight: FontWeight.bold,
                            decoration: TextDecoration.underline,
                          ),
                        ),
                      ),
                    ],
                  )
                : const Text(
                    'Войдите в профиль, чтобы оставить отзыв',
                    style: TextStyle(fontSize: 13, color: Color(0xFF856404)),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _reviewCard(Map<String, dynamic> rv) {
    final rating = (rv['rating'] is num) ? (rv['rating'] as num).toInt() : 0;
    final stars = '★' * rating + '☆' * (5 - rating);
    final sentiment = (rv['sentiment'] ?? 'neutral').toString();
    final name = (rv['client_name'] ?? 'Клиент').toString();
    final text = (rv['text'] ?? '').toString();
    final orderDate = _formatOrderDate(rv);
    final orderNumber = (rv['order_number'] ?? '').toString();
    final photos = (rv['photos'] is List) ? (rv['photos'] as List) : [];
    final photoNames = photos.whereType<String>().toList();

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(name,
                          style: const TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 15)),
                      const SizedBox(height: 2),
                      Text(
                        orderDate,
                        style: const TextStyle(
                            fontSize: 12, color: Colors.grey),
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(stars,
                        style: const TextStyle(
                            color: Color(0xFFFF9800), fontSize: 16)),
                    Text(_sentimentLabel(sentiment),
                        style: TextStyle(
                            fontSize: 11,
                            color: _sentimentColor(sentiment),
                            fontWeight: FontWeight.w600)),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(text, style: const TextStyle(fontSize: 14, height: 1.5)),
            if ((rv['moderation_comment'] ?? '').toString().isNotEmpty)
              Container(
                margin: const EdgeInsets.only(top: 10),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFF0F8FF),
                  border: const Border(
                    left: BorderSide(color: Color(0xFF3498DB), width: 3),
                  ),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  'Ответ ресторана: ${rv['moderation_comment']}',
                  style: const TextStyle(fontSize: 13, color: Color(0xFF2C3E50)),
                ),
              ),
            if (photoNames.isNotEmpty) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: photoNames.map((p) {
                  final url = '${AppConfig.apiHost}/api/review-photo/$p';
                  return GestureDetector(
                    onTap: () => _openPhoto(p, photoNames),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: SizedBox(
                        width: 70,
                        height: 70,
                        child: ProductImage(
                          url: url,
                          cacheKey: p,
                          fit: BoxFit.cover,
                          memCacheWidth: 200,
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _PhotoViewer extends StatefulWidget {
  final List<String> photos;
  final int initialIndex;

  const _PhotoViewer({required this.photos, required this.initialIndex});

  @override
  State<_PhotoViewer> createState() => _PhotoViewerState();
}

class _PhotoViewerState extends State<_PhotoViewer> {
  late final PageController _ctrl;
  late int _index;

  @override
  void initState() {
    super.initState();
    _index = widget.initialIndex;
    _ctrl = PageController(initialPage: widget.initialIndex);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text('${_index + 1} / ${widget.photos.length}'),
        elevation: 0,
      ),
      body: PageView.builder(
        controller: _ctrl,
        itemCount: widget.photos.length,
        onPageChanged: (i) => setState(() => _index = i),
        itemBuilder: (_, i) {
          return InteractiveViewer(
            minScale: 1,
            maxScale: 4,
            child: Center(
              child: ProductImage(
                url: widget.photos[i],
                cacheKey: 'full_${widget.photos[i]}',
                fit: BoxFit.contain,
                memCacheWidth: 1200,
              ),
            ),
          );
        },
      ),
    );
  }
}