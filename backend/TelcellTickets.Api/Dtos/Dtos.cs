using TelcellTickets.Api.Models;

namespace TelcellTickets.Api.Dtos;

// ─── Ответы ───────────────────────────────────────────────────────────

public record VenueDto(Guid Id, string Name, string NameAm, string City, string Address, string AddressAm, double Latitude, double Longitude);

public record TicketTypeDto(Guid Id, string Name, string NameAm, decimal Price, string Currency, int Available);

public record EventDto(
    Guid Id,
    string Title,
    string TitleAm,
    string Description,
    string DescriptionAm,
    string Category,
    DateTimeOffset StartsAt,
    string CoverColorHex,
    string? CoverImageUrl,
    bool IsFeatured,
    VenueDto Venue,
    IEnumerable<TicketTypeDto> TicketTypes,
    decimal MinPrice,
    // Refund Guarantee (PRD §8, Сценарий В): можно ли вернуть билет.
    bool RefundGuarantee = false,
    int RefundUntilHours = 24,
    // Жизненный цикл события: Active | Cancelled | Rescheduled.
    string Status = "Active",
    DateTimeOffset? NewStartsAt = null,
    DateTimeOffset? DecisionDeadline = null);

public record TicketDto(
    Guid Id,
    Guid EventId,
    string EventTitle,
    DateTimeOffset StartsAt,
    string VenueName,
    string TicketTypeName,
    decimal Price,
    string Currency,
    string QrToken,
    string Status,
    DateTimeOffset IssuedAt,
    string? TransferredTo = null,
    // Возврат разрешён для этого билета (наследуется от события).
    bool RefundGuarantee = false,
    int RefundUntilHours = 24,
    // Статус события (Cancelled/Rescheduled) + новая дата и дедлайн решения.
    string EventStatus = "Active",
    DateTimeOffset? NewStartsAt = null,
    DateTimeOffset? DecisionDeadline = null);

public record OrderResultDto(Guid OrderId, string Status, decimal Total, string Currency, IEnumerable<TicketDto> Tickets);

// ─── Запросы ──────────────────────────────────────────────────────────

/// <summary>Покупка: список (тип билета + количество) + покупатель.</summary>
public record CheckoutItemDto(Guid TicketTypeId, int Quantity);

public record CheckoutRequestDto(
    string BuyerName,
    string BuyerPhone,
    IEnumerable<CheckoutItemDto> Items,
    // ── Покупка по схеме зала ─────────────────────────────────────────────
    // Если непусто — берём именно эти места (они должны быть Reserved этой сессией).
    IReadOnlyList<Guid>? SelectedSeatIds = null,
    string? SessionId = null);

public record CheckInRequestDto(string QrToken);

/// <summary>Перенос события (админ): новая дата + опциональный дедлайн решения.</summary>
public record RescheduleRequestDto(DateTimeOffset NewStartsAt, DateTimeOffset? DecisionDeadline = null);

/// <summary>Передача билета другому пользователю (PRD §5.5, US-03).</summary>
public record TransferRequestDto(string ToContact);

/// <summary>Результат поиска получателя по контакту (телефон или email)
/// для передачи билета. Found=false означает, что такого
/// пользователя нет — передача невозможна (q_recipient_lookup:
/// показываем «пользователь не найден»).</summary>
public record RecipientLookupDto(bool Found, string? DisplayName, string Contact);

// ─── Авторизация (телефон/email + mock-OTP) ─────────────────────────────────

/// <summary>Регистрация нового пользователя.</summary>
public record RegisterDto(string DisplayName, string Email, string Phone);

/// <summary>Результат регистрации.</summary>
public record RegisterResultDto(bool Success, string? Error = null, string? DevCode = null);

/// <summary>Запрос на отправку кода (вход): email или телефон.</summary>
public record LoginRequestDto(string Contact);

/// <summary>Ответ на запрос кода. В dev-режиме код возвращается в DevCode.</summary>
public record LoginRequestResultDto(bool Sent, string? Error = null, string? DevCode = null);

/// <summary>Проверка кода и выдача сессии.</summary>
public record VerifyCodeDto(string Contact, string Code);

/// <summary>Профиль пользователя для клиента. IsAdmin=true только
/// для скрытого admin-входа — открывает админ-панель на клиенте.</summary>
public record UserDto(Guid Id, string DisplayName, string Phone, string? Email = null, bool IsAdmin = false);

/// <summary>Результат входа: токен сессии + профиль.</summary>
public record AuthResultDto(string Token, UserDto User);

// Старые DTO для совместимости
public record RequestOtpDto(string Phone, string? DisplayName = null);
public record RequestOtpResultDto(bool Sent, string? DevCode = null);
public record VerifyOtpDto(string Phone, string Code);

