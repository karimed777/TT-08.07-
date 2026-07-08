import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Сессия валидатора. Токен привязан к одному мероприятию на бэкенде —
/// новый вход нужен под каждое новое мероприятие.
class ValidatorSession extends ChangeNotifier {
  ValidatorSession._();

  static final ValidatorSession instance = ValidatorSession._();

  static const _kToken = 'validator_token';
  static const _kEventId = 'validator_event_id';
  static const _kEventTitle = 'validator_event_title';
  static const _kDisplayName = 'validator_display_name';

  String? _token;
  String? _eventId;
  String? _eventTitle;
  String? _displayName;

  String? get token => _token;
  String? get eventId => _eventId;
  String? get eventTitle => _eventTitle;
  String? get displayName => _displayName;

  bool get isLoggedIn => _token != null;

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    _token = p.getString(_kToken);
    _eventId = p.getString(_kEventId);
    _eventTitle = p.getString(_kEventTitle);
    _displayName = p.getString(_kDisplayName);
    notifyListeners();
  }

  Future<void> signIn({
    required String token,
    required String eventId,
    required String eventTitle,
    required String displayName,
  }) async {
    _token = token;
    _eventId = eventId;
    _eventTitle = eventTitle;
    _displayName = displayName;
    final p = await SharedPreferences.getInstance();
    await p.setString(_kToken, token);
    await p.setString(_kEventId, eventId);
    await p.setString(_kEventTitle, eventTitle);
    await p.setString(_kDisplayName, displayName);
    notifyListeners();
  }

  Future<void> signOut() async {
    _token = null;
    _eventId = null;
    _eventTitle = null;
    _displayName = null;
    final p = await SharedPreferences.getInstance();
    await p.remove(_kToken);
    await p.remove(_kEventId);
    await p.remove(_kEventTitle);
    await p.remove(_kDisplayName);
    notifyListeners();
  }
}
