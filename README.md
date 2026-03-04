# Secure Messenger

Кроссплатформенный мессенджер с end-to-end шифрованием.

## Технологический стек

| Компонент | Технология |
|-----------|------------|
| Backend | Go 1.23+, Gin, gorilla/websocket |
| Frontend | Flutter (iOS, Android, Web, Desktop) |
| Crypto Core | Rust (AES-256-GCM) |
| Database | PostgreSQL 16 |
| Cache/Sessions | Redis 7 |
| Proxy | Nginx |
| Containers | Docker, Docker Compose |

## Структура проекта

```
ete/
├── backend/                 # Go API сервер
│   ├── cmd/server/          # Точка входа
│   └── internal/
│       ├── auth/            # Авторизация (bcrypt, сессии)
│       ├── cache/           # Redis клиент
│       ├── config/          # Конфигурация из env
│       ├── db/              # PostgreSQL pool
│       ├── domain/          # Бизнес-логика и репозитории
│       ├── http/            # HTTP handlers и routes
│       └── ws/              # WebSocket hub
├── frontend/                # Flutter приложение
│   └── lib/src/
│       ├── core/            # API и WS клиенты
│       └── features/        # UI: auth, dialogs, chat
├── crypto-core/             # Rust библиотека шифрования
├── deploy/
│   ├── docker-compose.yml
│   ├── migrations/          # SQL схема
│   ├── nginx/               # Конфиги nginx
│   └── scripts/             # Скрипты (certbot)
└── .env                     # Переменные окружения
```

## Быстрый старт

### Локальная разработка

1. **Запустить инфраструктуру**:
```bash
cd deploy
docker compose up -d postgres redis
```

2. **Запустить backend**:
```bash
cd backend
export DB_DSN="postgres://messenger:messenger@localhost:5432/messenger?sslmode=disable"
export REDIS_ADDR="localhost:6379"
go run ./cmd/server
```

3. **Запустить Flutter**:
```bash
cd frontend
flutter run -d chrome --dart-define=API_BASE_URL=http://localhost:8080
```

### Production (Docker)

```bash
cd deploy
docker compose up -d --build
```

Приложение будет доступно на `https://de1.seudad.online` (после настройки DNS и SSL).

## Конфигурация

### Переменные окружения (.env)

| Переменная | Описание | По умолчанию |
|------------|----------|--------------|
| `API_ADDR` | Адрес API сервера | `:8080` |
| `DB_DSN` | PostgreSQL connection string | — |
| `REDIS_ADDR` | Redis адрес | `localhost:6379` |
| `JWT_SECRET` | Секрет для хеширования (pepper) | `dev-secret-change-me` |

### Flutter

```bash
flutter run --dart-define=API_BASE_URL=https://your-domain.com
```

---

## API Reference

Base URL: `https://de1.seudad.online/api/v1`

### Авторизация

#### POST /auth/register
Регистрация нового пользователя.

**Request:**
```json
{
  "username": "john",
  "password": "secret123"
}
```

**Response (201):**
```json
{
  "access_token": "abc123...",
  "refresh_token": "xyz789...",
  "user": {
    "id": 1,
    "username": "john",
    "display_name": "john",
    "avatar_url": null
  }
}
```

**Errors:**
- `400` — `invalid_username` (3-32 символа, a-z0-9_), `password_too_short` (мин. 6)
- `409` — `username_taken`

#### POST /auth/login
Вход в систему.

**Request:**
```json
{
  "username": "john",
  "password": "secret123"
}
```

**Response (200):**
```json
{
  "access_token": "...",
  "refresh_token": "...",
  "user": { ... }
}
```

**Errors:**
- `401` — `invalid_credentials`

#### POST /auth/refresh
Обновление токенов.

**Request:**
```json
{
  "refresh_token": "xyz789..."
}
```

**Response (200):**
```json
{
  "access_token": "new_access...",
  "refresh_token": "new_refresh..."
}
```

#### POST /auth/logout
Выход (требует авторизации).

**Headers:** `Authorization: Bearer <access_token>`

**Request:**
```json
{
  "refresh_token": "xyz789..."
}
```

**Response (200):**
```json
{
  "status": "ok"
}
```

---

### Профиль

#### GET /me
Получить текущего пользователя.

**Headers:** `Authorization: Bearer <token>`

**Response (200):**
```json
{
  "id": 1,
  "username": "john",
  "display_name": "John Doe",
  "avatar_url": null
}
```

#### PATCH /me
Обновить профиль.

**Request:**
```json
{
  "display_name": "John Doe"
}
```

**Response (200):**
```json
{
  "status": "ok"
}
```

---

### Пользователи

