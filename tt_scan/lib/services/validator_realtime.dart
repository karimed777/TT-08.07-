import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:web_socket_channel/web_socket_channel.dart';

import 'validator_api.dart';

/// WebSocket-клиент к /ws/validator?token=... — сервер сам берёт eventId
/// из токена (валидатор жёстко привязан к одному мероприятию).
///
/// сервер → клиент:
///   { type: "connected" }
///   { type: "stats", total, scanned, remaining }  — после каждого скана
class ValidatorRealtime {
  final String baseUrl;
  final String authToken;

  final _ctrl = StreamController<ValidatorStats>.broadcast();

  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _sub;
  bool _closed = false;
  int _reconnectAttempt = 0;
  Timer? _reconnectTimer;

  ValidatorRealtime({required this.baseUrl, required this.authToken}) {
    _connect();
  }

  Uri get _wsUri {
    final ws = baseUrl
        .replaceFirst(RegExp('^https'), 'wss')
        .replaceFirst(RegExp('^http'), 'ws');
    return Uri.parse('$ws/ws/validator').replace(queryParameters: {'token': authToken});
  }

  void _connect() {
    if (_closed) return;
    try {
      _channel = WebSocketChannel.connect(_wsUri);
      _sub = _channel!.stream.listen(
        _onMessage,
        onError: (_) => _scheduleReconnect(),
        onDone: _scheduleReconnect,
        cancelOnError: true,
      );
    } catch (_) {
      _scheduleReconnect();
    }
  }

  void _scheduleReconnect() {
    if (_closed) return;
    _sub?.cancel();
    _sub = null;
    _channel = null;
    final delay = Duration(seconds: min(15, 1 << min(_reconnectAttempt, 4)));
    _reconnectAttempt++;
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(delay, _connect);
  }

  void _onMessage(dynamic raw) {
    _reconnectAttempt = 0;
    Map<String, dynamic> j;
    try {
      j = jsonDecode(raw as String) as Map<String, dynamic>;
    } catch (_) {
      return;
    }
    if (j['type'] == 'stats') {
      _ctrl.add(ValidatorStats(
        total: j['total'] as int,
        scanned: j['scanned'] as int,
        remaining: j['remaining'] as int,
      ));
    }
  }

  Stream<ValidatorStats> get stats => _ctrl.stream;

  Future<void> close() async {
    _closed = true;
    _reconnectTimer?.cancel();
    await _sub?.cancel();
    await _channel?.sink.close();
    await _ctrl.close();
  }
}
