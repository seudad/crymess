# WebSocket Protocol

## Connection

**Endpoint**: `wss://de1.seudad.online/ws?token=<access_token>`

Токен передаётся через query parameter `token`. Альтернативно можно использовать заголовок `Authorization: Bearer <token>`, но query удобнее для браузерных WebSocket.

### Connection Flow

1. Клиент подключается к `/ws?token=...`
2. Сервер валидирует токен через Redis
3. При успехе — соединение установлено, пользователь добавлен в hub
4. При ошибке — HTTP 401

### Reconnection

Клиент должен реализовать автоматический reconnect:
- При обрыве соединения
- При ошибке
- Рекомендуемая задержка: 3 секунды

---

## Message Format

Все сообщения — JSON:

```json
{
  "type": "event_type",
  "data": { ... }
}
```

---

## Server → Client Events

### message_new

Новое сообщение в диалоге. Отправляется всем участникам диалога (включая отправителя).

```json
{
  "type": "message_new",
  "data": {
    "id": 43,
    "dialog_id": 1,
    "sender_id": 2,
    "ciphertext": "base64_encrypted...",
    "nonce": "base64_nonce...",
    "sent_at": "2026-03-02T12:01:00Z"
  }
}
```

**Когда отправляется**: после успешного `POST /dialogs/:id/messages`

### typing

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

**Когда отправляется**: когда другой участник диалога отправляет `typing` событие

### pong

Ответ на ping (keep-alive).

```json
{
  "type": "pong",
  "data": {}
}
```

---

## WebRTC Signaling Events

### call_offer

Входящий звонок.

```json
{
  "type": "call_offer",
  "data": {
    "dialog_id": 1,
    "caller_id": 2,
    "caller_name": "jane",
    "sdp": "v=0\r\no=...",
    "type": "offer",
    "video": true
  }
}
```

### call_answer

Ответ на звонок.

```json
{
  "type": "call_answer",
  "data": {
    "dialog_id": 1,
    "caller_id": 1,
    "sdp": "v=0\r\no=...",
    "type": "answer"
  }
}
```

### call_ice_candidate

ICE candidate для установки соединения.

```json
{
  "type": "call_ice_candidate",
  "data": {
    "dialog_id": 1,
    "caller_id": 2,
    "candidate": "candidate:...",
    "sdpMid": "0",
    "sdpMLineIndex": 0
  }
}
```

### call_hangup

Завершение звонка.

```json
{
  "type": "call_hangup",
  "data": {
    "dialog_id": 1,
    "caller_id": 2
  }
}
```

---

## Client → Server Events

### typing

Отправить индикатор набора текста другим участникам.

```json
{
  "type": "typing",
  "data": {
    "dialog_id": 1,
    "user_ids": [2, 3, 4]
  }
}
```

**Поля**:
| Field | Type | Description |
|-------|------|-------------|
| `dialog_id` | int64 | ID диалога |
| `user_ids` | []int64 | ID пользователей, которым отправить (кроме себя) |

Сервер отфильтрует текущего пользователя из списка и разошлёт `typing` событие остальным.

### ping

Keep-alive для поддержания соединения.

```json
{
  "type": "ping",
  "data": {}
}
```

Сервер ответит `pong`. Рекомендуется отправлять каждые 25-30 секунд.

### call_offer

Инициировать звонок.

```json
{
  "type": "call_offer",
  "data": {
    "dialog_id": 1,
    "target_user_id": 2,
    "sdp": "v=0\r\no=...",
    "type": "offer",
    "video": true
  }
}
```

### call_answer

Принять звонок.

```json
{
  "type": "call_answer",
  "data": {
    "dialog_id": 1,
    "target_user_id": 2,
    "sdp": "v=0\r\no=...",
    "type": "answer"
  }
}
```

### call_ice_candidate

Отправить ICE candidate.

```json
{
  "type": "call_ice_candidate",
  "data": {
    "dialog_id": 1,
    "target_user_id": 2,
    "candidate": "candidate:...",
    "sdpMid": "0",
    "sdpMLineIndex": 0
  }
}
```

### call_hangup

Завершить/отклонить звонок.

```json
{
  "type": "call_hangup",
  "data": {
    "dialog_id": 1,
    "target_user_id": 2
  }
}
```

---

## Implementation Notes

### Hub Architecture

```
┌─────────────────────────────────────────┐
│                  Hub                     │
│  map[userID] → set[*websocket.Conn]     │
└─────────────────────────────────────────┘
         │
         │ BroadcastNewMessage(userIDs, payload)
         ▼
┌─────────┐  ┌─────────┐  ┌─────────┐
│ User 1  │  │ User 2  │  │ User 3  │
│ Conn A  │  │ Conn B  │  │ Conn C  │
│ Conn D  │  │         │  │ Conn E  │
└─────────┘  └─────────┘  └─────────┘
```

- Один пользователь может иметь несколько соединений (разные устройства/вкладки)
- Broadcast отправляет сообщение на все соединения указанных пользователей

### Message Delivery

1. Клиент отправляет `POST /dialogs/:id/messages`
2. Сервер сохраняет сообщение в PostgreSQL
3. Сервер получает список участников диалога
4. Сервер рассылает `message_new` через WebSocket hub
5. Клиенты получают событие и обновляют UI

### Error Handling

- Ошибки записи в WebSocket логируются, но не прерывают broadcast
- Клиент должен обрабатывать разрывы соединения и переподключаться
- При reconnect клиент должен загрузить пропущенные сообщения через REST API

---

## Example: Flutter Client

```dart
class WSClient {
  WebSocketChannel? _channel;
  
  void connect(String token) {
    final uri = Uri.parse('wss://de1.seudad.online/ws?token=$token');
    _channel = WebSocketChannel.connect(uri);
    
    _channel!.stream.listen(
      _onMessage,
      onDone: () => _scheduleReconnect(token),
      onError: (_) => _scheduleReconnect(token),
    );
    
    // Ping every 25 seconds
    Timer.periodic(Duration(seconds: 25), (_) => send('ping', {}));
  }
  
  void send(String type, Map<String, dynamic> data) {
    _channel?.sink.add(jsonEncode({'type': type, 'data': data}));
  }
  
  void _onMessage(dynamic raw) {
    final msg = jsonDecode(raw);
    final type = msg['type'];
    final data = msg['data'];
    
    switch (type) {
      case 'message_new':
        // Update chat UI
        break;
      case 'typing':
        // Show typing indicator
        break;
    }
  }
}
```

---

## Security

- Токен валидируется при каждом подключении
- Соединение закрывается при истечении токена (клиент должен refresh и reconnect)
- Все данные передаются через WSS (TLS)
