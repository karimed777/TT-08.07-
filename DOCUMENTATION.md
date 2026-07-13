# Telcell Tickets — техническая документация

Полный технический справочник по проекту: архитектура, база данных, все
API-эндпоинты, оба Flutter-приложения, офлайн-режим, реалтайм, деплой.

Для быстрого старта см. [README_SETUP.md](README_SETUP.md) (разработчик) или
[FRIEND_TEST_GUIDE.md](FRIEND_TEST_GUIDE.md) (тестировщик). Тест-план по
контролёрам — [VALIDATOR_TEST_GUIDE.md](VALIDATOR_TEST_GUIDE.md).

---

## Содержание

1. [Обзор](#1-обзор)
2. [Технологии](#2-технологии)
3. [Структура репозитория](#3-структура-репозитория)
4. [База данных — сущности](#4-база-данных--сущности)
5. [Backend — API](#5-backend--api)
   - [5.1 События, поиск, карта](#51-события-поиск-карта)
   - [5.2 Авторизация покупателя](#52-авторизация-покупателя)
   - [5.3 Покупка и билеты](#53-покупка-и-билеты)
   - [5.4 Схемы залов — шаблоны](#54-схемы-залов--шаблоны)
   - [5.5 Схемы залов — под мероприятие](#55-схемы-залов--под-мероприятие)
   - [5.6 Организатор / кабинет](#56-организатор--кабинет)
   - [5.7 Админка мероприятий](#57-админка-мероприятий)
   - [5.8 Контролёр (валидатор)](#58-контролёр-валидатор)
   - [5.9 Загрузка файлов](#59-загрузка-файлов)
6. [Email — коды и билеты](#6-email--коды-и-билеты)
7. [Реалтайм (WebSocket)](#7-реалтайм-websocket)
8. [Покупательское приложение (lib/)](#8-покупательское-приложение-lib)
9. [tt_scan — приложение контролёра](#9-tt_scan--приложение-контролёра)
10. [Офлайн-режим — подробный разбор](#10-офлайн-режим--подробный-разбор)
11. [Админ-панель (веб)](#11-админ-панель-веб)
12. [Запуск и деплой](#12-запуск-и-деплой)
13. [Известные ограничения](#13-известные-ограничения)

---

## 1. Обзор

Сервис продажи билетов на мероприятия из трёх независимо запускаемых частей:

| Часть | Технология | Роль |
|---|---|---|
| **Покупательское приложение** | Flutter (web/mobile/desktop) | Каталог, покупка билетов (по типам или по схеме зала), QR-билеты, профиль |
| **Backend** | C# / .NET 8 | REST API + WebSocket для всех трёх клиентов + веб-админка |
| **tt_scan** | Flutter (Android/iOS) | Сканер QR для персонала на входе, с офлайн-режимом |

Все три части общаются с одной PostgreSQL базой через единый backend —
отдельных сервисов/микросервисов нет, это монолит с тремя UI-клиентами.

## 2. Технологии

- **Backend**: ASP.NET Core 8 **Minimal API** (без контроллеров — эндпоинты
  как лямбды в `Program.cs` и `Endpoints/*.cs`), Entity Framework Core 8 +
  Npgsql (PostgreSQL), Swagger/Swashbuckle, `System.Net.WebSockets` напрямую
  (без SignalR), `QRCoder` (генерация QR в письмах), HTTP-клиент к Resend API.
- **Покупательское приложение**: Flutter, `http` (REST), `web_socket_channel`
  (реалтайм мест), `shared_preferences` (сессия), `google_fonts`.
- **tt_scan**: Flutter, `mobile_scanner` (камера/распознавание QR),
  `web_socket_channel`, `shared_preferences`, `dart:io` `RawDatagramSocket`
  (UDP-broadcast для локальной синхронизации между устройствами).
- **Админка**: чистые HTML/CSS/JS без сборки и фреймворка
  (`wwwroot/admin/{index.html,app.js,api.js,editor.js,styles.css}`).
- **База данных**: PostgreSQL 16, миграции через `dotnet ef`, автоприменение
  при старте (`db.Database.Migrate()`), demo-данные через `DbSeeder`.

## 3. Структура репозитория

```
Telcell_Tickets_github/
├── lib/                                — покупательское Flutter-приложение
│   ├── main.dart                       — точка входа, kUseBackend/kApiBaseUrl
│   ├── screens/                        — 10 экранов (см. раздел 8)
│   ├── services/                       — API-клиенты, сессия, realtime
│   ├── models/                         — модели данных + mock-данные
│   ├── widgets/                        — переиспользуемые виджеты (ticket_card и т.п.)
│   └── theme/                          — фирменная палитра/шрифты
├── tt_scan/                            — приложение контролёра (отдельный Flutter-проект)
│   └── lib/
│       ├── screens/                    — login, home, scan
│       └── services/                   — validator_api, offline_store, local_peer_sync, ...
├── backend/TelcellTickets.Api/
│   ├── Program.cs                      — основные эндпоинты (~1300 строк)
│   ├── Endpoints/
│   │   ├── OrganizerEndpoints.cs       — кабинет организатора
│   │   └── ValidatorEndpoints.cs       — контролёр + офлайн-синк + конфликты
│   ├── Models/
│   │   ├── Entities.cs                 — Venue/Event/TicketType/AppUser/Order/Ticket/Validator/ScanConflict
│   │   └── SeatingEntities.cs          — схемы залов (шаблоны + копии под события)
│   ├── Dtos/Dtos.cs                    — все DTO запросов/ответов
│   ├── Data/AppDbContext.cs            — EF Core контекст, связи, каскады
│   ├── Services/
│   │   ├── EmailService.cs             — отправка писем через Resend
│   │   ├── SeatHub.cs / SeatReservationService.cs / ReservationCleanupService.cs — резервация+WS мест
│   │   └── ValidatorHub.cs             — WS-хаб счётчиков контролёра
│   ├── Migrations/                     — история схемы БД
│   └── wwwroot/admin/                  — веб-админка
├── db_dump.sql                         — снимок БД с готовыми схемами залов (опционально)
├── README.md, README_SETUP.md          — быстрый старт
├── FRIEND_TEST_GUIDE.md                — гайд для стороннего тестировщика
└── VALIDATOR_TEST_GUIDE.md             — гайд по тестированию офлайн-режима контролёра
```

## 4. База данных — сущности

### Продажи и события

| Сущность | Ключевые поля | Связи |
|---|---|---|
| `Venue` | Name, NameAm, City, Address, AddressAm, Latitude, Longitude | 1—N `Event` |
| `Event` | Title/TitleAm, Description/DescriptionAm, Category (enum), StartsAt, CoverColorHex, CoverImageUrl, IsFeatured, **Status** (Draft/Published/Cancelled/Rescheduled/Archived), NewStartsAt, DecisionDeadline, OrganizerId | N—1 `Venue`, 1—N `TicketType`, 1—1 `EventLayout` |
| `TicketType` | Name/NameAm, Price, Currency, Quantity, Sold, `Available` (computed = Quantity−Sold) | N—1 `Event` |
| `AppUser` | DisplayName, Phone, Email, City, IsAdmin, IsOrganizer, OrganizerName, PasswordHash, OtpCode, OtpExpiresAt, SessionToken | 1—N `Order` |
| `Order` | UserId, Total, Currency, Status (Pending/Paid/Failed/Refunded), PaidAt | N—1 `AppUser`, 1—N `Ticket` |
| `Ticket` | OrderId, TicketTypeId? (для «плюсиков») **или** EventSeatId? (для схемы зала) — взаимоисключающе, TypeName+Price (снимок на момент покупки), QrToken (уникальный), Status (Issued/CheckedIn/Transferred/Refunded/Cancelled/EventCancelled/RescheduledPending/RescheduledConfirmed), IssuedAt, CheckedInAt, TransferredTo/TransferredAt, ScannedByValidatorId | N—1 `Order`, `Event`, опц. `TicketType`/`EventSeat`, опц. `Validator` |
| `Validator` | Email, PasswordHash, DisplayName, EventId (один контролёр = одно мероприятие), SessionToken | N—1 `Event` |
| `ScanConflict` | TicketId, EventId, WinnerValidatorId+WinnerScannedAt, LoserValidatorId+LoserScannedAt, Resolved | N—1 `Ticket` |

### Схемы залов (два параллельных дерева — шаблон и копия под событие)

**Шаблон** (рисуется в админке, многоразовый):
`VenueLayout` (Name, VenueId) → `VenueFloor` (Name, Order) → `SeatBlock`
(SeatType, DefaultPrice/Color, CanvasX/Y, RotationDeg, Rows×SeatsPerRow) →
`Seat` (Row, Number, Price, Color, CanvasX/Y, IsActive). У каждого этажа
опционально одна `Stage` (сцена: CanvasX/Y, Width/Height, Label).

**Копия под мероприятие** (создаётся из шаблона при привязке, дальше живёт
независимо — правки шаблона не ломают уже идущие продажи):
`EventLayout` (EventId, VenueLayoutId?, HasSeatingPlan) → `EventFloor` →
`EventSeatBlock` → `EventSeat` (те же поля + **Status**: Available/Reserved/Sold,
ReservedByUserId, ReservedAt, OrderId). Плюс `EventStage`.

`SeatReservation` — лог активных резервов (SessionId, EventSeatId, ReservedAt,
ExpiresAt = +5 минут) для WebSocket-синхронизации; истёкшие резервы чистит
фоновый `ReservationCleanupService`.

### Enum'ы

```
EventCategory:  Concert, Theatre, Festival, Conference, Exhibition, Sport, Other
EventStatus:    Draft, Published, Cancelled, Rescheduled, Archived
TicketStatus:   Issued, CheckedIn, Transferred, Refunded, Cancelled,
                EventCancelled, RescheduledPending, RescheduledConfirmed
OrderStatus:    Pending, Paid, Failed, Refunded
SeatType:       Standard, VIP, Sofa, Standing, Disabled
SeatStatus:     Available, Reserved, Sold
```

Все enum'ы хранятся в БД как строки (`HasConversion<string>()`) — читаемо
при отладке через `psql`.

## 5. Backend — API

Базовый URL по умолчанию: `http://localhost:5000`. Авторизация — Bearer-токен
в заголовке `Authorization` (свой набор токенов у покупателя, организатора и
контролёра — три независимые системы сессий на одной таблице механизмов).
Swagger: `/swagger`.

### 5.1 События, поиск, карта

| Метод | Путь | Авторизация | Описание |
|---|---|---|---|
| GET | `/api/events` | нет | Список опубликованных событий. Query: `category, q, city, from, to, featured` |
| GET | `/api/events/{id}` | нет | Карточка события (`EventDto`, включает `Venue` + `TicketTypes` + refund-поля) |
| GET | `/api/map/events` | нет | События с координатами площадок — для экрана карты |

### 5.2 Авторизация покупателя

Email/телефон + одноразовый код (OTP). Код генерируется случайным 4-значным
числом (`GenerateOtp()`) и реально отправляется на email через Resend (см.
раздел 6); если Resend не настроен — код возвращается в ответе (`devCode`).

| Метод | Путь | Тело запроса | Ответ |
|---|---|---|---|
| POST | `/api/auth/register` | `{displayName, email, phone}` | `RegisterResultDto{success, error?, devCode?}` |
| POST | `/api/auth/login/request` | `{contact}` (email или телефон) | `LoginRequestResultDto{sent, error?, devCode?}` |
| POST | `/api/auth/login/verify` | `{contact, code}` | `AuthResultDto{token, user}` |
| GET | `/api/auth/me` | (Bearer) | `UserDto` |
| POST | `/api/auth/logout` | (Bearer) | `{ok: true}` |

Скрытый admin-вход: `contact = "+37400000000"`, `code = "9999"` — выдаёт
пользователя с `IsAdmin = true` (открывает админку на клиенте). Устаревшие,
но ещё живые эндпоинты для обратной совместимости: `POST /api/auth/request-otp`,
`POST /api/auth/verify-otp` (только по телефону, без email).

### 5.3 Покупка и билеты

**`POST /api/checkout`** — главный эндпоинт покупки, mock-оплата (проходит
мгновенно, без реального платёжного шлюза). Два режима в одном теле запроса:

```jsonc
// Режим "плюсики" (по типам билетов)
{
  "buyerName": "Ани", "buyerPhone": "+37411223344",
  "items": [{ "ticketTypeId": "<guid>", "quantity": 2 }]
}
// Режим "по схеме зала" (места должны быть Reserved этой же сессией)
{
  "buyerName": "Ани", "buyerPhone": "+37411223344",
  "items": [],
  "selectedSeatIds": ["<guid>", "<guid>"], "sessionId": "<session-guid>"
}
```

Ответ: `OrderResultDto{orderId, status, total, currency, tickets: TicketDto[]}`.
После успешной оплаты билеты с QR **автоматически уходят на email**
покупателя (если у него есть email и настроен Resend).

| Метод | Путь | Описание |
|---|---|---|
| GET | `/api/users/{phone}/tickets` | Все билеты покупателя по телефону |
| POST | `/api/checkin` | `{qrToken}` — одиночный скан QR (устаревший путь, актуальный флоу — `/api/validator/scan`, см. 5.8) |
| POST | `/api/tickets/{id}/transfer` | `{toContact}` — передать билет другому пользователю (аннулирует старый QR, выдаёт новый) |
| POST | `/api/tickets/{id}/request-refund` | Возврат билета (если разрешён политикой события) |
| POST | `/api/tickets/{id}/reschedule/confirm` | Подтвердить участие в перенесённую дату |
| POST | `/api/tickets/{id}/reschedule/refund` | Отказаться от участия при переносе → возврат |
| GET | `/api/users/lookup` | Поиск получателя по контакту (для передачи билета) |

### 5.4 Схемы залов — шаблоны

| Метод | Путь | Описание |
|---|---|---|
| GET | `/api/venues` | Список площадок |
| GET | `/api/venue-layouts` | Список шаблонов залов (с превью-данными) |
| GET | `/api/venue-layouts/{id}` | Полная структура шаблона (этажи → блоки → кресла) |
| POST | `/api/venue-layouts` | Создать шаблон |
| PUT | `/api/venue-layouts/{id}` | Полная перезапись шаблона (редактор в админке сохраняет весь граф целиком) |
| DELETE | `/api/venue-layouts/{id}` | Удалить шаблон |

### 5.5 Схемы залов — под мероприятие

| Метод | Путь | Описание |
|---|---|---|
| GET | `/api/events/{eventId}/layout` | Копия схемы зала конкретного события (с реалтайм-статусами мест) |
| POST | `/api/events/{eventId}/layout` | Создать копию из шаблона (или с нуля) для события |
| PUT | `/api/events/{eventId}/layout` | Перезаписать схему события |
| GET | `/api/events/{eventId}/layout/floors/{floorId}/seats` | Места конкретного этажа (для ленивой подгрузки на клиенте) |
| `WS` | `/ws/events/{eventId}/seats` | Реалтайм: выбор/резерв/продажа места → рассылка всем подключённым клиентам этого события |

Резервация места: клиент резервирует место (см. `SeatReservationService`) на
5 минут по `sessionId`; по истечении — фоновый `ReservationCleanupService`
освобождает его автоматически.

### 5.6 Организатор / кабинет

Отдельная роль поверх `AppUser` (`IsOrganizer = true`), своя пара
логин/пароль (PBKDF2-хэш, `OrganizerEndpoints.HashPassword/VerifyPassword`).

| Метод | Путь | Описание |
|---|---|---|
| POST | `/api/organizer/register` | Регистрация организации |
| POST | `/api/organizer/login` | Вход |
| GET | `/api/organizer/me` | Текущий профиль организатора |
| GET | `/api/organizer/events` | Свои события (админ видит все). Фильтры: `q, from, to, status, hasLayout, sort` |
| POST | `/api/organizer/events` | Создать событие |
| PUT | `/api/organizer/events/{id}` | Обновить событие (только владелец или админ — `RequireOwnerAsync`) |
| GET | `/api/organizer/events/{id}` | Карточка события для кабинета |
| GET | `/api/organizer/events/{id}/online` | Сколько людей сейчас смотрят схему зала (`SeatHub.OnlineCount`) |
| GET | `/api/organizer/events/{id}/buyers` | Список покупателей события с пагинацией (`q, page, pageSize`), сгруппировано по пользователю: кол-во билетов, сумма, дата последней покупки |

### 5.7 Админка мероприятий

| Метод | Путь | Описание |
|---|---|---|
| GET | `/api/admin/events` | Список всех событий (полные данные для формы) |
| GET | `/api/admin/events/{id}` | `AdminEventDetailDto` — с Quantity/Sold по каждому типу билета |
| POST | `/api/admin/events` | Создать событие с типами билетов |
| PUT | `/api/admin/events/{id}` | Обновить событие + типы билетов (по `Id` — обновление, без `Id` — добавление) |
| POST | `/api/admin/events/{id}/cancel` | Отменить событие → все билеты переходят в `EventCancelled` (авто-возврат) |
| POST | `/api/admin/events/{id}/reschedule` | Перенести на новую дату → билеты в `RescheduledPending`, покупатель решает (confirm/refund) до `DecisionDeadline` |

### 5.8 Контролёр (валидатор)

См. также раздел 10 (офлайн-режим) — здесь только справочник по API.

| Метод | Путь | Авторизация | Описание |
|---|---|---|---|
| POST | `/api/organizer/events/{eventId}/validators` | владелец/админ | Завести аккаунт контролёра под событие |
| GET | `/api/validators` | нет (демо-режим) | Список всех контролёров (админка) |
| DELETE | `/api/validators/{id}` | нет (демо-режим) | Удалить контролёра |
| POST | `/api/validator/login` | нет | `{email, password}` → `ValidatorAuthResultDto{token, validator}` |
| GET | `/api/validator/stats` | Bearer (validator) | `{total, scanned, remaining}` |
| POST | `/api/validator/scan` | Bearer (validator) | `{qrCode}` → онлайн-скан. 200 `ok` / 404 `not_found` / 409 `already_used` |
| GET | `/api/validator/manifest` | Bearer (validator) | Полный список билетов события со статусами — для офлайн-кэша |
| POST | `/api/validator/sync` | Bearer (validator) | `{scans: [{qrCode, scannedAt}]}` — батч офлайн-сканов, first-scan-wins |
| GET | `/api/scan-conflicts` | нет (демо-режим) | Все конфликты двойного прохода (админка) |
| POST | `/api/scan-conflicts/{id}/resolve` | нет (демо-режим) | Отметить конфликт разобранным |
| `WS` | `/ws/validator?token=...` | по токену в query | Реалтайм-счётчики между устройствами одного события |

### 5.9 Загрузка файлов

`POST /api/uploads` — загрузка изображения (обложка события), допустимы JPG/PNG/WEBP,
сохраняется в `wwwroot/uploads/`, возвращает `{url}`.

## 6. Email — коды и билеты

Отправка через **Resend** (`Services/EmailService.cs`) — HTTP-API поверх
HTTPS/443, а не прямой SMTP. Причина: прямые SMTP-соединения к Gmail (порты
587/465) на практике нестабильны — режутся антивирусами/файрволами клиента
(проверено на практике: `SmtpProtocolException`/`SslHandshakeException` сразу
после подключения). Resend работает поверх обычного HTTPS, который у клиента
гарантированно открыт (иначе не работал бы браузер).

- **Конфигурация**: `Resend:ApiKey` (секрет — только в `dotnet user-secrets`,
  никогда не в `appsettings.json`/репозитории), `Resend:FromEmail`,
  `Resend:FromName` (эти два — в `appsettings.json`, не секреты).
- **Fallback без ключа**: `EmailService.IsConfigured == false` → письмо не
  шлётся, код возвращается прямо в ответе API (`devCode`) — это специально,
  чтобы разработка без настройки почты не ломалась.
- **Код подтверждения**: генерируется случайно (`Random.Shared.Next(0,10000)`,
  4 цифры), письмо — простой HTML с крупным кодом.
- **Билеты**: после `POST /api/checkout` каждому билету генерируется QR
  PNG на лету (`QRCoder.PngByteQRCode`, без файловой системы), встраивается
  в письмо как inline-картинка (`content_id` + `cid:` в HTML).
- **Ограничение бесплатного тарифа**: без подтверждённого домена в Resend
  письма уходят только на email, которым зарегистрирован сам аккаунт Resend.
  Для реальных покупателей — Resend → Domains → добавить и подтвердить домен.

## 7. Реалтайм (WebSocket)

Оба хаба — собственная лёгкая реализация поверх `System.Net.WebSockets`
(`ConcurrentDictionary` реестр подключений), SignalR не используется.

- **`SeatHub`** (`/ws/events/{eventId}/seats`) — рассылает изменения статуса
  мест (`seat_reserved`, `seat_sold`, ...) всем клиентам, открывшим схему
  зала этого события. Также считает `OnlineCount` (сколько сейчас смотрят) —
  используется в кабинете организатора.
- **`ValidatorHub`** (`/ws/validator?token=...`) — после каждого скана
  (онлайн, или пачки при офлайн-синке) рассылает `{type: "stats", total,
  scanned, remaining}` всем устройствам-контролёрам этого события — счётчики
  на экранах обновляются сами, без перезапроса.

## 8. Покупательское приложение (`lib/`)

`main.dart`: `kUseBackend` (bool) переключает источник данных — `false` даёт
`MockTicketsApi`/`MockAuthApi` (полностью локальные демо-данные, backend не
нужен вообще), `true` — `HttpTicketsApi`/`HttpAuthApi` с реальным `kApiBaseUrl`.
**Сейчас `kUseBackend = true`.**

| Экран | Файл | Назначение |
|---|---|---|
| Онбординг | `onboarding_screen.dart` | Первый экран, фирменный индиго-фон |
| Каталог | `catalog_screen.dart` | Поиск, чипы категорий, лента событий |
| Поиск | `search_screen.dart` | Отдельный полноэкранный поиск |
| Карта | `map_screen.dart` | События на карте (координаты площадок) |
| Карточка события | `event_details_screen.dart` | Обложка, описание, типы билетов, sticky-кнопка «Купить» |
| Схема зала | `seating_plan_screen.dart` | Интерактивный выбор мест (этажи-вкладки, зум, тап-по-креслу) |
| Оформление/оплата | `checkout_screen.dart` | Корзина, mock-оплата |
| Мои билеты | `my_tickets_screen.dart` | Список билетов + полноэкранный QR (перфорированная карточка, `widgets/ticket_card.dart`) |
| Вход/регистрация | `auth_screen.dart` | Телефон/email + OTP, показывает `devCode` подсказкой в dev-режиме |
| Профиль | `profile_screen.dart` | Данные пользователя, выход |
| Домашний каркас | `home_shell.dart` | Нижняя навигация между вкладками |

Сервисы (`lib/services/`): `auth_api.dart` (Mock/Http), `tickets_api.dart` +
`http_tickets_api.dart` (Mock/Http), `session.dart` (персист токена/профиля),
`seating_realtime.dart` (WS-клиент к `/ws/events/{id}/seats`, частично ещё
эмулируется случайным миганием кресла раз в ~8 сек), `notifications.dart`.

## 9. tt_scan — приложение контролёра

Отдельный Flutter-проект (`tt_scan/`), не зависит от основного `lib/`. Один
аккаунт контролёра = один email/пароль = привязан к **одному** мероприятию
(на бэкенде — `Validator.EventId`).

`main.dart`: `kApiBaseUrl` — адрес backend. **Для реального телефона в
локальной Wi-Fi — IP компьютера в сети** (`http://192.168.x.x:5000`,
`localhost` на телефоне означает сам телефон), для Android-эмулятора —
`http://10.0.2.2:5000`.

| Экран | Файл | Назначение |
|---|---|---|
| Вход | `login_screen.dart` | Email + пароль |
| Главный | `home_screen.dart` | Счётчики «прошло/осталось», карточка офлайн-кэша (статус, кнопка синка, кнопка обновления манифеста), кнопка «Сканировать» |
| Скан | `scan_screen.dart` | Камера (`mobile_scanner`), полноэкранный результат (зелёный/красный оверлей, вибрация+звук) |

Сервисы (`tt_scan/lib/services/`):

| Файл | Назначение |
|---|---|
| `validator_api.dart` | HTTP-клиент ко всем `/api/validator/*` |
| `session.dart` | Персист токена, `validatorId`, `eventId`, `eventTitle`, `displayName` (`SharedPreferences`) |
| `offline_store.dart` | Локальный кэш манифеста + очередь офлайн-сканов + карта «кто сканировал по данным других устройств» (см. раздел 10) |
| `local_peer_sync.dart` | UDP-broadcast обмен сканами между устройствами по локальной Wi-Fi без интернета (см. раздел 10) |
| `validator_realtime.dart` | WS-клиент к `/ws/validator` — живые счётчики |

## 10. Офлайн-режим — подробный разбор

Контролёр может остаться без интернета на площадке, но обязан продолжать
пускать зрителей. Решение — в четыре уровня.

### Уровень 1 — локальный кэш (манифест)

При входе в аккаунт (пока есть сеть) вызывается `GET /api/validator/manifest` —
список **всех** билетов мероприятия с текущим статусом (`valid`/`used`/
`invalid`), сохраняется в `OfflineStore` (`SharedPreferences`, переживает
перезапуск приложения). Это снимок на момент скачивания — билеты, купленные
позже, сами в кэш не попадут. На главном экране есть кнопка 🔄 «Обновить
список билетов» — вручную подтянуть новые, пока есть сеть (иначе только
перелогин, который тоже триггерит повторное скачивание).

### Уровень 2 — офлайн-скан

Когда `POST /api/validator/scan` недоступен, `scan_screen.dart` откатывается
на `OfflineStore.scanOffline(qr)`: сверяет QR по локальному манифесту.
Валидный и ещё не отсканированный **на этом устройстве** билет — пропускает
и кладёт в очередь синхронизации (тоже персистится). Повторный скан того же
QR на этом же устройстве блокируется сразу, без сети.

### Уровень 3 — синхронизация с сервером (first-scan-wins)

Каждые **5 секунд** приложение выталкивает очередь через
`POST /api/validator/sync`. Правило на сервере: если билет уже отмечен
использованным (например, другим контролёром), но время скана из очереди
раньше существующей отметки — этот скан побеждает (переписывает отметку),
а проигравший фиксируется в таблице `ScanConflict` для ручного разбора в
админке («Контролёры» → «Двойные проходы», кнопка «Пометить разобранным»).

### Уровень 4 — прямой обмен между устройствами (LocalPeerSync)

Главный риск чистого офлайн-режима: **пока два контролёра оба без
интернета, они физически не знают о сканах друг друга** — оба могут
пропустить один и тот же билет, конфликт всплывёт только постфактум, когда
оба выйдут в сеть (то есть человек уже прошёл дважды).

`local_peer_sync.dart` решает это обменом **напрямую по локальной Wi-Fi**,
без интернета вообще — нужно только, чтобы все устройства были в одной
Wi-Fi-сети (даже если у роутера на площадке нет аплинка наружу):

- каждое устройство рассылает UDP-broadcast сразу после своего офлайн-скана
  (плюс повторяет накопленную очередь раз в 3 сек — на случай потери пакета
  или устройства, подключившегося позже);
- получив чужой broadcast для билета того же мероприятия, устройство сразу
  помечает билет использованным у себя (`OfflineStore.markPeerScanned`) —
  повторный скан того же QR отклоняется **за секунды**, не дожидаясь
  восстановления интернета.

Не требует новых библиотек (`dart:io` из коробки). Если broadcast в
конкретной сети не проходит (роутер режет, разные подсети/VLAN, изоляция
клиентов на гостевом Wi-Fi) — механизм тихо не срабатывает, подстраховкой
остаётся уровень 3 (серверный first-scan-wins) — отказ безопасный, просто
без ускорения.

### Сводная таблица

| Сценарий | Что происходит |
|---|---|
| Один контролёр, есть сеть | Обычный онлайн-скан |
| Один контролёр, нет сети | Скан по манифесту, очередь на потом |
| Несколько контролёров, **разные** сети, оба офлайн | Конфликт возможен, ловится сервером постфактум (first-scan-wins) |
| Несколько контролёров, **одна** Wi-Fi без интернета | Конфликт предотвращается почти в реальном времени (LocalPeerSync) |

Полный пошаговый тест-план — [VALIDATOR_TEST_GUIDE.md](VALIDATOR_TEST_GUIDE.md).

## 11. Админ-панель (веб)

`http://localhost:5000/admin/` — без сборки, ванильный JS. Требует ширину
экрана от 1280px (десктоп). Три вкладки:

- **Шаблоны залов** — визуальный редактор: холст, блоки мест (прямоугольник →
  указать ряды/места), перетаскивание, вращение за ручку, лассо-выбор
  отдельных кресел, цвет/цена/описание.
- **Мероприятия** — список, форма редактирования (типы билетов, обложка),
  привязка схемы зала («Схема зала…» → выбрать из шаблонов), отмена/перенос.
  **Создать новое мероприятие через эту вкладку нельзя** — только настроить
  существующее (создание — через Organizer API или сиды).
- **Контролёры** — создание аккаунтов (email/пароль/имя + привязка к
  событию), список, удаление, раздел «Двойные проходы» (конфликты офлайн-
  режима с разбором).

Большинство admin-действий сейчас **без проверки владельца** (демо-режим —
`RequireOwnerAsync` закомментирован в вызовах `ValidatorEndpoints`) — заметка
на будущее, если понадобится реальное разграничение доступа организаторов.

## 12. Запуск и деплой

### Локально (разработка)
См. [README_SETUP.md](README_SETUP.md) — коротко: PostgreSQL → `dotnet run`
в `backend/TelcellTickets.Api` (миграции и demo-данные накатятся сами) →
`flutter run -d chrome` в корне для покупательского приложения.

### tt_scan на реальном телефоне
1. `flutter build apk --release` в `tt_scan/` (Android SDK/NDK должны быть
   установлены — `flutter doctor`).
2. В `tt_scan/lib/main.dart` указать `kApiBaseUrl` = IP компьютера в локальной
   сети (не `localhost`).
3. Backend должен слушать все интерфейсы: `dotnet run --urls http://0.0.0.0:5000`
   (не `http://localhost:5000` — иначе с телефона не достучаться).
4. Открыть порт 5000 в файрволе компьютера для входящих подключений.
5. APK — `build/app/outputs/flutter-apk/app-release.apk`, установить на
   телефон (USB + `adb install`, либо перенести файл и открыть напрямую,
   разрешив установку из неизвестных источников).

### Секреты
- `Resend:ApiKey` — через `dotnet user-secrets set "Resend:ApiKey" "re_..."`
  в папке `backend/TelcellTickets.Api`. **Никогда не коммитить в
  appsettings.json.**
- В `Program.cs` явно подключён `builder.Configuration.AddUserSecrets<Program>()`
  — без этой строки user-secrets не подхватились бы, т.к. сервер по
  умолчанию поднимается в `Production`, а не `Development`.

## 13. Известные ограничения

- Realtime мест в покупательском приложении частично эмулирован (случайное
  мигание кресла раз в ~8 сек, имитация «кто-то ещё смотрит») — настоящий
  WS-канал на бэкенде полностью готов, но не для всех сценариев подключён
  на клиенте.
- В веб-админке нельзя создать мероприятие с нуля — только настроить схему
  зала у уже существующего.
- Resend без подтверждённого домена шлёт только на email владельца аккаунта
  Resend — для реальных покупателей нужен свой домен.
- LocalPeerSync (UDP-broadcast между устройствами контролёров) не проверен
  на паре реальных физических телефонов в момент разработки — логика
  стандартная, но перед боевым использованием стоит прогнать раздел 5
  [VALIDATOR_TEST_GUIDE.md](VALIDATOR_TEST_GUIDE.md).
- Большинство admin/validator-эндпоинтов в текущем виде не проверяют
  владельца (демо-режим) — для продакшена нужно включить проверку
  (`RequireOwnerAsync`, закомментированную в `ValidatorEndpoints.cs`).
- Оплата — mock (проходит мгновенно без интеграции с реальным платёжным
  провайдером).
