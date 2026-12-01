# =============================================================================
# Dockerfile — ngx_http_greylist_module
#
# Multi-stage build:
#   builder  — compiles the dynamic module against nginx source
#   runtime  — minimal nginx image with the compiled .so
#
# Usage:
#   docker build -t nginx-greylist .
#   docker run -p 80:80 nginx-greylist
#
# Both stages use the same nginx image, and the builder downloads the source of
# the nginx version in it (--with-compat modules only load into the same
# version), so the image's tag is the only version to change.
# =============================================================================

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

COPY config ./nginx-greylist-module/config
COPY src/   ./nginx-greylist-module/src/

RUN cd nginx-${NGINX_VERSION} \
    && ./configure                                            \
          --with-compat                                       \
          --with-http_ssl_module                              \
          --with-http_v2_module                               \
          --add-dynamic-module=/build/nginx-greylist-module  \
    && make modules -j"$(nproc)"                              \
    && cp objs/ngx_http_greylist_module.so /build/

# ── Stage 2: runtime ──────────────────────────────────────────────────────────
FROM nginx:1.31.10@sha256:a786635fd3c7b9a57ea089ab1c0713e510f3b548b65fe699ce3d59e4a926b37e

COPY --from=builder /build/ngx_http_greylist_module.so \
                    /usr/lib/nginx/modules/ngx_http_greylist_module.so

COPY nginx/nginx.conf  /etc/nginx/nginx.conf
COPY nginx/conf.d/     /etc/nginx/conf.d/

EXPOSE 80 443
CMD ["nginx", "-g", "daemon off;"]