#### GET /users/search?q=...
Поиск пользователей по username.

**Query:** `q` — префикс username (мин. 2 символа)

**Response (200):**
```json
{
  "items": [
    {
      "id": 2,
      "username": "jane",
      "display_name": "Jane",
      "avatar_url": null
    }
  ]
}
```

---

### Диалоги

#### GET /dialogs
Список диалогов текущего пользователя.

**Response (200):**
```json
{
  "items": [
    {
      "id": 1,
      "is_group": false,
      "created_by": 1,
      "participants": [
        { "user_id": 1, "username": "john", "role": "owner" },
        { "user_id": 2, "username": "jane", "role": "member" }
      ],
      "last_message": {
        "id": 42,
        "dialog_id": 1,
        "sender_id": 2,
        "ciphertext": "encrypted...",
        "nonce": "...",
        "sent_at": "2026-03-02T12:00:00Z"
      },
      "created_at": "2026-03-01T10:00:00Z",
      "updated_at": "2026-03-02T12:00:00Z"
    }
  ]
}
```

#### POST /dialogs
Создать диалог.

**Request:**
```json
{
  "user_id": 2,
  "is_group": false
}
```

- `user_id` — ID собеседника для 1:1 диалога
- `is_group` — `true` для группового чата

**Response (201):**
```json
{
  "id": 1
}
```

Если 1:1 диалог уже существует:
```json
{
  "id": 1,
  "existing": true
}
```

#### GET /dialogs/:id
Получить диалог по ID.

**Response (200):**
```json
{
  "id": 1,
  "is_group": false,
  "created_by": 1,
  "participants": [...],
  "created_at": "...",
  "updated_at": "..."
}
```

**Errors:**
- `403` — `not_participant`
- `404` — `not_found`

---

### Сообщения

#### GET /dialogs/:id/messages
Получить сообщения диалога.

**Query:**
- `before` — ID сообщения для пагинации (загрузить старше)
- `limit` — количество (по умолчанию 50, макс. 100)

**Response (200):**
```json
{
  "items": [
    {
      "id": 42,
      "dialog_id": 1,
      "sender_id": 2,
      "ciphertext": "base64_encrypted_text",
      "nonce": "base64_nonce",
      "sent_at": "2026-03-02T12:00:00Z"
    }
  ]
}
```

Сообщения отсортированы по `id DESC` (новые первыми).

#### POST /dialogs/:id/messages
Отправить сообщение.

**Request:**
```json
{
  "ciphertext": "base64_encrypted_text",
  "nonce": "base64_nonce"
}
```

**Response (201):**
```json
{
  "id": 43,
  "dialog_id": 1,
  "sender_id": 1,
  "ciphertext": "...",
  "nonce": "...",
  "sent_at": "2026-03-02T12:01:00Z"
}
```

После сохранения сервер рассылает `message_new` по WebSocket всем участникам диалога.

---

## WebSocket

**Endpoint:** `wss://de1.seudad.online/ws?token=<access_token>`

### Формат сообщений

```json
{
  "type": "event_type",
  "data": { ... }
}
```

### События от сервера

#### message_new
Новое сообщение в диалоге.

```json
{
  "type": "message_new",
  "data": {
    "id": 43,
    "dialog_id": 1,
    "sender_id": 2,
    "ciphertext": "...",
    "nonce": "...",
    "sent_at": "2026-03-02T12:01:00Z"
  }
}
```

#### typing
Индикатор набора текста.

```json
{
  "type": "typing",
  "data": {
    "dialog_id": 1,
    "user_id": 2,
    "username": "jane"
  }
}
```

#### pong
Ответ на ping.

```json
{
  "type": "pong",
  "data": {}
}
```

### События от клиента

#### typing
Отправить индикатор набора.

```json
{
  "type": "typing",
  "data": {
    "dialog_id": 1,
    "user_ids": [2, 3]
  }
}
```

`user_ids` — список ID участников, которым отправить (кроме себя).

#### ping
Keep-alive.

```json
{
  "type": "ping",
  "data": {}
}
```

---

## База данных

### Схема

