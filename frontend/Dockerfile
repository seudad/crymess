FROM ghcr.io/cirruslabs/flutter:3.38.10 AS builder

WORKDIR /app
COPY . .
RUN flutter build web --release \
    --dart-define=API_BASE_URL=https://de1.seudad.online

FROM nginx:1.27-alpine
COPY --from=builder /app/build/web /usr/share/nginx/html
EXPOSE 80
