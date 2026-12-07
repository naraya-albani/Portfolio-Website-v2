ARG APP_NAME=portfolio

# ---------- 1. Build aset frontend (Vite) ----------
FROM node:lts-slim AS assets
WORKDIR /src
COPY package*.json ./
RUN npm ci
COPY . .
RUN npm run build

# ---------- 2. Compile aplikasi Rust ----------
FROM rust:1-slim-bookworm AS builder
ARG APP_NAME
WORKDIR /src
RUN apt-get update \
 && apt-get install -y --no-install-recommends pkg-config libssl-dev \
 && rm -rf /var/lib/apt/lists/*
COPY . .
RUN cargo build --release \
 && cp "target/release/${APP_NAME}" /server

# ---------- 3. Image runtime yang kecil ----------
FROM debian:bookworm-slim AS runtime
RUN apt-get update \
 && apt-get install -y --no-install-recommends ca-certificates libssl3 \
 && rm -rf /var/lib/apt/lists/* \
 && useradd --create-home --uid 10001 app
WORKDIR /app

# Binary + folder yang wajib ada di sebelahnya (lihat docs Deployment Laravel Rust)
COPY --from=builder /server ./server
COPY --from=assets  /src/public ./public
COPY resources/views ./resources/views
COPY storage ./storage
RUN chown -R app:app /app/storage

USER app

# Vercel mengirim port lewat $PORT (default 80); Laravel Rust membaca SERVER_PORT.
ENV APP_ENV=production \
    APP_DEBUG=false \
    SERVER_HOST=0.0.0.0

CMD ["sh", "-c", "export SERVER_PORT=\"${PORT:-80}\"; exec ./server"]
