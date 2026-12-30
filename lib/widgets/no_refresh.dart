import 'package:flutter/material.dart';

/// ⭐ Замена RefreshIndicator — БЕЗ pull-to-refresh.
/// Принимает onRefresh (для совместимости), но НЕ показывает индикатор.
/// Обновление — только через WebSocket.
class NoRefresh extends StatelessWidget {
  final Future<void> Function()? onRefresh;
  final Widget child;

  const NoRefresh({
    super.key,
    this.onRefresh,
    required this.child,
  });

  @override
  Widget build(BuildContext context) => child;
}