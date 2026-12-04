import 'dart:async';

import 'package:socket_io_client/socket_io_client.dart' as io;

import '../config.dart';
import 'api.dart';

class RealtimeEvent {
  const RealtimeEvent(this.name, this.data);
  final String name;
  final Map<String, dynamic> data;
}

/// One authenticated WebSocket for live member positions, chat, alerts.
/// The server only pushes; all writes go through REST.
class Realtime {
  Realtime(this.api);
  final Api api;
  io.Socket? _socket;
  final _events = StreamController<RealtimeEvent>.broadcast();
  bool _wanted = false;

  Stream<RealtimeEvent> get events => _events.stream;
  Stream<RealtimeEvent> on(String name) => events.where((e) => e.name == name);

  static const _names = [
    'member', 'message', 'read', 'notification', 'circle_updated', 'circle_removed', 'places_updated', 'location_request',
  ];

  void connect() {
    _wanted = true;
    _socket?.dispose();
    final token = api.session.accessToken;
    if (token == null) return;
    final socket = io.io(
      AppConfig.apiBaseUrl,
      io.OptionBuilder()
          .setPath('/v1/realtime')
          .setTransports(['websocket'])
          .setAuth({'token': token})
          .disableAutoConnect()
          .enableReconnection()
          .setReconnectionDelay(1000)
          .setReconnectionDelayMax(15000)
          .build(),
    );
    for (final name in _names) {
      socket.on(name, (data) {
        if (data is Map) _events.add(RealtimeEvent(name, Map<String, dynamic>.from(data)));
      });
    }
    socket.onConnect((_) => _events.add(const RealtimeEvent('connected', {})));
    socket.onConnectError((err) async {
      // Access tokens are short-lived: refresh once and reconnect with the new one.
      if ('$err'.contains('unauthorized') && _wanted && await api.refresh()) connect();
    });
    _socket = socket..connect();
  }

  /// Ask the server to re-evaluate which circle rooms we belong to.
  void resubscribe() => _socket?.emit('resubscribe');

  void disconnect() {
    _wanted = false;
    _socket?.dispose();
    _socket = null;
  }
}
