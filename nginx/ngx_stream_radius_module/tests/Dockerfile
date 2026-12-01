# Smoke-test image for ngx_stream_radius_module (used by tests/ci.sh).
# Runs the C unit tests, compiles the dynamic module against the NGINX in the pinned base image,
# and installs it into the matching runtime image with the vendor dictionaries.

# ── Stage 1: builder ──────────────────────────────────────────────────────────
FROM nginx:1.31.10@sha256:a786635fd3c7b9a57ea089ab1c0713e510f3b548b65fe699ce3d59e4a926b37e AS builder

RUN apt-get update && apt-get install -y --no-install-recommends \
        build-essential \
        libpcre2-dev    \
        libssl-dev      \
        zlib1g-dev      \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /build

RUN curl -fsSL "https://nginx.org/download/nginx-${NGINX_VERSION}.tar.gz" | tar -xz

COPY config Makefile ./ngx_stream_radius_module/
COPY src/   ./ngx_stream_radius_module/src/
COPY dict/  ./ngx_stream_radius_module/dict/
COPY tests/ ./ngx_stream_radius_module/tests/

WORKDIR /build/ngx_stream_radius_module

RUN make test
RUN make -j"$(nproc)" NGINX_SRC="/build/nginx-${NGINX_VERSION}" dynamic \
    && cp "/build/nginx-${NGINX_VERSION}/objs/ngx_stream_radius_module.so" /build/

# ── Integration test (tests/ci.sh builds it with --target test) ───────────────
FROM python:3.12-slim@sha256:e55523f127124e5edc03ba201e3dbbc85172a2ec40d8651ac752364b23dfd733 AS test
COPY tests/test_nginx.py /test_nginx.py
ENTRYPOINT ["python3", "/test_nginx.py"]
CMD ["127.0.0.1", "1812", "18120"]

# ── Stage 2: runtime ──────────────────────────────────────────────────────────
FROM nginx:1.31.10@sha256:a786635fd3c7b9a57ea089ab1c0713e510f3b548b65fe699ce3d59e4a926b37e

COPY --from=builder /build/ngx_stream_radius_module.so \
                    /usr/lib/nginx/modules/ngx_stream_radius_module.so
COPY dict/ /etc/nginx/radius/
