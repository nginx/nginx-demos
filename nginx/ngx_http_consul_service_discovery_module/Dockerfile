FROM nginx:1.31.10-alpine@sha256:7fc0fb4af7bf006aeb31aea88069976060f8f0a0a86b667126742cc17f4e31ae AS build

RUN apk add --no-cache \
        gcc musl-dev make pcre2-dev openssl-dev zlib-dev linux-headers

# Download NGINX source matching the installed binary
RUN NGINX_VER=$(nginx -v 2>&1 | grep -oE '[0-9]+\.[0-9]+\.[0-9]+') && \
    wget -q "https://nginx.org/download/nginx-${NGINX_VER}.tar.gz" -O /tmp/nginx.tar.gz && \
    tar -xzf /tmp/nginx.tar.gz -C /tmp

COPY . /tmp/ngx_http_consul_service_discovery

RUN NGINX_VER=$(nginx -v 2>&1 | grep -oE '[0-9]+\.[0-9]+\.[0-9]+') && \
    cd /tmp/nginx-${NGINX_VER} && \
    ./configure \
        --with-compat \
        --with-http_ssl_module \
        --with-http_v2_module \
        --add-dynamic-module=/tmp/ngx_http_consul_service_discovery && \
    make modules -j$(nproc) && \
    cp objs/ngx_http_consul_service_discovery_module.so /etc/nginx/modules/

# ── Final image ──────────────────────────────────────────────────────────
FROM nginx:1.31.10-alpine@sha256:7fc0fb4af7bf006aeb31aea88069976060f8f0a0a86b667126742cc17f4e31ae

COPY --from=build /etc/nginx/modules/ngx_http_consul_service_discovery_module.so \
                  /etc/nginx/modules/

COPY examples/nginx.conf /etc/nginx/nginx.conf

EXPOSE 8080
CMD ["nginx", "-g", "daemon off;"]
