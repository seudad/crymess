# Architecture

## Overview

Secure Messenger — кроссплатформенный мессенджер с end-to-end шифрованием.

```
┌─────────────────────────────────────────────────────────────────┐
│                         Clients                                  │
│  ┌──────────┐  ┌──────────┐  ┌──────────┐  ┌──────────┐        │
│  │   iOS    │  │ Android  │  │   Web    │  │ Desktop  │        │
│  └────┬─────┘  └────┬─────┘  └────┬─────┘  └────┬─────┘        │
│       │             │             │             │                │
│       └─────────────┴──────┬──────┴─────────────┘                │
│                            │                                     │
│                     Flutter App                                  │
│              (Single codebase for all platforms)                 │
└────────────────────────────┬────────────────────────────────────┘
                             │
                      HTTPS / WSS
                             │
┌────────────────────────────┴────────────────────────────────────┐
│                         Server                                   │
│                                                                  │
│  ┌─────────────────────────────────────────────────────────┐   │
│  │                      Nginx                               │   │
│  │              (SSL termination, routing)                  │   │
│  └───────────────────────┬─────────────────────────────────┘   │
│                          │                                      │
│            ┌─────────────┴─────────────┐                       │
│            │                           │                        │
│            ▼                           ▼                        │
│  ┌─────────────────┐         ┌─────────────────┐              │
│  │   REST API      │         │   WebSocket     │              │
│  │   /api/v1/*     │         │   /ws           │              │
│  └────────┬────────┘         └────────┬────────┘              │
│           │                           │                        │
│           └───────────┬───────────────┘                        │
│                       │                                         │
│                       ▼                                         │
│            ┌─────────────────────┐                             │
│            │     Go Backend      │                             │
│            │   (Gin framework)   │                             │
│            └──────────┬──────────┘                             │
│                       │                                         │
│         ┌─────────────┴─────────────┐                          │
│         │                           │                           │
│         ▼                           ▼                           │
│  ┌─────────────┐           ┌─────────────┐                     │
│  │ PostgreSQL  │           │    Redis    │                     │
│  │  (data)     │           │ (sessions)  │                     │
│  └─────────────┘           └─────────────┘                     │
│                                                                  │
└──────────────────────────────────────────────────────────────────┘
```

---

## Components

### Flutter Client

Single codebase для iOS, Android, Web, macOS, Windows, Linux.

**Responsibilities**:
- UI/UX
- Local state management
- E2E encryption/decryption (через crypto-core)
- REST API calls
- WebSocket connection
- Secure token storage

**Key modules**:
```
lib/src/
├── core/
│   ├── api_client.dart    # HTTP with auto-refresh
│   └── ws_client.dart     # WebSocket with reconnect
└── features/
    ├── auth/              # Login/Register
    ├── dialogs/           # Dialog list
    └── chat/              # Chat screen
```

### Go Backend

Stateless API server.

**Responsibilities**:
- Authentication (bcrypt, sessions)
- Business logic
- Data persistence
- WebSocket hub for real-time messaging

**Package structure**:
```
internal/
├── auth/       # Auth service, middleware
├── cache/      # Redis client
├── config/     # Environment config
├── db/         # PostgreSQL pool
├── domain/     # Business entities, repositories
├── http/       # Handlers, routes
└── ws/         # WebSocket hub
```

### PostgreSQL

Primary data store.

**Tables**:
- `users` — user accounts
- `dialogs` — conversations
- `dialog_participants` — many-to-many users↔dialogs
- `messages` — encrypted messages

### Redis

Session and cache store.

**Keys**:
- `session:<token>` — access token → session data (TTL 1h)
- `refresh:<token>` — refresh token → session data (TTL 30d)

### Nginx

Reverse proxy.

**Responsibilities**:
- SSL termination
- HTTP → HTTPS redirect
- Routing to frontend/api/ws
- Static file serving (Flutter web)

### Crypto Core (Rust)

E2E encryption library.

**Algorithm**: AES-256-GCM

**Functions**:
- Key generation
- Encrypt/decrypt messages
- FFI bindings for Flutter/Go

---

## Data Flow

### Authentication

```
┌────────┐     POST /auth/login      ┌─────────┐
│ Client │ ──────────────────────────▶│   API   │
└────────┘                            └────┬────┘
                                           │
                                           ▼
                                    ┌─────────────┐
                                    │  PostgreSQL │
                                    │ (get user)  │
                                    └──────┬──────┘
                                           │
                                           ▼
                                    ┌─────────────┐
                                    │   bcrypt    │
                                    │  (verify)   │
                                    └──────┬──────┘
                                           │
                                           ▼
                                    ┌─────────────┐
                                    │    Redis    │
                                    │(save tokens)│
                                    └──────┬──────┘
                                           │
┌────────┐     {access, refresh}     ┌─────┴─────┐
│ Client │ ◀──────────────────────────│   API     │
└────────┘                            └───────────┘
```

### Sending Message

