import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'validator_api.dart';

/// Билет в офлайн-манифесте.
class ManifestTicket {
  final String qrToken;
  final String status; // valid / used / invalid
  final String seat;
  final String? holder;

  ManifestTicket({
    required this.qrToken,
    required this.status,
    required this.seat,
    this.holder,
  });

  Map<String, dynamic> toJson() =>
      {'q': qrToken, 's': status, 'seat': seat, 'h': holder};

  factory ManifestTicket.fromJson(Map<String, dynamic> j) => ManifestTicket(
        qrToken: j['q'] as String,
        status: j['s'] as String,
        seat: j['seat'] as String? ?? '',
        holder: j['h'] as String?,
      );
}

/// Отложенный скан, сделанный без сети.
class PendingScan {
  final String qrCode;
  final DateTime scannedAt;

  PendingScan({required this.qrCode, required this.scannedAt});

  Map<String, dynamic> toJson() =>
      {'q': qrCode, 'at': scannedAt.toUtc().toIso8601String()};

  factory PendingScan.fromJson(Map<String, dynamic> j) => PendingScan(
        qrCode: j['q'] as String,
        scannedAt: DateTime.parse(j['at'] as String),
      );
}

/// Офлайн-хранилище валидатора: кэш манифеста билетов + очередь сканов,
/// сделанных без сети. Всё в SharedPreferences (JSON) — для одного события
/// объём небольшой, а надёжности хватает.
///
/// Логика: скан сначала идёт на сервер; если сеть недоступна — проверяем QR
/// по локальному манифесту, помечаем локально использованным и кладём в
/// очередь. При восстановлении сети очередь уходит одним батчем на
/// /api/validator/sync (first-scan-wins разруливается на сервере).
class OfflineStore extends ChangeNotifier {
  OfflineStore._();
  static final OfflineStore instance = OfflineStore._();

  static const _kManifest = 'offline_manifest';
  static const _kQueue = 'offline_queue';
  static const _kFetchedAt = 'offline_manifest_at';

  final Map<String, ManifestTicket> _byQr = {};
  final List<PendingScan> _queue = [];
  // QR-коды, отсканированные локально (офлайн), но ещё не подтверждённые сервером.
  final Set<String> _locallyUsed = {};
  // QR-коды, о сканировании которых сообщило другое устройство по локальной
  // сети (LocalPeerSync) — не персистится, актуально только на время сессии.
  final Map<String, DateTime> _peerScanned = {};
  DateTime? _fetchedAt;

  bool get hasManifest => _byQr.isNotEmpty;
  DateTime? get fetchedAt => _fetchedAt;
  int get pendingCount => _queue.length;
  List<PendingScan> get pending => List.unmodifiable(_queue);

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    _byQr.clear();
    _queue.clear();
    _locallyUsed.clear();
    _peerScanned.clear();

    final rawManifest = p.getString(_kManifest);
    if (rawManifest != null) {
      try {
        for (final j in jsonDecode(rawManifest) as List) {
          final t = ManifestTicket.fromJson(j as Map<String, dynamic>);
          _byQr[t.qrToken] = t;
        }
      } catch (_) {}
    }

    final rawQueue = p.getString(_kQueue);
    if (rawQueue != null) {
      try {
        for (final j in jsonDecode(rawQueue) as List) {
          final s = PendingScan.fromJson(j as Map<String, dynamic>);
          _queue.add(s);
          _locallyUsed.add(s.qrCode);
        }
      } catch (_) {}
    }

    final at = p.getString(_kFetchedAt);
    _fetchedAt = at != null ? DateTime.tryParse(at) : null;
    notifyListeners();
  }

  /// Обновить кэш манифеста с сервера (вызывается при входе и вручную).
  Future<void> refreshManifest(ValidatorApi api) async {
    final manifest = await api.fetchManifest();
    _byQr.clear();
    for (final t in manifest) {
      _byQr[t.qrToken] = t;
    }
    _fetchedAt = DateTime.now();
    await _persist();
    notifyListeners();
  }

  /// Офлайн-проверка QR по кэшу. Возвращает результат в том же формате,
  /// что и онлайн-скан, плюс кладёт валидный скан в очередь синхронизации.
  /// Билет, о котором уже сообщило другое устройство по локальной сети
  /// (см. [markPeerScanned]), считается использованным — так второй проход
  /// того же QR отклоняется ещё до восстановления интернета.
  ValidatorScanResult scanOffline(String qrCode) {
    final t = _byQr[qrCode];
    if (t == null) return ValidatorScanResult(status: 'not_found');
    if (t.status != 'valid' ||
        _locallyUsed.contains(qrCode) ||
        _peerScanned.containsKey(qrCode)) {
      return ValidatorScanResult(status: 'already_used');
    }

    _locallyUsed.add(qrCode);
    _queue.add(PendingScan(qrCode: qrCode, scannedAt: DateTime.now()));
    _persist();
    notifyListeners();
    return ValidatorScanResult(status: 'ok', seat: t.seat, holder: t.holder);
  }

  /// Вызывается [LocalPeerSync] при получении broadcast-пакета от другого
  /// устройства-валидатора того же мероприятия в локальной сети.
  void markPeerScanned(String qrCode, DateTime scannedAt) {
    final existing = _peerScanned[qrCode];
    if (existing != null && existing.isBefore(scannedAt)) return;
    _peerScanned[qrCode] = scannedAt;
    notifyListeners();
  }

  /// Отправить очередь на сервер. Возвращает число синхронизированных сканов,
  /// либо null, если сети всё ещё нет.
  Future<int?> syncPending(ValidatorApi api) async {
    if (_queue.isEmpty) return 0;
    try {
      final sent = List<PendingScan>.from(_queue);
      await api.syncScans(sent);
      _queue.removeWhere(
          (s) => sent.any((x) => x.qrCode == s.qrCode && x.scannedAt == s.scannedAt));
      // Подтверждённые сканы помечаем использованными в манифесте.
      for (final s in sent) {
        final t = _byQr[s.qrCode];
        if (t != null && t.status == 'valid') {
          _byQr[s.qrCode] = ManifestTicket(
              qrToken: t.qrToken, status: 'used', seat: t.seat, holder: t.holder);
        }
      }
      await _persist();
      notifyListeners();
      return sent.length;
    } catch (_) {
      return null; // сети нет — попробуем позже
    }
  }

  Future<void> clear() async {
    _byQr.clear();
    _queue.clear();
    _locallyUsed.clear();
    _peerScanned.clear();
    _fetchedAt = null;
    final p = await SharedPreferences.getInstance();
    await p.remove(_kManifest);
    await p.remove(_kQueue);
    await p.remove(_kFetchedAt);
    notifyListeners();
  }

  Future<void> _persist() async {
    final p = await SharedPreferences.getInstance();
    await p.setString(
        _kManifest, jsonEncode(_byQr.values.map((t) => t.toJson()).toList()));
    await p.setString(
        _kQueue, jsonEncode(_queue.map((s) => s.toJson()).toList()));
    if (_fetchedAt != null) {
      await p.setString(_kFetchedAt, _fetchedAt!.toUtc().toIso8601String());
    }
  }
}
