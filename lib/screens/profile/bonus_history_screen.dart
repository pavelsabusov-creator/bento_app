import 'package:flutter/material.dart';
import '../../widgets/no_refresh.dart';

import '../../services/order_service.dart';
import '../../widgets/no_refresh.dart';

class BonusHistoryScreen extends StatefulWidget {
  const BonusHistoryScreen({super.key});

  @override
  State<BonusHistoryScreen> createState() => _BonusHistoryScreenState();
}

class _BonusHistoryScreenState extends State<BonusHistoryScreen> {
  bool _loading = true;
  int _balance = 0;
  List<Map<String, dynamic>> _history = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final data = await OrderService.getBonusHistory(limit: 100);
      if (!mounted) return;
      setState(() {
        _balance = (data['bonus_balance'] is num)
            ? (data['bonus_balance'] as num).toInt()
            : 0;
        _history = (data['history'] as List<dynamic>? ?? [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      });
    } catch (e) {
      debugPrint('BonusHistory error: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  bool _isPositive(Map<String, dynamic> item) {
    final op = (item['operation_type'] ?? '').toString().toLowerCase();
    return op.contains('начисл') ||
        op.contains('приветствен') ||
        op.contains('возврат') ||
        op == 'accrual' ||
        op == 'welcome' ||
        op == 'refund';
  }

  String _formatDate(dynamic raw) {
    if (raw == null) return '';
    try {
      final d = DateTime.parse(raw.toString().replaceAll(' ', 'T'));
      return '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.${d.year} '
          '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
    } catch (_) {
      return raw.toString();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('История бонусов')),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: Color(0xFFFF9800)))
          : NoRefresh(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  // Баланс
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFFFF9800), Color(0xFFF57C00)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Column(
                      children: [
                        const Icon(Icons.card_giftcard, color: Colors.white, size: 40),
                        const SizedBox(height: 8),
                        Text('$_balance',
                            style: const TextStyle(
                                fontSize: 36,
                                fontWeight: FontWeight.bold,
                                color: Colors.white)),
                        const Text('бонусов на счету',
                            style: TextStyle(color: Colors.white70, fontSize: 14)),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  if (_history.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(40),
                      child: Column(
                        children: [
                          Icon(Icons.receipt_long, size: 60, color: Colors.grey),
                          SizedBox(height: 12),
                          Text('История операций пуста',
                              style: TextStyle(color: Colors.grey)),
                        ],
                      ),
                    )
                  else
                    Card(
                      child: Column(
                        children: _history.map((item) {
                          final positive = _isPositive(item);
                          final amount = (item['amount'] is num)
                              ? (item['amount'] as num).toInt()
                              : 0;
                          return ListTile(
                            leading: CircleAvatar(
                              backgroundColor:
                                  positive ? Colors.green.shade100 : Colors.red.shade100,
                              child: Icon(
                                positive ? Icons.add : Icons.remove,
                                color: positive ? Colors.green : Colors.red,
                              ),
                            ),
                            title: Text(
                              (item['operation_type'] ?? '').toString(),
                              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                            ),
                            subtitle: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if ((item['description'] ?? '').toString().isNotEmpty)
                                  Text(item['description'].toString(),
                                      style: const TextStyle(fontSize: 12)),
                                Text(_formatDate(item['created_at']),
                                    style: TextStyle(
                                        fontSize: 11, color: Colors.grey.shade600)),
                              ],
                            ),
                            trailing: Text(
                              '${positive ? '+' : '-'}$amount',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 16,
                                color: positive ? Colors.green : Colors.red,
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                ],
              ),
            ),
    );
  }
}