public record OrganizerRegisterDto(
    string Email,
    string Password,
    string OrganizerName,
    string ContactName,
    string Phone);

public record OrganizerLoginDto(string Email, string Password);

public record OrganizerDto(
    Guid Id,
    string Email,
    string OrganizerName,
    string ContactName,
    string Phone,
    bool IsAdmin);

public record OrganizerAuthResultDto(string Token, OrganizerDto Organizer);

public record OrganizerEventDto(
    Guid Id,
    string Title,
    string Description,
    string Category,
    DateTimeOffset StartsAt,
    string CoverColorHex,
    string? CoverImageUrl,
    string Status,
    Guid VenueId,
    string VenueName,
    string VenueCity,
    Guid? OrganizerId,
    bool HasSeatingPlan,
    int TicketsSold,
    DateTimeOffset CreatedAt);

public record SaveOrganizerEventDto(
    string Title,
    string? Description,
    string Category,
    DateTimeOffset StartsAt,
    Guid VenueId,
    string? CoverImageUrl,
    string? CoverColorHex,
    string Status);

public record EventBuyerDto(
    Guid UserId,
    string DisplayName,
    string Phone,
    string? Email,
    int TicketCount,
    decimal Total,
    DateTimeOffset LastPurchaseAt);

public record EventBuyersPageDto(
    int Total,
    int Page,
    int PageSize,
    IEnumerable<EventBuyerDto> Items);

// ─── Админка: создание/редактирование мероприятий ────────────────────────

/// <summary>Тип билета в запросе на создание/редактирование события.
/// Id=null — новый тип, добавляется; Id заполнен — обновление существующего.</summary>
public record TicketTypeInputDto(Guid? Id, string Name, string? NameAm, decimal Price, int Quantity);

public record SaveAdminEventDto(
    string Title,
    string? TitleAm,
    string? Description,
    string? DescriptionAm,
    string Category,
    DateTimeOffset StartsAt,
    Guid VenueId,
    string? CoverImageUrl,
    string? CoverColorHex,
    bool IsFeatured,
    string Status,
    List<TicketTypeInputDto>? TicketTypes);

public record AdminTicketTypeDto(Guid Id, string Name, string NameAm, decimal Price, int Quantity, int Sold);

/// <summary>Полная карточка события для формы редактирования в админке
/// (в отличие от публичного EventDto содержит Quantity/Sold, а не Available).</summary>
public record AdminEventDetailDto(
    Guid Id,
    string Title,
    string TitleAm,
    string Description,
    string DescriptionAm,
    string Category,
    DateTimeOffset StartsAt,
    Guid VenueId,
    string? CoverImageUrl,
    string CoverColorHex,
    bool IsFeatured,
    string Status,
    IEnumerable<AdminTicketTypeDto> TicketTypes);

// ─── Валидатор (контролёр на входе) ──────────────────────────────────────

public record ValidatorLoginDto(string Email, string Password);

public record ValidatorDto(Guid Id, string Email, string DisplayName, Guid EventId, string EventTitle);

public record ValidatorAuthResultDto(string Token, ValidatorDto Validator);

public record ValidatorScanRequestDto(string QrCode);

public record ValidatorScanResultDto(string Status, string? Seat = null, string? Holder = null);

public record ValidatorStatsDto(int Total, int Scanned, int Remaining);

/// <summary>Организатор/админ заводит аккаунт контролёра под своё мероприятие.</summary>
public record CreateValidatorDto(string Email, string Password, string DisplayName);

public record CreatedValidatorDto(Guid Id, string Email, string DisplayName, Guid EventId);

// ─── Офлайн-режим валидатора ─────────────────────────────────────────────

/// <summary>Билет в офлайн-манифесте: всё, что нужно для проверки без сети.</summary>
public record ManifestTicketDto(string QrToken, string Status, string Seat, string? Holder);

public record ValidatorManifestDto(Guid EventId, DateTimeOffset FetchedAt, IEnumerable<ManifestTicketDto> Tickets);

/// <summary>Один офлайн-скан: QR + время скана по часам устройства.</summary>
public record OfflineScanDto(string QrCode, DateTimeOffset ScannedAt);

public record ValidatorSyncRequestDto(List<OfflineScanDto> Scans);

/// <summary>Результат синка одного скана: ok / already_used / conflict / not_found.</summary>
public record SyncScanResultDto(string QrCode, string Status);

public record ValidatorSyncResultDto(IEnumerable<SyncScanResultDto> Results, ValidatorStatsDto Stats);

/// <summary>Конфликт двойного прохода для разбора в админке.</summary>
public record ScanConflictDto(
    Guid Id, Guid EventId, string EventTitle, string Seat, string? Holder,
    string WinnerValidator, DateTimeOffset WinnerScannedAt,
    string LoserValidator, DateTimeOffset LoserScannedAt,
    bool Resolved);
