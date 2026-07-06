import 'dart:async';
import 'dart:math';
import 'dart:ui' show Color;

import '../models/event.dart';
import '../models/seating.dart';
import 'seating_realtime.dart';

/// Контракт билетного API. Реализуется двумя способами:
///  - [MockTicketsApi] — локальные демо-данные (сейчас).
///  - HttpTicketsApi — обращение к C#/.NET backend (когда появится).
///
/// Экраны зависят ТОЛЬКО от этого интерфейса, поэтому переключение
/// на реальный бэкенд не потребует переписывать UI.
abstract class TicketsApi {
  /// Каталог событий. [category] — ключ категории ('all' = без фильтра),
  /// [query] — поисковая строка.
  Future<List<Event>> fetchEvents({String category = 'all', String query = ''});

  /// Одно событие по id.
  Future<Event> fetchEvent(String id);

  /// Билеты текущего пользователя.
  Future<List<OwnedTicket>> fetchMyTickets();

  /// Оформление заказа. Возвращает созданные билеты.
  /// На реальном бэке здесь будет POST /orders.
  ///
  /// [email] и [phone] — контакт покупателя. Для Guest Checkout (PRD §11.2)
  /// это единственные обязательные поля; для Telcell Wallet приходят из
  /// авторизации.
  Future<List<OwnedTicket>> checkout({
    required String eventId,
    required Map<String, int> quantities,
    required PaymentMethod method,
    String? promoCode,
    String? email,
    String? phone,
  });

  /// Передача билета другому пользователю (PRD §5.5, US-03).
  /// QR оригинального владельца аннулируется, билет получает статус
  /// [TicketStatus.transferred]. Возвращает обновлённый билет.
  Future<OwnedTicket> transferTicket({
    required String ticketId,
    required String toContact,
  });

  /// Моментальный поиск получателя перед передачей билета.
  /// По контакту ([contact] — телефон или email) возвращает
  /// имя получателя, если такой пользователь есть, либо
  /// [RecipientLookup] с found=false. Используется для показа имени
  /// и подтверждения до фактической передачи.
  Future<RecipientLookup> lookupRecipient(String contact);

  /// Реакция покупателя на перенос события (Задача 4): подтвердить
  /// участие на новую дату. Билет переходит в [TicketStatus.rescheduledConfirmed].
  Future<OwnedTicket> confirmReschedule(String ticketId);

  /// Реакция покупателя на отмену/перенос (Задача 4): запросить
  /// возврат. Билет переходит в [TicketStatus.refunded].
  Future<OwnedTicket> requestRefund(String ticketId);

  // ── Схема зала ──────────────────────────────────────────────────────
  /// Схема мероприятия. null — если у события нет схемы зала (старые плюсики).
  Future<SeatingLayout?> getEventLayout(String eventId);

  /// Реалтайм-канал выбора мест (WebSocket / мок через Timer).
  SeatingRealtime openSeating(SeatingLayout layout, String eventId);

  /// Покупка выбранных мест по схеме зала.
  Future<List<OwnedTicket>> checkoutSeats({
    required Event event,
    required List<SeatModel> seats,
    required PaymentMethod method,
    required String sessionId,
    String? email,
    String? phone,
  });
}

enum PaymentMethod { wallet, card }

/// Результат поиска получателя перед передачей билета.
/// [found] — есть ли такой пользователь; [displayName] — его имя
/// (не null при found==true); [contact] — нормализованный контакт.
class RecipientLookup {
  final bool found;
  final String? displayName;
  final String contact;
  const RecipientLookup({
    required this.found,
    required this.contact,
    this.displayName,
  });
}

/// Жизненный цикл билета (PRD §5.5):
/// оплачен → использован / передан / возвращён / аннулирован.
///
/// Сценарии отмены/переноса события (Задача 4):
///  - [eventCancelled] — событие отменено, оформляется авто-возврат;
///  - [rescheduledPending] — событие перенесено, покупатель ещё не решил;
///  - [rescheduledConfirmed] — покупатель подтвердил участие на новую дату.
enum TicketStatus {
  paid,
  used,
  transferred,
  refunded,
  cancelled,
  eventCancelled,
  rescheduledPending,
  rescheduledConfirmed,
}

extension TicketStatusX on TicketStatus {
  /// QR действителен для прохода, пока билет активен. При переносе
  /// (pending/confirmed) билет остаётся действительным на новую дату
  /// (opt-out: даже без ответа). Недействителен при отмене/возврате.
  bool get qrValid =>
      this == TicketStatus.paid ||
      this == TicketStatus.rescheduledPending ||
      this == TicketStatus.rescheduledConfirmed;

  /// Билет требует внимания пользователя (перенос ждёт решения).
  bool get needsDecision => this == TicketStatus.rescheduledPending;
}

