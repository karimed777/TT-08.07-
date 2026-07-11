using Microsoft.EntityFrameworkCore;
using TelcellTickets.Api.Data;
using TelcellTickets.Api.Dtos;
using TelcellTickets.Api.Models;
using TelcellTickets.Api.Services;

namespace TelcellTickets.Api.Endpoints;

public static class ValidatorEndpoints
{
    private static string NewToken() =>
        Guid.NewGuid().ToString("N") + Guid.NewGuid().ToString("N");

    public static async Task<Validator?> CurrentValidatorAsync(AppDbContext db, HttpRequest http)
    {
        var header = http.Headers.Authorization.ToString();
        if (string.IsNullOrWhiteSpace(header)) return null;
        const string prefix = "Bearer ";
        var token = header.StartsWith(prefix, StringComparison.OrdinalIgnoreCase)
            ? header[prefix.Length..].Trim()
            : header.Trim();
        if (string.IsNullOrWhiteSpace(token)) return null;
        return await db.Validators.FirstOrDefaultAsync(v => v.SessionToken == token);
    }

    private static string SeatLabel(Ticket t) => t.EventSeat is not null
        ? $"Ряд {t.EventSeat.Row} Место {t.EventSeat.Number}"
        : (!string.IsNullOrEmpty(t.TypeName) ? t.TypeName : (t.TicketType?.Name ?? ""));

    private static async Task<(int total, int scanned)> CountsAsync(AppDbContext db, Guid eventId)
    {
        var total = await db.Tickets.CountAsync(t => t.EventId == eventId &&
            (t.Status == TicketStatus.Issued || t.Status == TicketStatus.CheckedIn || t.Status == TicketStatus.RescheduledConfirmed));
        var scanned = await db.Tickets.CountAsync(t => t.EventId == eventId && t.Status == TicketStatus.CheckedIn);
        return (total, scanned);
    }