```sql
-- Пользователи
CREATE TABLE users (
    id              BIGSERIAL PRIMARY KEY,
    username        VARCHAR(64) NOT NULL UNIQUE,
    password_hash   TEXT NOT NULL,
    display_name    VARCHAR(255),
    avatar_url      TEXT,
    created_at      TIMESTAMPTZ DEFAULT NOW(),
    updated_at      TIMESTAMPTZ DEFAULT NOW()
);

-- Диалоги
CREATE TABLE dialogs (
    id          BIGSERIAL PRIMARY KEY,
    is_group    BOOLEAN DEFAULT FALSE,
    created_by  BIGINT REFERENCES users(id),
    created_at  TIMESTAMPTZ DEFAULT NOW(),
    updated_at  TIMESTAMPTZ DEFAULT NOW()
);

-- Участники диалогов
CREATE TABLE dialog_participants (
    dialog_id   BIGINT REFERENCES dialogs(id) ON DELETE CASCADE,
    user_id     BIGINT REFERENCES users(id) ON DELETE CASCADE,
    role        VARCHAR(32) DEFAULT 'member',
    joined_at   TIMESTAMPTZ DEFAULT NOW(),
    PRIMARY KEY (dialog_id, user_id)
);

-- Сообщения
CREATE TABLE messages (
    id          BIGSERIAL PRIMARY KEY,
    dialog_id   BIGINT REFERENCES dialogs(id) ON DELETE CASCADE,
    sender_id   BIGINT REFERENCES users(id),
    ciphertext  TEXT NOT NULL,
    nonce       TEXT DEFAULT '',
    sent_at     TIMESTAMPTZ DEFAULT NOW(),
    delivered_at TIMESTAMPTZ,
    read_at     TIMESTAMPTZ
);

CREATE INDEX idx_messages_dialog_sent ON messages (dialog_id, sent_at DESC, id DESC);
```

---

## Безопасность

### Аутентификация

- **Пароли**: хранятся как bcrypt-хеш (cost=10), plaintext никогда не сохраняется
- **Токены**: opaque строки (64 hex символа), хранятся в Redis
  - Access token: TTL 1 час
  - Refresh token: TTL 30 дней, ротируется при каждом refresh
- **Username**: 3-32 символа, `[a-zA-Z0-9_]`

### End-to-End шифрование

- Сервер хранит только `ciphertext` и `nonce`, не имеет доступа к plaintext
- Шифрование/дешифрование выполняется на клиенте
- Алгоритм: AES-256-GCM (реализация в `crypto-core/`)

### Transport

- HTTPS обязателен в production (nginx + Let's Encrypt)
- WebSocket через WSS
- HTTP→HTTPS редирект с кодом 308 (сохраняет метод и body)

---

## Crypto Core (Rust)

Библиотека для E2E шифрования.

### API

```rust
// Генерация 32-байтного ключа для AES-256-GCM
pub fn generate_session_key() -> [u8; 32]

// Шифрование
pub fn encrypt_message(key: &[u8; 32], plaintext: &[u8]) 
    -> Result<EncryptedMessage, String>

// Дешифрование
pub fn decrypt_message(key: &[u8; 32], ciphertext_b64: &str, nonce_b64: &str) 
    -> Result<Vec<u8>, String>
```

### FFI

C-совместимые функции для интеграции с Flutter/Go:

```rust
#[no_mangle]
pub extern "C" fn crypto_generate_session_key(out_key: *mut u8, out_len: *mut usize) -> i32

#[no_mangle]
pub extern "C" fn crypto_encrypt_message(
    key_ptr: *const u8, key_len: usize,
    msg_ptr: *const u8, msg_len: usize,
    out_cipher_ptr: *mut u8, out_cipher_len: *mut usize,
    out_nonce_ptr: *mut u8, out_nonce_len: *mut usize,
) -> i32
```

---

## Deployment

### SSL сертификаты

```bash
cd deploy
./scripts/obtain_cert.sh
```

Скрипт:
1. Останавливает nginx
2. Запускает certbot в standalone режиме
3. Получает сертификат для `de1.seudad.online`
4. Перезапускает nginx

### Docker Compose

```yaml
services:
  api:        # Go backend на порту 8080
  frontend:   # Flutter web (nginx)
  postgres:   # PostgreSQL 16
  redis:      # Redis 7
  nginx:      # Reverse proxy, SSL termination
```

### Обновление

```bash
cd deploy
docker compose pull
docker compose up -d --build
```

---

## Flutter клиент

### Архитектура

```
lib/src/
├── core/
│   ├── api_client.dart    # HTTP клиент с auto-refresh
│   └── ws_client.dart     # WebSocket с reconnect
└── features/
    ├── auth/              # Login/Register экраны
    ├── dialogs/           # Список диалогов
    └── chat/              # Экран чата
```

### Сборка

```bash
# Web
flutter build web

# iOS
flutter build ios

# Android
flutter build apk

# Desktop
flutter build macos
flutter build windows
flutter build linux
```

### Конфигурация API URL

```bash
flutter run --dart-define=API_BASE_URL=https://your-server.com
flutter build web --dart-define=API_BASE_URL=https://your-server.com
```

---

## Лицензия

MIT