/// Сервисный сбор покупателя (booking fee, PRD §9.1) и расчёт стоимости.
/// На моках ставка фиксирована; на реальном бэке приходит с сервера
/// (настраивается Investor на уровне платформы/события).
class Fees {
  const Fees._();

  /// Ставка booking fee (2% от стоимости билетов).
  static const double bookingRate = 0.02;

  /// Сервисный сбор от суммы билетов.
  static int bookingFee(int subtotal) => (subtotal * bookingRate).round();

  /// Полная стоимость к оплате (PRD §9.3 — покупатель видит её до оплаты).
  static int grandTotal(int subtotal) => subtotal + bookingFee(subtotal);
}

/// Купленный билет (привязка события + типа + динамического QR-токена).
class OwnedTicket {
  final String id;
  final Event event;
  final String ticketTypeName;

  /// Серверный токен для динамического QR (PRD §5.5 Digital Ticket).
  final String qrToken;

  /// Текущий статус билета в его жизненном цикле.
  final TicketStatus status;

  /// Кому передан билет (email/телефон), если [status] == transferred.
  final String? transferredTo;

  const OwnedTicket({
    required this.id,
    required this.event,
    required this.ticketTypeName,
    required this.qrToken,
    this.status = TicketStatus.paid,
    this.transferredTo,
  });

  OwnedTicket copyWith({TicketStatus? status, String? transferredTo, Event? event}) {
    return OwnedTicket(
      id: id,
      event: event ?? this.event,
      ticketTypeName: ticketTypeName,
      qrToken: qrToken,
      status: status ?? this.status,
      transferredTo: transferredTo ?? this.transferredTo,
    );
  }
}

/// Демо-реализация на моках. Имитирует сетевую задержку,
/// чтобы UI сразу был готов к асинхронности.
///
/// Купленные билеты хранятся в памяти ([_owned]) и поэтому остаются
/// в разделе «Мои билеты» после покупки (в рамках сессии приложения).
class MockTicketsApi implements TicketsApi {
  static const _delay = Duration(milliseconds: 350);

  /// Билеты, купленные пользователем в этой сессии (новейшие — в конце).
  final List<OwnedTicket> _owned = [];

  @override
  Future<List<Event>> fetchEvents({
    String category = 'all',
    String query = '',
  }) async {
    await Future<void>.delayed(_delay);
    final q = query.trim().toLowerCase();
    return MockData.events.where((e) {
      final byCat = category == 'all' || e.category.key == category;
      // Поиск только по названию события (RU + AM), не по площадке.
      final byText = q.isEmpty ||
          e.title.toLowerCase().contains(q) ||
          e.titleAm.toLowerCase().contains(q);
      return byCat && byText;
    }).toList();
  }

  @override
  Future<Event> fetchEvent(String id) async {
    await Future<void>.delayed(_delay);
    return MockData.events.firstWhere((e) => e.id == id);
  }

  @override
  Future<List<OwnedTicket>> fetchMyTickets() async {
    await Future<void>.delayed(_delay);
    // Новейшие билеты — сверху списка.
    return _owned.reversed.toList();
  }

  @override
  Future<List<OwnedTicket>> checkout({
    required String eventId,
    required Map<String, int> quantities,
    required PaymentMethod method,
    String? promoCode,
    String? email,
    String? phone,
  }) async {
    await Future<void>.delayed(_delay);
    final event = MockData.events.firstWhere((e) => e.id == eventId);
    final result = <OwnedTicket>[];
    quantities.forEach((typeName, qty) {
      for (var i = 0; i < qty; i++) {
        final stamp = DateTime.now().microsecondsSinceEpoch;
        result.add(OwnedTicket(
          id: 'TT-${stamp.toString().substring(6)}',
          event: event,
          ticketTypeName: typeName,
          qrToken: 'demo-$eventId-$typeName-$i-$stamp',
        ));
      }
    });
    // Сохраняем покупку, чтобы билеты остались в «Мои билеты».
    _owned.addAll(result);
    return result;
  }

  @override
  Future<OwnedTicket> transferTicket({
    required String ticketId,
    required String toContact,
  }) async {
    await Future<void>.delayed(_delay);
    final i = _owned.indexWhere((t) => t.id == ticketId);
    if (i == -1) {
      throw StateError('{"error": "Билет не найден."}');
    }
    final current = _owned[i];
    // Зеркалим проверки backend: передавать можно только активный билет.
    if (current.status == TicketStatus.used) {
      throw StateError('{"error": "Билет уже использован — передача невозможна."}');
    }
    if (current.status == TicketStatus.transferred) {
      throw StateError('{"error": "Билет уже передан другому пользователю."}');
    }
    if (current.status != TicketStatus.paid) {
      throw StateError('{"error": "Билет недействителен."}');
    }
    // QR оригинального владельца аннулируется (US-03): билет переходит
    // в статус transferred и больше не действителен для прохода.
    final updated = current.copyWith(
      status: TicketStatus.transferred,
      transferredTo: toContact,
    );
    _owned[i] = updated;
    return updated;
  }

