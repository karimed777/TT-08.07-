import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'offline_store.dart';

/// Обмен офлайн-сканами между устройствами-валидаторами в одной локальной
/// сети (Wi-Fi без интернета) через UDP-broadcast. Работает даже если у
/// роутера на площадке вообще нет аплинка в интернет — важно, что все
/// устройства подключены к одной Wi-Fi.
///
/// Каждое устройство:
///  - рассылает broadcast сразу после своего офлайн-скана и повторяет
///    накопленную очередь раз в 3 сек (страховка от потери UDP-пакета или
///    от нового устройства, подключившегося позже);
///  - слушает пакеты от других устройств того же мероприятия и помечает
///    билет использованным локально (см. [OfflineStore.markPeerScanned]) —
///    так второй проход того же QR отклоняется за секунды, а не ждёт
///    восстановления интернета.
///
/// Это не заменяет серверный first-scan-wins (финальное слово всегда за
/// бэкендом при синхронизации), а резко сокращает окно гонки между
/// устройствами. Если broadcast в сети недоступен (запрещён роутером,
/// платформа не поддерживает) — молча отключается, офлайн-режим продолжает
/// работать как раньше, просто без ускоренного локального обмена.
class LocalPeerSync {
  static const _port = 45820;

  final String eventId;
  final String validatorId;
  final OfflineStore store;

  RawDatagramSocket? _socket;
  Timer? _rebroadcastTimer;

  LocalPeerSync({
    required this.eventId,
    required this.validatorId,
    required this.store,
  });

  Future<void> start() async {
    try {
      final socket = await RawDatagramSocket.bind(
          InternetAddress.anyIPv4, _port,
          reuseAddress: true, reusePort: true);
      socket.broadcastEnabled = true;
      socket.listen(_onEvent);
      _socket = socket;
      _rebroadcastTimer =
          Timer.periodic(const Duration(seconds: 3), (_) => _broadcastQueue());
    } catch (_) {
      // Порт занят или broadcast запрещён в этой сети/платформе — работаем
      // без локального синка, серверный first-scan-wins всё равно подстрахует.
    }
  }

  void _onEvent(RawSocketEvent event) {
    final socket = _socket;
    if (event != RawSocketEvent.read || socket == null) return;
    final dg = socket.receive();
    if (dg == null) return;
    try {
      final j = jsonDecode(utf8.decode(dg.data)) as Map<String, dynamic>;
      if (j['type'] != 'scan_announce') return;
      if (j['eventId'] != eventId) return;
      if (j['validatorId'] == validatorId) return; // своё же эхо
      final qr = j['qrCode'] as String?;
      final at = DateTime.tryParse(j['scannedAt'] as String? ?? '');
      if (qr == null || at == null) return;
      store.markPeerScanned(qr, at);
    } catch (_) {}
  }

  /// Вызывать сразу после успешного офлайн-скана — минимизирует окно гонки.
  void announce(String qrCode, DateTime scannedAt) {
    _send({
      'type': 'scan_announce',
      'eventId': eventId,
      'validatorId': validatorId,
      'qrCode': qrCode,
      'scannedAt': scannedAt.toUtc().toIso8601String(),
    });
  }

  void _broadcastQueue() {
    for (final s in store.pending) {
      announce(s.qrCode, s.scannedAt);
    }
  }

  void _send(Map<String, dynamic> payload) {
    final socket = _socket;
    if (socket == null) return;
    final bytes = utf8.encode(jsonEncode(payload));
    try {
      socket.send(bytes, InternetAddress('255.255.255.255'), _port);
    } catch (_) {}
  }

  void close() {
    _rebroadcastTimer?.cancel();
    _socket?.close();
    _socket = null;
  }
}
