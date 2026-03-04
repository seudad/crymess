#!/bin/bash
set -e

DOMAIN="api.crymess.ru"
EMAIL="seudad@icloud.com"

echo "=== Installing certbot ==="
apt-get update && apt-get install -y certbot

echo "=== Obtaining SSL certificate for $DOMAIN ==="
certbot certonly --standalone \
  --non-interactive \
  --agree-tos \
  --email "$EMAIL" \
  -d "$DOMAIN"

echo "=== Certificate obtained ==="
echo "Certificate location: /etc/letsencrypt/live/$DOMAIN/"
echo ""
echo "Now you can start docker compose:"
echo "  cd deploy/api-server && docker compose up -d --build"
