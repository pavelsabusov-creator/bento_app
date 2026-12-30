import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';

import '../../api/api_client.dart';
import '../../config.dart';
import '../../services/reminder_service.dart';
import '../../services/snack_service.dart';

class ReviewFormScreen extends StatefulWidget {
  final int orderId;
  final String orderNumber;

  const ReviewFormScreen({
    super.key,
    required this.orderId,
    required this.orderNumber,
  });

  @override
  State<ReviewFormScreen> createState() => _ReviewFormScreenState();
}

class _ReviewFormScreenState extends State<ReviewFormScreen> {
  final _textCtrl = TextEditingController();
  final _picker = ImagePicker();

  int _rating = 5;
  String _sentiment = 'neutral';
  final List<XFile> _photos = [];
  bool _loading = false;
  String _error = '';

  @override
  void dispose() {
    _textCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickPhoto() async {
    if (_photos.length >= 5) {
      SnackService.error('Максимум 5 фото');
      return;
    }

    try {
      final files = await _picker.pickMultiImage(imageQuality: 100);
      if (files.isEmpty) return;
      if (!mounted) return;

      setState(() {
        final canAdd = 5 - _photos.length;
        _photos.addAll(files.take(canAdd));
      });
    } catch (e) {
      debugPrint('pickPhoto error: $e');
      if (!mounted) return;
      SnackService.error('Ошибка выбора фото: $e');
    }
  }

  void _removePhoto(int index) {
    setState(() => _photos.removeAt(index));
  }

  Future<void> _submit() async {
    final text = _textCtrl.text.trim();
    if (text.isEmpty) {
      setState(() => _error = 'Напишите текст отзыва');
      return;
    }

    setState(() {
      _loading = true;
      _error = '';
    });

    try {
      // ⭐ Авторизации: достаточно cookie ИЛИ JWT. Сервер определяет
      //    клиента по заказу (order_id), заголовки — для подстраховки ⭐
      final token = await AppConfig.getJwtToken();
      final cookie = await AppConfig.getSessionCookie();
      final hasToken = token != null && token.isNotEmpty;
      final hasCookie = cookie != null && cookie.isNotEmpty;

      debugPrint('REVIEW AUTH: token=$hasToken, cookie=$hasCookie');

      if (!hasToken && !hasCookie) {
        setState(() => _error = 'Вы не авторизованы');
        return;
      }

      final uri = Uri.parse('${AppConfig.apiHost}/api/reviews/create');
      final request = http.MultipartRequest('POST', uri);

      request.fields['order_id'] = widget.orderId.toString();
      request.fields['rating'] = _rating.toString();
      request.fields['sentiment'] = _sentiment;
      request.fields['text'] = text;

      for (final photo in _photos) {
        request.files.add(
          await http.MultipartFile.fromPath('photos', photo.path),
        );
      }

      final headers = <String, String>{
        'Accept': 'application/json, text/plain, */*',
        'Origin': AppConfig.apiHost,
        'Referer': '${AppConfig.apiHost}/',
      };
      if (hasCookie) headers['Cookie'] = cookie!;
      if (hasToken) headers['Authorization'] = 'Bearer $token';
      request.headers.addAll(headers);

      final streamed = await request.send().timeout(const Duration(seconds: 60));
      final response = await http.Response.fromStream(streamed);

      debugPrint('REVIEW RESPONSE: ${response.statusCode} ${response.body}');

      if (!mounted) return;

      if (response.statusCode >= 200 && response.statusCode < 300) {
        // Отзыв отправлен — снимаем запланированное напоминание об отзыве
        await ReminderService.cancelReviewReminder(widget.orderId);
        if (!mounted) return;
        Navigator.of(context).pop(true);
      } else {
        String msg = 'Ошибка ${response.statusCode}';
        try {
          final json = jsonDecode(response.body);
          if (json is Map && json['error'] != null) msg = json['error'].toString();
        } catch (_) {}
        setState(() => _error = msg);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Ошибка сети: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }


  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Отзыв к заказу №${widget.orderNumber}')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // ⭐ Оценка ⭐
            const Text('Оценка', style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(5, (i) {
                final star = i + 1;
                return IconButton(
                  icon: Icon(
                    star <= _rating ? Icons.star : Icons.star_border,
                    color: const Color(0xFFFF9800),
                    size: 36,
                  ),
                  onPressed: () => setState(() => _rating = star),
                );
              }),
            ),

            // ⭐ Тональность ⭐
            const SizedBox(height: 16),
            const Text('Впечатление', style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Row(
              children: [
                _sentimentChip('positive', '👍', 'Хорошо'),
                const SizedBox(width: 8),
                _sentimentChip('neutral', '😐', 'Нормально'),
                const SizedBox(width: 8),
                _sentimentChip('negative', '👎', 'Плохо'),
              ],
            ),

            // ⭐ Текст ⭐
            const SizedBox(height: 16),
            const Text('Текст отзыва', style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            TextField(
              controller: _textCtrl,
              maxLines: 5,
              decoration: const InputDecoration(
                hintText: 'Расскажите, что понравилось или что улучшить...',
                border: OutlineInputBorder(),
              ),
            ),

            // ⭐ Фото ⭐
            const SizedBox(height: 16),
            Row(
              children: [
                const Text('Фото', style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
                const Spacer(),
                Text('${_photos.length}/5', style: const TextStyle(fontSize: 12, color: Colors.grey)),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (int i = 0; i < _photos.length; i++)
                  Stack(
                    clipBehavior: Clip.none,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: Image.file(
                          File(_photos[i].path),
                          width: 80,
                          height: 80,
                          fit: BoxFit.cover,
                        ),
                      ),
                      Positioned(
                        top: -6,
                        right: -6,
                        child: GestureDetector(
                          onTap: () => _removePhoto(i),
                          child: Container(
                            decoration: const BoxDecoration(
                              color: Colors.red,
                              shape: BoxShape.circle,
                            ),
                            padding: const EdgeInsets.all(2),
                            child: const Icon(Icons.close, size: 14, color: Colors.white),
                          ),
                        ),
                      ),
                    ],
                  ),
                if (_photos.length < 5)
                  GestureDetector(
                    onTap: _pickPhoto,
                    child: Container(
                      width: 80,
                      height: 80,
                      decoration: BoxDecoration(
                        color: Colors.grey.shade100,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.grey.shade300),
                      ),
                      child: const Icon(Icons.add_a_photo, color: Colors.grey),
                    ),
                  ),
              ],
            ),

            // ⭐ Ошибка ⭐
            if (_error.isNotEmpty) ...[
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.red.shade50,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.red),
                ),
                child: Text(_error, style: TextStyle(color: Colors.red.shade900)),
              ),
            ],

            // ⭐ Кнопка ⭐
            const SizedBox(height: 24),
            FilledButton(
              onPressed: _loading ? null : _submit,
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFFF9800),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 16),
              ),
              child: _loading
                  ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                  : const Text('Отправить отзыв', style: TextStyle(fontSize: 16)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sentimentChip(String value, String emoji, String label) {
    final selected = _sentiment == value;
    final color = value == 'positive'
        ? Colors.green
        : value == 'negative'
            ? Colors.red
            : Colors.grey;

    return Expanded(
      child: InkWell(
        onTap: () => setState(() => _sentiment = value),
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: selected ? color.withOpacity(0.15) : Colors.white,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: selected ? color : Colors.grey.shade300, width: 2),
          ),
          child: Column(
            children: [
              Text(emoji, style: const TextStyle(fontSize: 20)),
              const SizedBox(height: 2),
              Text(label, style: TextStyle(fontSize: 11, color: selected ? color : Colors.grey, fontWeight: FontWeight.bold)),
            ],
          ),
        ),
      ),
    );
  }
}