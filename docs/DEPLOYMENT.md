# Deployment Guide

## Prerequisites

- Docker 24+
- Docker Compose v2
- Domain with DNS pointing to server
- Server with ports 80, 443 open

---

## Quick Start

### 1. Clone and Configure

```bash
git clone <repo> /opt/secure-messenger
cd /opt/secure-messenger
```

Edit `.env`:

```bash
API_ADDR=:8080
DB_DSN=postgres://messenger:messenger@postgres:5432/messenger?sslmode=disable
REDIS_ADDR=redis:6379
JWT_SECRET=<generate-strong-secret>
APP_DOMAIN=your-domain.com
```

Generate a strong secret:
```bash
openssl rand -hex 32
```

### 2. Get SSL Certificate

```bash
cd deploy
./scripts/obtain_cert.sh
```

This will:
1. Stop nginx container (if running)
2. Run certbot in standalone mode
3. Obtain certificate for your domain
4. Start nginx with SSL

### 3. Start Services

```bash
docker compose up -d --build
```

### 4. Verify

```bash
# Check all containers are running
docker compose ps

# Check logs
docker compose logs -f api

# Test API
curl https://your-domain.com/healthz
```

---

## Architecture

```
                    ┌─────────────────┐
                    │     Nginx       │
                    │   (SSL, proxy)  │
                    │   :80, :443     │
                    └────────┬────────┘
                             │
              ┌──────────────┼──────────────┐
              │              │              │
              ▼              ▼              ▼
        ┌──────────┐  ┌──────────┐  ┌──────────┐
        │ Frontend │  │   API    │  │    WS    │
        │ (static) │  │  :8080   │  │  :8080   │
        └──────────┘  └────┬─────┘  └────┬─────┘
                           │              │
                    ┌──────┴──────────────┴──────┐
                    │                            │
              ┌─────┴─────┐              ┌───────┴───────┐
              │ PostgreSQL│              │     Redis     │
              │   :5432   │              │    :6379      │
              └───────────┘              └───────────────┘
```

---

## Docker Compose Services

### api

Go backend server.

```yaml
api:
  build:
    context: ../backend
    dockerfile: Dockerfile
  env_file:
    - ../.env
  restart: unless-stopped
  depends_on:
    - postgres
    - redis
```

### frontend

Flutter web app served by nginx.

```yaml
frontend:
  build:
    context: ../frontend
    dockerfile: Dockerfile
  restart: unless-stopped
```

**Note**: Before building, run `flutter build web` in frontend directory.

### postgres

PostgreSQL 16 with persistent storage.

```yaml
postgres:
  image: postgres:16-alpine
  environment:
    - POSTGRES_USER=messenger
    - POSTGRES_PASSWORD=messenger
    - POSTGRES_DB=messenger
  volumes:
    - postgres-data:/var/lib/postgresql/data
    - ./migrations:/docker-entrypoint-initdb.d
```

Migrations are applied automatically on first start.

### redis

Redis 7 for sessions and cache.

```yaml
redis:
  image: redis:7-alpine
  restart: unless-stopped
```

### nginx

Reverse proxy with SSL termination.

```yaml
nginx:
  image: nginx:1.27-alpine
  volumes:
    - ./nginx/nginx.conf:/etc/nginx/nginx.conf:ro
    - ./nginx/conf.d:/etc/nginx/conf.d:ro
    - /etc/letsencrypt:/etc/letsencrypt:ro
  ports:
    - "80:80"
    - "443:443"
  restart: unless-stopped
```

---

## SSL Certificates

### Initial Setup

```bash
./scripts/obtain_cert.sh
```

### Auto-Renewal

Add to crontab:

```bash
0 0 1 * * cd /opt/secure-messenger/deploy && ./scripts/obtain_cert.sh >> /var/log/certbot.log 2>&1
```

### Manual Renewal

```bash
docker compose stop nginx
certbot renew
docker compose start nginx
```

---

## Nginx Configuration

### HTTP → HTTPS Redirect

```nginx
server {
    listen 80;
    server_name de1.seudad.online;
    return 308 https://$host$request_uri;
}
```

Using 308 instead of 301 to preserve POST method and body.

### HTTPS Server

```nginx
server {
    listen 443 ssl http2;
    server_name de1.seudad.online;

    ssl_certificate     /etc/letsencrypt/live/de1.seudad.online/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/de1.seudad.online/privkey.pem;
    ssl_protocols TLSv1.2 TLSv1.3;

    # Frontend
    location / {
        proxy_pass http://frontend:80;
    }

    # API
    location /api/ {
        proxy_pass http://api:8080;
    }

    # WebSocket
    location /ws {
        proxy_pass http://api:8080;
        proxy_http_version 1.1;
        proxy_set_header Upgrade $http_upgrade;
        proxy_set_header Connection "upgrade";
    }
}
```

---

## Database Management

### Backup

```bash
docker compose exec postgres pg_dump -U messenger messenger > backup.sql
```

### Restore

```bash
docker compose exec -T postgres psql -U messenger messenger < backup.sql
```

### Migrations

Migrations are in `deploy/migrations/`. They run automatically on **first** PostgreSQL start (when the data volume is empty).

**Если ошибка `column "username" does not exist`** — база создана по старой схеме (phone). Применить миграцию:

```bash
cd deploy
chmod +x scripts/run_migration.sh
./scripts/run_migration.sh
```

Или вручную:

```bash
docker compose exec -T postgres psql -U messenger messenger < migrations/002_migrate_phone_to_username.sql
```

**Полный сброс** (удалит все данные):

```bash
docker compose down -v
docker compose up -d
```

---

## Monitoring

### Logs

```bash
# All services
docker compose logs -f

# Specific service
docker compose logs -f api

# Last 100 lines
docker compose logs --tail=100 api
```

### Health Check

```bash
curl https://your-domain.com/healthz
# {"status":"ok"}
```

### Container Status

```bash
docker compose ps
```

---

## Scaling

### Horizontal Scaling (API)

```yaml
api:
  ...
  deploy:
    replicas: 3
```

Note: WebSocket connections are stateful. For multiple API instances, use Redis pub/sub for message broadcasting (not implemented in current version).

### Database

For high load, consider:
- PostgreSQL read replicas
- Connection pooling (PgBouncer)
- Redis Cluster

---

## Troubleshooting

### Container won't start

```bash
docker compose logs <service>
```

### Database connection refused

Check if postgres is ready:
```bash
docker compose exec postgres pg_isready
```

### SSL certificate issues

```bash
# Check certificate
openssl s_client -connect your-domain.com:443 -servername your-domain.com

# Renew manually
certbot renew --dry-run
```

### WebSocket not connecting

1. Check nginx config has WebSocket upgrade headers
2. Verify token is valid
3. Check browser console for errors

---

## Security Checklist

- [ ] Change default PostgreSQL password
- [ ] Generate strong JWT_SECRET
- [ ] Enable firewall (only 80, 443, 22)
- [ ] Set up fail2ban
- [ ] Regular security updates
- [ ] Database backups
- [ ] Log monitoring