  /// Демо-реестр «известных» пользователей для поиска получателя.
  /// На реальном бэкенде это таблица AppUser; здесь — фиксированный
  /// набор, чтобы UI поиска работал и без сервера. Ключ —
  /// нормализованный контакт (телефон без пробелов / email в lower).
  static final Map<String, String> _knownUsers = {
    '+37491234567': 'Арам Петросян',
    '+37498765432': 'Лилит Аветисян',
    '+37477111222': 'Давид Саргсян',
    'aram@telcell.am': 'Арам Петросян',
    'lilit@telcell.am': 'Лилит Аветисян',
  };

  static String _normContact(String c) => c.trim().contains('@')
      ? c.trim().toLowerCase()
      : c.trim().replaceAll(' ', '');

  /// Регистрирует вошедшего пользователя в справочнике получателей,
  /// чтобы ему можно было передать билет (mock-режим). Вызывается при
  /// успешном входе. На реальном бэкенде поиск идёт через /api/users/lookup.
  static void registerKnownUser(String contact, String name) {
    final key = _normContact(contact);
    if (key.isEmpty) return;
    _knownUsers[key] = name.trim().isEmpty ? 'Пользователь' : name.trim();
  }

  @override
  Future<RecipientLookup> lookupRecipient(String contact) async {
    await Future<void>.delayed(_delay);
    final key = _normContact(contact);
    final name = _knownUsers[key];
    return RecipientLookup(
      found: name != null,
      displayName: name,
      contact: key,
    );
  }

  @override
  Future<OwnedTicket> confirmReschedule(String ticketId) async {
    await Future<void>.delayed(_delay);
    final i = _owned.indexWhere((t) => t.id == ticketId);
    if (i == -1) {
      throw StateError('{"error": "Билет не найден."}');
    }
    final current = _owned[i];
    if (current.status != TicketStatus.rescheduledPending) {
      throw StateError(
          '{"error": "Подтвердить участие можно только для перенесённого события."}');
    }
    final updated = current.copyWith(status: TicketStatus.rescheduledConfirmed);
    _owned[i] = updated;
    return updated;
  }

  @override
  Future<OwnedTicket> requestRefund(String ticketId) async {
    await Future<void>.delayed(_delay);
    final i = _owned.indexWhere((t) => t.id == ticketId);
    if (i == -1) {
      throw StateError('{"error": "Билет не найден."}');
    }
    final current = _owned[i];
    // Возврат доступен при переносе/отмене события, а также для обычного
    // оплаченного билета, если организатор включил Refund Guarantee (PRD §8).
    final ok = current.status == TicketStatus.rescheduledPending ||
        current.status == TicketStatus.eventCancelled ||
        (current.status == TicketStatus.paid &&
            current.event.refundGuarantee);
    if (!ok) {
      throw StateError(
          '{"error": "Возврат недоступен для этого билета."}');
    }
    final updated = current.copyWith(status: TicketStatus.refunded);
    _owned[i] = updated;
    return updated;
  }

  // ─── Схема зала (мок) ──────────────────────────────────────────────
  /// События, у которых включена схема зала (у остальных — плюсики).
  static const _seatingEvents = {'e1', 'e5'};

  /// Схема генерируется один раз на событие и кешируется на время сессии
  /// приложения — иначе повторное открытие экрана каждый раз строило бы
  /// новую случайную схему, и купленные места «оживали» бы снова.
  final Map<String, SeatingLayout> _layoutCache = {};

  @override
  Future<SeatingLayout?> getEventLayout(String eventId) async {
    await Future<void>.delayed(_delay);
    if (!_seatingEvents.contains(eventId)) return null;
    return _layoutCache.putIfAbsent(eventId, () => MockSeating.build(eventId));
  }

  @override
  SeatingRealtime openSeating(SeatingLayout layout, String eventId) =>
      MockSeatingRealtime(layout);

  @override
  Future<List<OwnedTicket>> checkoutSeats({
    required Event event,
    required List<SeatModel> seats,
    required PaymentMethod method,
    required String sessionId,
    String? email,
    String? phone,
  }) async {
    await Future<void>.delayed(_delay);
    final result = <OwnedTicket>[];
    for (final s in seats) {
      s.state = SeatState.sold;
      final stamp = DateTime.now().microsecondsSinceEpoch;
      result.add(OwnedTicket(
        id: 'TT-${stamp.toString().substring(6)}',
        event: event,
        ticketTypeName: '${s.kind.ru} · Ряд ${s.row} Место ${s.number}',
        qrToken: 'demo-${event.id}-seat-${s.id}',
      ));
    }
    _owned.addAll(result);
    return result;
  }

