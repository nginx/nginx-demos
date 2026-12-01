CC ?= gcc
CFLAGS ?= -O2 -Wall -Wextra -Werror -I./src

# NGINX source tree to build the module against, for the dynamic and static targets.
NGINX_SRC ?=

.PHONY: all test dynamic static check-nginx-src clean docker-build docker-test

all: test_dns_parser

test_dns_parser: src/ngx_dns_parser.c test/test_dns_parser.c
	$(CC) $(CFLAGS) $^ -o $@

test: test_dns_parser
	./test_dns_parser

# Builds ngx_stream_dns_module.so here, for an nginx of the same version as NGINX_SRC.
dynamic: check-nginx-src
	cd "$(NGINX_SRC)" && ./configure --with-compat --with-stream --add-dynamic-module="$(CURDIR)"
	$(MAKE) -C "$(NGINX_SRC)" modules
	cp "$(NGINX_SRC)/objs/ngx_stream_dns_module.so" .

# Builds nginx with the module compiled in: $(NGINX_SRC)/objs/nginx.
static: check-nginx-src
	cd "$(NGINX_SRC)" && ./configure --with-stream --add-module="$(CURDIR)"
	$(MAKE) -C "$(NGINX_SRC)"

check-nginx-src:
	@test -x "$(NGINX_SRC)/configure" || \
		{ echo "Set NGINX_SRC to an NGINX source tree, e.g. make NGINX_SRC=/path/to/nginx-1.31.10 dynamic" >&2; exit 1; }

clean:
	rm -f test_dns_parser *.o *.so

docker-build:
	docker build -t ngx_stream_dns_module .

# Builds the image, starts it and sends it DNS queries (the CI smoke test).
docker-test:
	../../.github/scripts/smoke.sh nginx/ngx_stream_dns_module
