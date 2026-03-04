import 'dart:async';
import 'dart:convert';

import 'package:web_socket_channel/web_socket_channel.dart';

typedef WSEventHandler = void Function(String type, Map<String, dynamic> data);

class WSClient {
  WSClient(this._wsUrl);

  final String _wsUrl;
  WebSocketChannel? _channel;
  final _handlers = <WSEventHandler>[];
  Timer? _pingTimer;

  void connect(String token) {
    final uri = Uri.parse('$_wsUrl?token=$token');
    _channel = WebSocketChannel.connect(uri);
    _channel!.stream.listen(
      _onMessage,
      onDone: () => _scheduleReconnect(token),
      onError: (_) => _scheduleReconnect(token),
    );

    _pingTimer?.cancel();
    _pingTimer = Timer.periodic(
      const Duration(seconds: 25),
      (_) => send('ping', {}),
    );
  }

  void addHandler(WSEventHandler handler) {
    _handlers.add(handler);
  }

  void removeHandler(WSEventHandler handler) {
    _handlers.remove(handler);
  }

  void send(String type, Map<String, dynamic> data) {
    _channel?.sink.add(jsonEncode({'type': type, 'data': data}));
  }

  void _onMessage(dynamic raw) {
    try {
      final msg = jsonDecode(raw as String) as Map<String, dynamic>;
      final type = msg['type'] as String;
      final data = msg['data'] as Map<String, dynamic>? ?? {};
      for (final h in _handlers) {
        h(type, data);
      }
    } catch (_) {}
  }

  void _scheduleReconnect(String token) {
    Future.delayed(const Duration(seconds: 3), () => connect(token));
  }

  void dispose() {
    _pingTimer?.cancel();
    _channel?.sink.close();
  }
}
