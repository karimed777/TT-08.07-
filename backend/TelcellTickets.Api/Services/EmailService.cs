using System.Net;
using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Text.Json;
using QRCoder;

namespace TelcellTickets.Api.Services;

/// <summary>
/// Отправка писем через HTTP-API Resend (https://resend.com) вместо прямого SMTP.
/// Причина: прямые SMTP-соединения к Gmail (порты 587/465) на машине разработчика
/// обрывались на этапе TLS-рукопожатия (антивирус/файрвол режет SMTP TLS), а Resend
/// работает поверх обычного HTTPS (443), который у клиента точно не блокируется.
/// API-ключ — в конфигурации (в dev — через dotnet user-secrets, не в appsettings.json).
/// Если Resend:ApiKey не задан — письма не отправляются (см. IsConfigured), вызывающий
/// код в этом случае показывает код в ответе API как раньше (dev-режим).
/// </summary>
public class EmailService
{
    private readonly HttpClient _http;
    private readonly IConfiguration _config;
    private readonly ILogger<EmailService> _logger;

    public EmailService(HttpClient http, IConfiguration config, ILogger<EmailService> logger)
    {
        _http = http;
        _http.BaseAddress = new Uri("https://api.resend.com/");
        _config = config;
        _logger = logger;
    }

    public bool IsConfigured => !string.IsNullOrWhiteSpace(_config["Resend:ApiKey"]);

    public async Task SendOtpCodeAsync(string toEmail, string code)
    {
        if (!IsConfigured)
        {
            _logger.LogWarning("Resend не настроен — код {Code} не отправлен на {Email}", code, toEmail);
            return;
        }

        var html = $@"
            <div style=""font-family:Arial,sans-serif;font-size:16px;color:#222"">
              <p>Ваш код подтверждения для Telcell Tickets:</p>
              <p style=""font-size:32px;font-weight:700;letter-spacing:6px"">{WebUtility.HtmlEncode(code)}</p>
              <p style=""color:#888;font-size:13px"">Код действителен 5 минут. Если вы не запрашивали код — просто проигнорируйте это письмо.</p>
            </div>";

        await SendAsync(toEmail, "Код подтверждения — Telcell Tickets", html, attachments: null);
    }

    public async Task SendTicketsAsync(
        string toEmail,
        string eventTitle,
        DateTimeOffset startsAt,
        string venueName,
        IReadOnlyList<(string TypeName, string QrToken)> tickets)
    {
        if (!IsConfigured)
        {
            _logger.LogWarning("Resend не настроен — билеты не отправлены на {Email}", toEmail);
            return;
        }

        var html = new System.Text.StringBuilder();
        html.Append($@"
            <div style=""font-family:Arial,sans-serif;color:#222;max-width:480px"">
              <h2 style=""margin-bottom:4px"">{WebUtility.HtmlEncode(eventTitle)}</h2>
              <p style=""color:#666;margin-top:0"">{startsAt:dd.MM.yyyy HH:mm} · {WebUtility.HtmlEncode(venueName)}</p>
              <p>Спасибо за покупку! Покажите QR-код на входе — каждый билет действителен один раз.</p>");

        var qrGenerator = new QRCodeGenerator();
        var attachments = new List<object>();
        for (var i = 0; i < tickets.Count; i++)
        {
            var (typeName, qrToken) = tickets[i];
            var cid = $"qr{i}";
            var qrData = qrGenerator.CreateQrCode(qrToken, QRCodeGenerator.ECCLevel.Q);
            var pngBytes = new PngByteQRCode(qrData).GetGraphic(8);

            attachments.Add(new
            {
                filename = $"{cid}.png",
                content = Convert.ToBase64String(pngBytes),
                content_type = "image/png",
                content_id = cid
            });

            html.Append($@"
              <div style=""margin:20px 0;padding:16px;border:1px solid #eee;border-radius:8px;text-align:center"">
                <div style=""font-weight:600;margin-bottom:8px"">{WebUtility.HtmlEncode(typeName)}</div>
                <img src=""cid:{cid}"" width=""180"" height=""180"" alt=""QR"" />
              </div>");
        }
        html.Append("</div>");

        await SendAsync(toEmail, $"Ваши билеты — {eventTitle}", html.ToString(), attachments);
    }

    private async Task SendAsync(string toEmail, string subject, string html, List<object>? attachments)
    {
        var fromEmail = _config["Resend:FromEmail"] ?? "onboarding@resend.dev";
        var fromName = _config["Resend:FromName"] ?? "Telcell Tickets";

        var payload = new Dictionary<string, object?>
        {
            ["from"] = $"{fromName} <{fromEmail}>",
            ["to"] = new[] { toEmail },
            ["subject"] = subject,
            ["html"] = html
        };
        if (attachments is { Count: > 0 })
            payload["attachments"] = attachments;

        try
        {
            using var request = new HttpRequestMessage(HttpMethod.Post, "emails")
            {
                Content = JsonContent.Create(payload)
            };
            request.Headers.Authorization = new AuthenticationHeaderValue("Bearer", _config["Resend:ApiKey"]);

            var response = await _http.SendAsync(request);
            var body = await response.Content.ReadAsStringAsync();

            if (!response.IsSuccessStatusCode)
                _logger.LogError("Resend вернул ошибку {Status} при отправке на {To}: {Body}", response.StatusCode, toEmail, body);
            else
                _logger.LogInformation("Resend: письмо на {To} отправлено, ответ: {Body}", toEmail, body);
        }
        catch (Exception ex)
        {
            _logger.LogError(ex, "Не удалось отправить письмо на {To}", toEmail);
        }
    }
}
