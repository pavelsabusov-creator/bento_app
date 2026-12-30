import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/web_socket_channel.dart';
import '../config.dart';

/// WebSocket для получения db_update с VPS в реальном времени.
class WsService {
  static final WsService instance = WsService._();
  WsService._();

  WebSocketChannel? _channel;
  StreamSubscription? _sub;
  Timer? _reconnectTimer;
  bool _connected = false;
  int _generation = 0;

  final _events = StreamController<Map<String, dynamic>>.broadcast();
  Stream<Map<String, dynamic>> get events => _events.stream;

  bool get connected => _connected;

  void _send(String data) {
    try {
      _channel?.sink.add(data);
    } catch (e) {
      debugPrint('WS send error: $e');
    }
  }

  void _cancelReconnect() {
    try {
      _reconnectTimer?.cancel();
    } catch (_) {}
    _reconnectTimer = null;
  }

  void _dropConnection() {
    final sub = _sub;
    _sub = null;
    if (sub != null) {
      try {
        sub.cancel().catchError((_) {});
      } catch (_) {}
    }
    final ch = _channel;
    _channel = null;
    if (ch != null) {
      try {
        ch.sink.close().catchError((_) {});
      } catch (_) {}
    }
  }

  void connect() {
    if (_connected || _channel != null) return;
    _cancelReconnect();
    final host = AppConfig.apiHost;
    if (host.isEmpty) return;

    final gen = ++_generation;
    try {
      // http(s) → ws(s)
      final wsUrl = host.replaceFirst('https://', 'wss://').replaceFirst('http://', 'ws://');
      final uri = Uri.parse('$wsUrl/socket.io/?EIO=4&transport=websocket');
      final channel = WebSocketChannel.connect(uri);
      _channel = channel;
      _connected = true;
      debugPrint('WS: подключение к $uri');

      _sub = channel.stream.listen(
        (data) {
          if (gen != _generation || _channel != channel) return;
          final str = data.toString();
          if (str.startsWith('0')) {
            // Socket.IO handshake — отправляем "40" (connect to namespace)
            _send('40');
          } else if (str.startsWith('40')) {
            debugPrint('WS: namespace connected');
          } else if (str.startsWith('42')) {
            // Событие: 42["db_update", {...}]
            try {
              final payload = str.substring(2);
              final parsed = jsonDecode(payload) as List;
              if (parsed.length >= 2 && parsed[0] == 'db_update') {
                final event = Map<String, dynamic>.from(parsed[1] as Map);
                debugPrint('WS db_update: ${event['table']} ${event['operation']}');
                if (!_events.isClosed) _events.add(event);
              }
            } catch (e) {
              debugPrint('WS parse error: $e');
            }
          } else if (str == '2') {
            // ping
            _send('3');
          }
        },
        onDone: () {
          if (gen != _generation) return;
          _connected = false;
          _channel = null;
          _sub = null;
          debugPrint('WS: disconnect');
          _scheduleReconnect();
        },
        onError: (e) {
          if (gen != _generation) return;
          _connected = false;
          _channel = null;
          _sub = null;
          debugPrint('WS error: $e');
          _scheduleReconnect();
        },
        cancelOnError: true,
      );
    } catch (e) {
      _connected = false;
      _channel = null;
      debugPrint('WS connect error: $e');
      _scheduleReconnect();
    }
  }

  void _scheduleReconnect() {
    if (_reconnectTimer?.isActive ?? false) return;
    _reconnectTimer = Timer(const Duration(seconds: 5), () {
      _reconnectTimer = null;
      debugPrint('WS: переподключение...');
      connect();
    });
  }

  /// ⭐ Переподключиться к актуальному apiHost.
  /// Вызывать при смене города или возвращении приложения.
  void reconnect() {
    _generation++;
    _connected = false;
    _cancelReconnect();
    _dropConnection();
    connect();
  }

  /// Отключиться (например, когда приложение свёрнуто).
  void disconnect() {
    _generation++;
    _connected = false;
    _cancelReconnect();
    _dropConnection();
  }
}
