# CryMess — Deployment on Two Servers

## Architecture

```
┌─────────────────────────────────┐     ┌─────────────────────────────────┐
│      Server 1: api.crymess.ru   │     │    Server 2: crymess.ru         │
│                                 │     │                                 │
│  ┌─────────┐  ┌──────────────┐  │     │  ┌──────────────┐              │
│  │ Postgres │  │  Redis       │  │     │  │   Frontend   │              │
│  │   :5432  │  │    :6379     │  │     │  │  (Flutter)   │              │
│  └─────────┘  └──────────────┘  │     │  │    :80       │              │
│                                 │     │  └──────────────┘              │
│  ┌──────────────────────────┐   │     │                                 │
│  │   API Backend (Go)       │   │     │  ┌──────────────┐              │
│  │        :8080             │   │     │  │    Nginx      │              │
│  └──────────────────────────┘   │     │  │  :80 / :443  │              │
│                                 │     │  └──────────────┘              │
│  ┌──────────────────────────┐   │     │                                 │
│  │   Nginx (SSL + proxy)    │   │     └─────────────────────────────────┘
│  │     :80 / :443           │   │                  │
│  └──────────────────────────┘   │                  │
│                                 │     Flutter app calls API at:
└─────────────────────────────────┘     https://api.crymess.ru
```

## DNS Setup

Configure DNS records:

| Type | Name | Value |
|------|------|-------|
| A | api.crymess.ru | <Server 1 IP> |
| A | crymess.ru | <Server 2 IP> |
| A | www.crymess.ru | <Server 2 IP> |

## Server 1: API (api.crymess.ru)

### 1. Clone the repository

```bash
git clone <repo> /opt/crymess
cd /opt/crymess
```

### 2. Configure environment

Edit `.env`:

```bash
API_ADDR=:8080
DB_DSN=postgres://messenger:messenger@postgres:5432/messenger?sslmode=disable
REDIS_ADDR=redis:6379
JWT_SECRET=<GENERATE_STRONG_SECRET>
APP_DOMAIN=api.crymess.ru
```

**Important**: Change `JWT_SECRET` to a strong random value!

### 3. Obtain SSL certificate

```bash
# Stop anything on port 80 first
sudo bash deploy/api-server/setup-ssl.sh
```

### 4. Start services

```bash
cd deploy/api-server
docker compose up -d --build
```

### 5. Run migrations (first deploy only)

```bash
cd deploy/api-server
docker compose exec postgres psql -U messenger -d messenger -f /docker-entrypoint-initdb.d/001_init_schema.sql
docker compose exec postgres psql -U messenger -d messenger -f /docker-entrypoint-initdb.d/003_add_media_support.sql
```

### 6. Verify

```bash
curl https://api.crymess.ru/health
# Should return: {"status":"ok","timestamp":"..."}
```

---

## Server 2: Frontend (crymess.ru)

### 1. Clone the repository

```bash
git clone <repo> /opt/crymess
cd /opt/crymess
```

### 2. Obtain SSL certificate

```bash
sudo bash deploy/frontend-server/setup-ssl.sh
```

### 3. Build and start

```bash
cd deploy/frontend-server
docker compose up -d --build
```

This builds the Flutter web app with `API_BASE_URL=https://api.crymess.ru` baked in.

### 4. Verify

Open `https://crymess.ru` in a browser.

---

## Updating

### Update API server

```bash
cd /opt/crymess
git pull
cd deploy/api-server
docker compose up -d --build
```

### Update Frontend

```bash
cd /opt/crymess
git pull
cd deploy/frontend-server
docker compose up -d --build
```

---

## SSL Certificate Renewal

Certificates auto-renew via certbot. Add a cron job on both servers:

```bash
# Add to crontab (crontab -e)
0 3 * * * certbot renew --quiet && docker compose -f /opt/crymess/deploy/api-server/docker-compose.yml restart nginx
```

```bash
# On frontend server
0 3 * * * certbot renew --quiet && docker compose -f /opt/crymess/deploy/frontend-server/docker-compose.yml restart nginx
```

---

## Troubleshooting

### API returns 502

```bash
cd deploy/api-server
docker compose logs api
docker compose logs nginx
```

### Frontend shows old version

Hard refresh (Ctrl+Shift+R) or clear browser cache. The nginx config prevents caching of `index.html`.

### CORS errors

Check browser console. The API server includes CORS headers for `https://crymess.ru`. If testing locally, add your local origin to the Go CORS middleware in `backend/cmd/server/main.go`.

### WebSocket connection fails

Ensure nginx on api.crymess.ru properly proxies WebSocket connections. Check:
```bash
docker compose -f deploy/api-server/docker-compose.yml logs nginx
```

### Media upload fails

- Check file size limits (50MB for files, 5MB for avatars)
- Ensure uploads volume is properly mounted
- Check nginx `client_max_body_size` is set
