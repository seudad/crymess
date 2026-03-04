# API Documentation

## Overview

REST API для CryMess.

- **Base URL**: `https://de1.seudad.online/api/v1`
- **Content-Type**: `application/json`
- **Authorization**: `Bearer <access_token>` header

## Authentication

### Register

```http
POST /api/v1/auth/register
Content-Type: application/json

{
  "username": "string (3-32 chars, a-z0-9_)",
  "password": "string (min 6 chars)"
}
```

**Success Response (201)**:
```json
{
  "access_token": "string",
  "refresh_token": "string",
  "user": {
    "id": 1,
    "username": "john",
    "display_name": "john",
    "avatar_url": null
  }
}
```

**Error Responses**:
| Code | Error | Description |
|------|-------|-------------|
| 400 | `invalid_username` | Username не соответствует формату |
| 400 | `password_too_short` | Пароль короче 6 символов |
| 409 | `username_taken` | Username уже занят |

### Login

```http
POST /api/v1/auth/login
Content-Type: application/json

{
  "username": "string",
  "password": "string"
}
```

**Success Response (200)**:
```json
{
  "access_token": "string",
  "refresh_token": "string",
  "user": { ... }
}
```

**Error Responses**:
| Code | Error | Description |
|------|-------|-------------|
| 401 | `invalid_credentials` | Неверный username или пароль |

### Refresh Tokens

```http
POST /api/v1/auth/refresh
Content-Type: application/json

{
  "refresh_token": "string"
}
```

**Success Response (200)**:
```json
{
  "access_token": "new_token",
  "refresh_token": "new_refresh"
}
```

Refresh token ротируется при каждом вызове (старый становится недействительным).

### Logout

```http
POST /api/v1/auth/logout
Authorization: Bearer <access_token>
Content-Type: application/json

{
  "refresh_token": "string (optional)"
}
```

**Success Response (200)**:
```json
{
  "status": "ok"
}
```

---

## User Profile

### Get Current User

```http
GET /api/v1/me
Authorization: Bearer <access_token>
```

**Response (200)**:
```json
{
  "id": 1,
  "username": "john",
  "display_name": "John Doe",
  "avatar_url": "https://..."
}
```

### Update Profile

```http
PATCH /api/v1/me
Authorization: Bearer <access_token>
Content-Type: application/json

{
  "display_name": "New Name"
}
```

**Response (200)**:
```json
{
  "status": "ok"
}
```

### Upload Avatar

```http
POST /api/v1/me/avatar
Authorization: Bearer <access_token>
Content-Type: multipart/form-data

avatar: <file>
```

**Response (200)**:
```json
{
  "avatar_url": "/uploads/avatars/avatar_1_abc123.jpg"
}
```

**Error Responses**:
| Code | Error | Description |
|------|-------|-------------|
| 400 | `no_file` | Файл не загружен |
| 400 | `file_too_large` | Файл больше 5 МБ |

---

## Users

### Search Users

```http
GET /api/v1/users/search?q=<prefix>
Authorization: Bearer <access_token>
```

**Query Parameters**:
| Param | Type | Description |
|-------|------|-------------|
| `q` | string | Префикс username (мин. 2 символа) |

**Response (200)**:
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

Возвращает до 20 пользователей, отсортированных по username.

---

## Dialogs

### List Dialogs

```http
GET /api/v1/dialogs
Authorization: Bearer <access_token>
```

**Response (200)**:
```json
{
  "items": [
    {
      "id": 1,
      "is_group": false,
      "created_by": 1,
      "participants": [
        {
          "user_id": 1,
          "username": "john",
          "role": "owner"
        },
        {
          "user_id": 2,
          "username": "jane",
          "role": "member"
        }
      ],
      "last_message": {
        "id": 42,
        "dialog_id": 1,
        "sender_id": 2,
        "ciphertext": "...",
        "nonce": "...",
        "sent_at": "2026-03-02T12:00:00Z"
      },
      "created_at": "2026-03-01T10:00:00Z",
      "updated_at": "2026-03-02T12:00:00Z"
    }
  ]
}
```

Диалоги отсортированы по `updated_at DESC`.

### Create Dialog

```http
POST /api/v1/dialogs
Authorization: Bearer <access_token>
Content-Type: application/json

{
  "user_id": 2,
  "is_group": false
}
```

