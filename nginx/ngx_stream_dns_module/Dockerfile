# Builds ngx_stream_dns_module as a dynamic module for the official nginx image and runs it with a
# stream server on port 5353 (UDP and TCP) that parses DNS and proxies it to 8.8.8.8.
#
# Both stages use the same nginx image, and the builder compiles the module against the source of
# the nginx version in it (--with-compat modules only load into the same version), so the image's
# tag is the only version to change.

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

COPY config Makefile ./ngx_stream_dns_module/
COPY src/  ./ngx_stream_dns_module/src/
COPY test/ ./ngx_stream_dns_module/test/

WORKDIR /build/ngx_stream_dns_module

# The parser's C unit tests (the build fails if they do), then the module, with the Makefile's
# targets the README documents.
RUN make test
RUN make -j"$(nproc)" NGINX_SRC="/build/nginx-${NGINX_VERSION}" dynamic

# ── Integration test (tests/ci.sh builds it with --target test) ────────────────
# Runs a local DNS responder and sends queries through NGINX over UDP and TCP; run it on the
# runtime container's network, with tests/nginx.conf.
FROM python:3.12-slim@sha256:e55523f127124e5edc03ba201e3dbbc85172a2ec40d8651ac752364b23dfd733 AS test
COPY test/test_nginx.py /test_nginx.py
ENTRYPOINT ["python3", "/test_nginx.py"]
CMD ["127.0.0.1", "5353", "15300"]

# ── Stage 2: runtime ──────────────────────────────────────────────────────────
FROM nginx:1.31.10@sha256:a786635fd3c7b9a57ea089ab1c0713e510f3b548b65fe699ce3d59e4a926b37e

COPY --from=builder /build/ngx_stream_dns_module/ngx_stream_dns_module.so \
                    /usr/lib/nginx/modules/ngx_stream_dns_module.so

COPY nginx.conf /etc/nginx/nginx.conf

EXPOSE 5353/udp 5353/tcp
CMD ["nginx", "-g", "daemon off;"]