  // ─── Демо-хуки: отмена/перенос события (Задача 4 ↔ админка) ────────
  // Позволяют в mock-режиме проиграть отмену/перенос и увидеть
  // реакцию на экране «Мои билеты» без backend.

  /// Отменить событие: все активные билеты → eventCancelled.
  void debugCancelEvent(String eventId) {
    for (var i = 0; i < _owned.length; i++) {
      final t = _owned[i];
      if (t.event.id == eventId && t.status == TicketStatus.paid) {
        _owned[i] = t.copyWith(
          status: TicketStatus.eventCancelled,
          event: t.event.copyWith(status: EventStatus.cancelled),
        );
      }
    }
  }

  /// Перенести событие: активные билеты → rescheduledPending (72ч).
  void debugRescheduleEvent(String eventId, DateTime newDate) {
    final deadline = DateTime.now().add(const Duration(hours: 72));
    for (var i = 0; i < _owned.length; i++) {
      final t = _owned[i];
      if (t.event.id == eventId && t.status == TicketStatus.paid) {
        _owned[i] = t.copyWith(
          status: TicketStatus.rescheduledPending,
          event: t.event.copyWith(
            status: EventStatus.rescheduled,
            newDate: newDate,
            decisionDeadline: deadline,
          ),
        );
      }
    }
  }
}

/// Построитель тестовой схемы зала для мока (2 этажа, как в ТЗ).
class MockSeating {
  static const double _seat = 36;
  static const double _gap = 10;
  static final _rnd = Random();

  static SeatBlockModel _block({
    required String id,
    required SeatKind kind,
    required int rows,
    required int cols,
    required double cx,
    required double cy,
    required int price,
    required Color color,
    required int rowBase,
  }) {
    final w = cols * _seat + (cols - 1) * _gap;
    final h = rows * _seat + (rows - 1) * _gap;
    final seats = <SeatModel>[];
    var n = 1;
    for (var r = 0; r < rows; r++) {
      for (var c = 0; c < cols; c++) {
        final x = cx - w / 2 + _seat / 2 + c * (_seat + _gap);
        final y = cy - h / 2 + _seat / 2 + r * (_seat + _gap);
        seats.add(SeatModel(
          id: '$id-$r-$c',
          row: rowBase + r + 1,
          number: n++,
          kind: kind,
          price: price,
          color: color,
          x: x,
          y: y,
          // 20% мест — случайно проданы (серые).
          state: _rnd.nextDouble() < 0.2 ? SeatState.sold : SeatState.available,
        ));
      }
    }
    return SeatBlockModel(id: id, kind: kind, rotationDeg: 0, seats: seats);
  }

  static SeatingLayout build(String eventId) {
    final parter = FloorModel(
      id: 'f1',
      name: 'Партер',
      order: 0,
      stage: StageModel(x: 0, y: -230, width: 260, height: 64, label: 'СЦЕНА'),
      blocks: [
        _block(id: 'b1', kind: SeatKind.standard, rows: 5, cols: 8, cx: 0, cy: -60, price: 8000, color: const Color(0xFF6C63FF), rowBase: 0),
        _block(id: 'b2', kind: SeatKind.vip, rows: 3, cols: 4, cx: -220, cy: 150, price: 15000, color: const Color(0xFFFFD700), rowBase: 5),
        _block(id: 'b3', kind: SeatKind.sofa, rows: 2, cols: 3, cx: 220, cy: 150, price: 25000, color: const Color(0xFFFF6B6B), rowBase: 8),
      ],
    );
    final balkon = FloorModel(
      id: 'f2',
      name: 'Балкон',
      order: 1,
      stage: StageModel(x: 0, y: -180, width: 260, height: 64, label: 'СЦЕНА'),
      blocks: [
        _block(id: 'b4', kind: SeatKind.standard, rows: 4, cols: 10, cx: 0, cy: 40, price: 5000, color: const Color(0xFF6C63FF), rowBase: 0),
      ],
    );
    return SeatingLayout(eventId: eventId, hasSeatingPlan: true, floors: [parter, balkon]);
  }
}

/// Единая точка доступа к API.
///
/// По умолчанию — [MockTicketsApi] (работает без бэкенда).
/// Чтобы переключиться на реальный C# backend, в main.dart (или где
/// удобно) присвой:
///
///   Api.instance = HttpTicketsApi(baseUrl: 'http://localhost:5000');
///
/// Вся логика обязана работать одинаково в обоих режимах.
class Api {
  Api._();
  static TicketsApi instance = MockTicketsApi();
}
