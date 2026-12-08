ARG APP_NAME=portfolio

# ---------- 1. Build aset frontend (Vite) ----------
FROM node:lts-slim AS assets
WORKDIR /src
# Sengaja hanya package.json (tanpa package-lock.json dari Windows),
# supaya npm memasang paket native versi Linux dengan benar.
COPY package.json ./
RUN npm install --no-audit --no-fund \
 || (echo "===== npm install gagal, isi log: =====" \
     && tail -n 80 /root/.npm/_logs/*-debug-0.log; exit 1)
COPY . .
RUN npm run build

# ---------- 2. Base Rust + cargo-chef ----------
# Pakai image Rust berbasis bookworm agar versi glibc sama dengan image runtime.
FROM rust:1-slim-bookworm AS chef
RUN apt-get update \
 && apt-get install -y --no-install-recommends pkg-config libssl-dev \
 && rm -rf /var/lib/apt/lists/* \
 && cargo install cargo-chef --locked
WORKDIR /src

# ---------- 3. Buat "resep" dependensi dari Cargo.toml / Cargo.lock ----------
FROM chef AS planner
COPY . .
RUN cargo chef prepare --recipe-path recipe.json

# ---------- 4. Compile dependensi (di-cache), lalu kode aplikasi ----------
FROM chef AS builder
ARG APP_NAME
COPY --from=planner /src/recipe.json recipe.json
# Layer ini hanya dibangun ulang kalau dependensi berubah.
RUN cargo chef cook --release --recipe-path recipe.json
# Setelah itu baru kode Anda sendiri yang di-compile.
COPY . .
RUN cargo build --release \
 && cp "target/release/${APP_NAME}" /server

# ---------- 5. Image runtime yang kecil ----------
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