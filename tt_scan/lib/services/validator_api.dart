import 'dart:convert';
import 'package:http/http.dart' as http;

class ValidatorAuthResult {
  final String token;
  final String eventId;
  final String eventTitle;
  final String displayName;

  ValidatorAuthResult({
    required this.token,
    required this.eventId,
    required this.eventTitle,
    required this.displayName,
  });
}

class ValidatorStats {
  final int total;
  final int scanned;
  final int remaining;

  ValidatorStats({required this.total, required this.scanned, required this.remaining});
}

class ValidatorScanResult {
  final String status;
  final String? seat;
  final String? holder;

  ValidatorScanResult({required this.status, this.seat, this.holder});
}

/// Клиент бэкенда для валидатора. Тот же C# / .NET backend, что и у
/// покупательского приложения — просто другой набор эндпоинтов.
///
/// Для Android-эмулятора используй http://10.0.2.2:5000.
class ValidatorApi {
  final String baseUrl;
  final http.Client _client;

  /// Токен сессии валидатора (Bearer). null до входа.
  String? authToken;

  ValidatorApi({
    required this.baseUrl,
    this.authToken,
    http.Client? client,
  }) : _client = client ?? http.Client();

  Map<String, String> _headers([Map<String, String>? extra]) {
    final h = <String, String>{'Content-Type': 'application/json', ...?extra};
    if (authToken != null) h['Authorization'] = 'Bearer $authToken';
    return h;
  }

  Uri _u(String path, [Map<String, String>? q]) =>
      Uri.parse('$baseUrl$path').replace(queryParameters: q);

  void _ensureOk(http.Response res) {
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('API ${res.statusCode}: ${res.body}');
    }
  }

  Future<ValidatorAuthResult> login({required String email, required String password}) async {
    final res = await _client.post(
      _u('/api/validator/login'),
      headers: _headers(),
      body: jsonEncode({'email': email, 'password': password}),
    );
    _ensureOk(res);
    final j = jsonDecode(res.body) as Map<String, dynamic>;
    final v = j['validator'] as Map<String, dynamic>;
    return ValidatorAuthResult(
      token: j['token'] as String,
      eventId: v['eventId'] as String,
      eventTitle: v['eventTitle'] as String,
      displayName: v['displayName'] as String,
    );
  }

  Future<ValidatorStats> fetchStats() async {
    final res = await _client.get(_u('/api/validator/stats'), headers: _headers());
    _ensureOk(res);
    final j = jsonDecode(res.body) as Map<String, dynamic>;
    return ValidatorStats(
      total: j['total'] as int,
      scanned: j['scanned'] as int,
      remaining: j['remaining'] as int,
    );
  }

  /// Три исхода (ok/already_used/not_found) приходят с разными кодами
  /// (200/409/404), но всегда с телом {status, seat?, holder?} — читаем
  /// тело напрямую, не бросая исключение на 404/409.
  Future<ValidatorScanResult> scan(String qrCode) async {
    final res = await _client.post(
      _u('/api/validator/scan'),
      headers: _headers(),
      body: jsonEncode({'qrCode': qrCode}),
    );
    if (res.statusCode == 401) throw Exception('Сессия истекла, войдите заново.');
    final j = jsonDecode(res.body) as Map<String, dynamic>;
    return ValidatorScanResult(
      status: j['status'] as String,
      seat: j['seat'] as String?,
      holder: j['holder'] as String?,
    );
  }
}