```
┌────────┐                                              
│ Client │                                              
└───┬────┘                                              
    │ 1. Encrypt message (client-side)                  
    │                                                   
    │ 2. POST /dialogs/:id/messages                     
    │    {ciphertext, nonce}                            
    ▼                                                   
┌─────────┐                                             
│   API   │                                             
└────┬────┘                                             
     │ 3. Validate token                                
     │ 4. Check participant                             
     │ 5. Save to PostgreSQL                            
     │                                                  
     │ 6. Get dialog participants                       
     │ 7. Broadcast via WebSocket hub                   
     ▼                                                  
┌─────────┐                                             
│   Hub   │                                             
└────┬────┘                                             
     │ 8. Send to all connected participants            
     ▼                                                  
┌────────┐  ┌────────┐  ┌────────┐                     
│Client A│  │Client B│  │Client C│                     
└────────┘  └────────┘  └────────┘                     
     │           │           │                          
     │ 9. Decrypt message (client-side)                 
     ▼           ▼           ▼                          
   [UI]        [UI]        [UI]                         
```

### WebSocket Connection

```
┌────────┐     GET /ws?token=xxx     ┌─────────┐
│ Client │ ──────────────────────────▶│  Nginx  │
└────────┘                            └────┬────┘
                                           │
                                           ▼
                                    ┌─────────────┐
                                    │     API     │
                                    │ (middleware)│
                                    └──────┬──────┘
                                           │
                                           ▼
                                    ┌─────────────┐
                                    │    Redis    │
                                    │(validate)   │
                                    └──────┬──────┘
                                           │
                                           ▼
                                    ┌─────────────┐
                                    │     Hub     │
                                    │(register)   │
                                    └──────┬──────┘
                                           │
┌────────┐     WebSocket established ┌─────┴─────┐
│ Client │ ◀═══════════════════════════│   API     │
└────────┘                            └───────────┘
```

---

## Security Model

### Password Storage

```
User password
      │
      ▼
┌─────────────┐
│   bcrypt    │
│  (cost=10)  │
└──────┬──────┘
       │
       ▼
  password_hash (stored in PostgreSQL)
```

- Plaintext password never stored
- bcrypt with cost factor 10
- Salt included in hash

### Token Management

```
┌─────────────────────────────────────────────────────┐
│                      Redis                           │
│                                                      │
│  session:abc123... → {user_id, username, created}   │
│                      TTL: 1 hour                     │
│                                                      │
│  refresh:xyz789... → {user_id, username, created}   │
│                      TTL: 30 days                    │
│                                                      │
└─────────────────────────────────────────────────────┘
```

- Tokens are opaque random strings (64 hex chars)
- Refresh token rotates on each use
- Logout invalidates both tokens

### E2E Encryption

```
┌────────────────────────────────────────────────────────────────┐
│                          Client A                               │
│                                                                 │
│  plaintext → [AES-256-GCM encrypt] → ciphertext + nonce        │
│                     ▲                                           │
│                     │                                           │
│              session_key (stored locally)                       │
└─────────────────────────────────────────────────────────────────┘
                              │
                              │ ciphertext + nonce
                              ▼
┌─────────────────────────────────────────────────────────────────┐
│                          Server                                  │
│                                                                  │
│  Stores only: ciphertext, nonce                                 │
│  Cannot decrypt (no access to session_key)                      │
│                                                                  │
└─────────────────────────────────────────────────────────────────┘
                              │
                              │ ciphertext + nonce
                              ▼
┌─────────────────────────────────────────────────────────────────┐
│                          Client B                                │
│                                                                  │
│  ciphertext + nonce → [AES-256-GCM decrypt] → plaintext         │
│                              ▲                                   │
│                              │                                   │
│                       session_key (stored locally)               │
└─────────────────────────────────────────────────────────────────┘
```

---

## Scalability

### Current Architecture (Single Instance)

- Suitable for small to medium load
- All components on single server
- WebSocket hub in-memory

### Future Scaling Options

1. **Multiple API instances**
   - Stateless API behind load balancer
   - Redis pub/sub for WebSocket broadcast

2. **Database scaling**
   - PostgreSQL read replicas
   - Connection pooling (PgBouncer)

3. **Cache scaling**
   - Redis Cluster
   - Separate Redis for sessions vs cache

4. **CDN**
   - Static assets via CDN
   - Edge caching for API responses

---

## Technology Choices

### Why Go?

- Fast compilation
- Excellent concurrency (goroutines for WebSocket)
- Strong standard library
- Easy deployment (single binary)

### Why Flutter?

- Single codebase for all platforms
- Native performance
- Rich UI toolkit
- Strong ecosystem

### Why Rust for Crypto?

- Memory safety without GC
- Zero-cost abstractions
- Excellent crypto libraries
- FFI support for cross-language use

### Why PostgreSQL?

- ACID compliance
- Rich data types (JSONB)
- Excellent performance
- Mature ecosystem

### Why Redis?

- Sub-millisecond latency
- Built-in TTL for sessions
- Pub/sub for future scaling
- Simple API