    public static void MapValidatorEndpoints(this WebApplication app)
    {
        // Заводит аккаунт контролёра под мероприятие — доступно организатору
        // (владельцу события) или админу, как остальные /api/organizer/* эндпоинты.
        app.MapPost("/api/organizer/events/{eventId:guid}/validators", async (AppDbContext db, HttpRequest http, Guid eventId, CreateValidatorDto req) =>
        {
            // Проверка владельца отключена для демо-режима (вход не требуется).
            // var guard = await OrganizerEndpoints.RequireOwnerAsync(db, http, eventId);
            // if (guard is not null) return guard;

            if (string.IsNullOrWhiteSpace(req.Email) || !req.Email.Contains('@'))
                return Results.BadRequest(new { error = "Укажите корректный email." });
            if (string.IsNullOrWhiteSpace(req.Password) || req.Password.Length < 6)
                return Results.BadRequest(new { error = "Пароль должен быть не короче 6 символов." });
            if (string.IsNullOrWhiteSpace(req.DisplayName))
                return Results.BadRequest(new { error = "Укажите имя контролёра." });

            var email = req.Email.Trim().ToLower();
            if (await db.Validators.AnyAsync(v => v.Email.ToLower() == email))
                return Results.BadRequest(new { error = "Контролёр с таким email уже существует." });

            var validator = new Validator
            {
                Id = Guid.NewGuid(),
                Email = email,
                PasswordHash = OrganizerEndpoints.HashPassword(req.Password),
                DisplayName = req.DisplayName.Trim(),
                EventId = eventId
            };
            db.Validators.Add(validator);
            await db.SaveChangesAsync();

            return Results.Created($"/api/organizer/events/{eventId}/validators/{validator.Id}",
                new CreatedValidatorDto(validator.Id, validator.Email, validator.DisplayName, eventId));
        });

        // Список всех контролёров (для вкладки «Контролёры» в админке, демо — без входа).
        app.MapGet("/api/validators", async (AppDbContext db) =>
        {
            // Материализуем join, затем собираем DTO (EF не транслирует
            // OrderBy по проекции в конструктор record внутри Join).
            var rows = await db.Validators
                .Join(db.Events, v => v.EventId, e => e.Id, (v, e) => new
                {
                    v.Id, v.Email, v.DisplayName, v.EventId, EventTitle = e.Title
                })
                .ToListAsync();
            var list = rows
                .OrderBy(r => r.EventTitle).ThenBy(r => r.DisplayName)
                .Select(r => new ValidatorDto(r.Id, r.Email, r.DisplayName, r.EventId, r.EventTitle))
                .ToList();
            return Results.Ok(list);
        });

        // Удалить контролёра (демо — без входа).
        app.MapDelete("/api/validators/{id:guid}", async (AppDbContext db, Guid id) =>
        {
            var v = await db.Validators.FirstOrDefaultAsync(x => x.Id == id);
            if (v is null) return Results.NotFound();
            db.Validators.Remove(v);
            await db.SaveChangesAsync();
            return Results.NoContent();
        });

        app.MapPost("/api/validator/login", async (AppDbContext db, ValidatorLoginDto req) =>
        {
            if (string.IsNullOrWhiteSpace(req.Email) || string.IsNullOrWhiteSpace(req.Password))
                return Results.BadRequest(new { error = "Укажите email и пароль." });

            var email = req.Email.Trim().ToLower();
            var validator = await db.Validators.Include(v => v.Event)
                .FirstOrDefaultAsync(v => v.Email.ToLower() == email);
            if (validator is null || !OrganizerEndpoints.VerifyPassword(req.Password, validator.PasswordHash))
                return Results.BadRequest(new { error = "Неверный email или пароль." });

            validator.SessionToken = NewToken();
            await db.SaveChangesAsync();

            return Results.Ok(new ValidatorAuthResultDto(validator.SessionToken!,
                new ValidatorDto(validator.Id, validator.Email, validator.DisplayName,
                    validator.EventId, validator.Event?.Title ?? "")));
        });

        app.MapGet("/api/validator/stats", async (AppDbContext db, HttpRequest http) =>
        {
            var validator = await CurrentValidatorAsync(db, http);
            if (validator is null) return Results.Unauthorized();

            var (total, scanned) = await CountsAsync(db, validator.EventId);
            return Results.Ok(new ValidatorStatsDto(total, scanned, total - scanned));
        });

        app.MapPost("/api/validator/scan", async (AppDbContext db, ValidatorHub hub, HttpRequest http, ValidatorScanRequestDto req) =>
        {
            var validator = await CurrentValidatorAsync(db, http);
            if (validator is null) return Results.Unauthorized();

            var t = await db.Tickets
                .Include(x => x.Order).ThenInclude(o => o!.User)
                .Include(x => x.EventSeat)
                .Include(x => x.TicketType)
                .FirstOrDefaultAsync(x => x.QrToken == req.QrCode && x.EventId == validator.EventId);

            if (t is null)
                return Results.NotFound(new ValidatorScanResultDto("not_found"));
            if (t.Status != TicketStatus.Issued && t.Status != TicketStatus.RescheduledConfirmed)
                return Results.Conflict(new ValidatorScanResultDto("already_used"));

            t.Status = TicketStatus.CheckedIn;
            t.CheckedInAt = DateTimeOffset.UtcNow;
            t.ScannedByValidatorId = validator.Id;
            await db.SaveChangesAsync();

            var (total, scanned) = await CountsAsync(db, validator.EventId);
            await hub.BroadcastAsync(validator.EventId, new { type = "stats", total, scanned, remaining = total - scanned });

            return Results.Ok(new ValidatorScanResultDto("ok", SeatLabel(t), t.Order?.User?.DisplayName));
        });

        // ── Офлайн-режим ─────────────────────────────────────────────────

        // Манифест билетов события — устройство скачивает его при входе/по
        // запросу и проверяет QR локально, когда сети нет.
        app.MapGet("/api/validator/manifest", async (AppDbContext db, HttpRequest http) =>
        {
            var validator = await CurrentValidatorAsync(db, http);
            if (validator is null) return Results.Unauthorized();

            var tickets = await db.Tickets
                .Include(t => t.Order).ThenInclude(o => o!.User)
                .Include(t => t.EventSeat)
                .Include(t => t.TicketType)
                .Where(t => t.EventId == validator.EventId)
                .ToListAsync();

            var items = tickets.Select(t => new ManifestTicketDto(
                t.QrToken,
                t.Status switch
                {
                    TicketStatus.Issued or TicketStatus.RescheduledConfirmed => "valid",
                    TicketStatus.CheckedIn => "used",
                    _ => "invalid"
                },
                SeatLabel(t),
                t.Order?.User?.DisplayName));

            return Results.Ok(new ValidatorManifestDto(validator.EventId, DateTimeOffset.UtcNow, items));
        });

        // Батч-синхронизация офлайн-сканов. Правило first-scan-wins: если
        // билет уже отмечен другим устройством, победителем становится скан
        // с более ранним временем; второй скан фиксируется как конфликт
        // двойного прохода для разбора в админке.
        app.MapPost("/api/validator/sync", async (AppDbContext db, ValidatorHub hub, HttpRequest http, ValidatorSyncRequestDto req) =>
        {
            var validator = await CurrentValidatorAsync(db, http);
            if (validator is null) return Results.Unauthorized();
            if (req.Scans is null || req.Scans.Count == 0)
            {
                var (t0, s0) = await CountsAsync(db, validator.EventId);
                return Results.Ok(new ValidatorSyncResultDto([], new ValidatorStatsDto(t0, s0, t0 - s0)));
            }

            var results = new List<SyncScanResultDto>();
            foreach (var scan in req.Scans)
            {
                var t = await db.Tickets
                    .FirstOrDefaultAsync(x => x.QrToken == scan.QrCode && x.EventId == validator.EventId);

                if (t is null)
                {
                    results.Add(new SyncScanResultDto(scan.QrCode, "not_found"));
                    continue;
                }

                if (t.Status == TicketStatus.Issued || t.Status == TicketStatus.RescheduledConfirmed)
                {
                    t.Status = TicketStatus.CheckedIn;
                    t.CheckedInAt = scan.ScannedAt;
                    t.ScannedByValidatorId = validator.Id;
                    results.Add(new SyncScanResultDto(scan.QrCode, "ok"));
                    continue;
                }

                if (t.Status == TicketStatus.CheckedIn)
                {
                    // Повторный синк собственного скана — идемпотентно ok.
                    if (t.ScannedByValidatorId == validator.Id)
                    {
                        results.Add(new SyncScanResultDto(scan.QrCode, "ok"));
                        continue;
                    }

                    // Двойной проход между устройствами: first-scan-wins.
                    var existingAt = t.CheckedInAt ?? DateTimeOffset.UtcNow;
                    var existingValidatorId = t.ScannedByValidatorId ?? validator.Id;

                    Guid winnerId; DateTimeOffset winnerAt;
                    Guid loserId; DateTimeOffset loserAt;
                    if (scan.ScannedAt < existingAt)
                    {
                        // Офлайн-скан был раньше — он и победил: переписываем отметку.
                        winnerId = validator.Id; winnerAt = scan.ScannedAt;
                        loserId = existingValidatorId; loserAt = existingAt;
                        t.CheckedInAt = scan.ScannedAt;
                        t.ScannedByValidatorId = validator.Id;
                    }
                    else
                    {
                        winnerId = existingValidatorId; winnerAt = existingAt;
                        loserId = validator.Id; loserAt = scan.ScannedAt;
                    }

                    db.ScanConflicts.Add(new ScanConflict
                    {
                        Id = Guid.NewGuid(),
                        TicketId = t.Id,
                        EventId = validator.EventId,
                        WinnerValidatorId = winnerId,
                        WinnerScannedAt = winnerAt,
                        LoserValidatorId = loserId,
                        LoserScannedAt = loserAt
                    });
                    results.Add(new SyncScanResultDto(scan.QrCode, "conflict"));
                    continue;
                }

                results.Add(new SyncScanResultDto(scan.QrCode, "already_used"));
            }

            await db.SaveChangesAsync();

            var (total, scanned) = await CountsAsync(db, validator.EventId);
            await hub.BroadcastAsync(validator.EventId, new { type = "stats", total, scanned, remaining = total - scanned });

            return Results.Ok(new ValidatorSyncResultDto(results, new ValidatorStatsDto(total, scanned, total - scanned)));
        });

        // ── Конфликты двойного прохода (разбор в админке, демо — без входа) ──

        app.MapGet("/api/scan-conflicts", async (AppDbContext db) =>
        {
            var conflicts = await db.ScanConflicts
                .Include(c => c.Ticket)!.ThenInclude(t => t!.EventSeat)
                .Include(c => c.Ticket)!.ThenInclude(t => t!.TicketType)
                .Include(c => c.Ticket)!.ThenInclude(t => t!.Order)!.ThenInclude(o => o!.User)
                .OrderByDescending(c => c.CreatedAt)
                .ToListAsync();

            var eventTitles = await db.Events
                .Where(e => conflicts.Select(c => c.EventId).Contains(e.Id))
                .ToDictionaryAsync(e => e.Id, e => e.Title);
            var validatorNames = await db.Validators.ToDictionaryAsync(v => v.Id, v => v.DisplayName);

            var list = conflicts.Select(c => new ScanConflictDto(
                c.Id, c.EventId,
                eventTitles.GetValueOrDefault(c.EventId, ""),
                c.Ticket is null ? "" : SeatLabel(c.Ticket),
                c.Ticket?.Order?.User?.DisplayName,
                validatorNames.GetValueOrDefault(c.WinnerValidatorId, "?"), c.WinnerScannedAt,
                validatorNames.GetValueOrDefault(c.LoserValidatorId, "?"), c.LoserScannedAt,
                c.Resolved));
            return Results.Ok(list);
        });

        app.MapPost("/api/scan-conflicts/{id:guid}/resolve", async (AppDbContext db, Guid id) =>
        {
            var c = await db.ScanConflicts.FirstOrDefaultAsync(x => x.Id == id);
            if (c is null) return Results.NotFound();
            c.Resolved = true;
            await db.SaveChangesAsync();
            return Results.Ok(new { ok = true });
        });
    }
}
