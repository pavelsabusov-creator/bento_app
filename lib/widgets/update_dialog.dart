import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/app_version.dart';
import '../services/update_service.dart';
import 'app_dialog_close.dart';

// ⭐ Флаг: обновление запрошено в этой сессии ⭐
bool updateDialogShown = false;

/// ⭐ Диалог обновления.
///    Открывает страницу приложения в магазине (RuStore) по store_url.
///    Если обновление необязательное — есть кнопка «Позже» (пропустить до перезапуска).
class UpdateDialog extends StatefulWidget {
  final AppVersion remote;
  final bool forceUpdate;

  const UpdateDialog({
    super.key,
    required this.remote,
    this.forceUpdate = false,
  });

  @override
  State<UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<UpdateDialog> {
  bool _opening = false;
  String? _error;

  /// Открыть страницу обновления в магазине (RuStore).
  Future<void> _openStore() async {
    if (_opening) return;
    setState(() {
      _opening = true;
      _error = null;
    });

    final url = UpdateService.resolveStoreUrl(widget.remote);
    final uri = Uri.tryParse(url);

    if (uri == null || url.isEmpty) {
      if (mounted) {
        setState(() {
          _opening = false;
          _error = 'Ссылка на магазин не указана';
        });
      }
      return;
    }

    try {
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (mounted && !ok) setState(() => _error = 'Не удалось открыть магазин');
    } catch (e) {
      if (mounted) setState(() => _error = 'Не удалось открыть магазин: $e');
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !widget.forceUpdate, // обязательное обновление нельзя закрыть
      child: Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: Container(
          constraints: const BoxConstraints(maxWidth: 400),
          padding: const EdgeInsets.fromLTRB(24, 28, 24, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!widget.forceUpdate)
                Align(
                  alignment: Alignment.topRight,
                  child: AppDialogCloseButton(),
                ),
              Container(
                width: 72,
                height: 72,
                decoration: const BoxDecoration(
                  color: Color(0xFFFFF3E0),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.system_update,
                  color: Color(0xFFFF9800),
                  size: 40,
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'Доступно обновление',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF2C3E50),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Версия ${widget.remote.version}',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFFFF9800),
                ),
              ),
              const SizedBox(height: 16),

              if (widget.remote.releaseNotes.isNotEmpty)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8F9FA),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Что нового:',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF2C3E50),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        widget.remote.releaseNotes,
                        style: const TextStyle(
                          fontSize: 13,
                          color: Color(0xFF2C3E50),
                          height: 1.5,
                        ),
                      ),
                    ],
                  ),
                ),

              if (_error != null) ...[
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFEAEA),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFE74C3C)),
                  ),
                  child: Text(
                    _error!,
                    style: const TextStyle(
                      fontSize: 13,
                      color: Color(0xFFE74C3C),
                    ),
                  ),
                ),
              ],

              const SizedBox(height: 20),

              SizedBox(
                width: double.infinity,
                height: 52,
                child: FilledButton.icon(
                  onPressed: _opening ? null : _openStore,
                  icon: _opening
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            color: Colors.white,
                            strokeWidth: 2,
                          ),
                        )
                      : const Icon(Icons.open_in_new),
                  label: const Text(
                    'Обновить',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF27AE60),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),

              if (widget.forceUpdate) ...[
                const SizedBox(height: 10),
                const Text(
                  'Обновление обязательно для продолжения работы',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12,
                    color: Color(0xFF95A5A6),
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ] else ...[
                const SizedBox(height: 10),
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Позже'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