**Parameters**:
| Field | Type | Description |
|-------|------|-------------|
| `user_id` | int64 | ID собеседника (для 1:1) |
| `is_group` | bool | `true` для группового чата |

**Response (201)**:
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

### Get Dialog

```http
GET /api/v1/dialogs/:id
Authorization: Bearer <access_token>
```

**Response (200)**:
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

**Error Responses**:
| Code | Error | Description |
|------|-------|-------------|
| 403 | `not_participant` | Пользователь не участник диалога |
| 404 | `not_found` | Диалог не найден |

---

## Messages

### List Messages

```http
GET /api/v1/dialogs/:id/messages?before=<id>&limit=<n>
Authorization: Bearer <access_token>
```

**Query Parameters**:
| Param | Type | Default | Description |
|-------|------|---------|-------------|
| `before` | int64 | — | Загрузить сообщения с ID меньше указанного |
| `limit` | int | 50 | Количество (макс. 100) |

**Response (200)**:
```json
{
  "items": [
    {
      "id": 42,
      "dialog_id": 1,
      "sender_id": 2,
      "ciphertext": "base64...",
      "nonce": "base64...",
      "sent_at": "2026-03-02T12:00:00Z"
    }
  ]
}
```

Сообщения отсортированы по `id DESC` (новые первыми).

### Send Message

```http
POST /api/v1/dialogs/:id/messages
Authorization: Bearer <access_token>
Content-Type: application/json

{
  "ciphertext": "base64_encrypted_text",
  "nonce": "base64_nonce",
  "message_type": "text",
  "file_id": null
}
```

**Parameters**:
| Field | Type | Description |
|-------|------|-------------|
| `ciphertext` | string | Зашифрованный текст или имя файла |
| `nonce` | string | Nonce для расшифровки |
| `message_type` | string | `text`, `image`, `video`, `audio`, `file` |
| `file_id` | int64? | ID загруженного файла (для медиа) |

**Response (201)**:
```json
{
  "id": 43,
  "dialog_id": 1,
  "sender_id": 1,
  "ciphertext": "...",
  "nonce": "...",
  "message_type": "text",
  "sent_at": "2026-03-02T12:01:00Z"
}
```

Для медиа-сообщений добавляется объект `file`:
```json
{
  "id": 43,
  "dialog_id": 1,
  "sender_id": 1,
  "ciphertext": "photo.jpg",
  "nonce": "",
  "message_type": "image",
  "file_id": 5,
  "file": {
    "id": 5,
    "filename": "1_abc123.jpg",
    "original_name": "photo.jpg",
    "mime_type": "image/jpeg",
    "size": 102400,
    "url": "/uploads/images/1_abc123.jpg"
  },
  "sent_at": "2026-03-02T12:01:00Z"
}
```

После сохранения сервер отправляет `message_new` событие по WebSocket всем участникам диалога.

---

## Files

### Upload File

```http
POST /api/v1/files/upload
Authorization: Bearer <access_token>
Content-Type: multipart/form-data

file: <file>
```

**Response (201)**:
```json
{
  "id": 5,
  "filename": "1_abc123.jpg",
  "original_name": "photo.jpg",
  "mime_type": "image/jpeg",
  "size": 102400,
  "url": "/uploads/images/1_abc123.jpg"
}
```

**Error Responses**:
| Code | Error | Description |
|------|-------|-------------|
| 400 | `no_file` | Файл не загружен |
| 400 | `file_too_large` | Файл больше 50 МБ |

Файлы автоматически сортируются по типу:
- `images/` — изображения (image/*)
- `videos/` — видео (video/*)
- `audio/` — аудио (audio/*)
- `files/` — остальные файлы

---

## Error Format

Все ошибки возвращаются в формате:

```json
{
  "error": "error_code"
}
```

### Common Errors

| Code | HTTP | Description |
|------|------|-------------|
| `missing_token` | 401 | Отсутствует Authorization header |
| `invalid_token` | 401 | Токен недействителен или истёк |
| `invalid_payload` | 400 | Некорректный JSON в теле запроса |

---

## Rate Limits

В текущей версии rate limiting не реализован на уровне API. Рекомендуется настроить на уровне nginx.

---

## Pagination

Для сообщений используется cursor-based пагинация:

1. Первый запрос: `GET /dialogs/1/messages?limit=50`
2. Следующая страница: `GET /dialogs/1/messages?before=<last_id>&limit=50`

Где `<last_id>` — ID последнего сообщения из предыдущего ответа.
