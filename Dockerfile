# Custom Caddy with Mercure and Brotli, in several variants:
#
#   docker build --build-arg VARIANT=base .      # Caddy + Mercure + cbrotli
#   docker build --build-arg VARIANT=souin .     # base + Souin (HTTP cache)
#   docker build --build-arg VARIANT=anycable .  # base + AnyCable
#
# Each also exists with the layer4 app (TCP/TLS routing, mholt/caddy-l4):
# VARIANT=l4, souin-l4, anycable-l4.
#
# VARIANT=minimal is Caddy without any plugins.
#
# Plugin versions come from variants/<VARIANT>/go.mod (bumped by Dependabot),
# not from xcaddy: xcaddy pins Caddy to the builder image's version, which
# breaks as soon as a plugin requires a newer Caddy than the image ships.
#
# Base images are pinned by digest and bumped by Dependabot.

FROM golang:1.27.5-alpine3.24@sha256:73ccbb50bd7aee45389a12248d61e76f144a841429551fd6208201b535b09868 AS builder

# cbrotli links against the C brotli library, so the build needs cgo
RUN apk add --no-cache gcc musl-dev brotli-dev git libcap-setcap

ARG VARIANT=base
# deprecated_*: like official Mercure builds, keep 0.x clients and tokens
# working under `protocol_version_compatibility 8` (see README.md, Mercure 1.0)
# no*: like official Caddy builds, leave out database drivers Caddy never uses
ARG GO_TAGS="deprecated_topic deprecated_claim deprecated_transport nobadger nomysql nopgx"
WORKDIR /src
COPY variants/${VARIANT}/go.mod variants/${VARIANT}/go.sum ./
RUN --mount=type=cache,target=/go/pkg/mod go mod download
COPY variants/${VARIANT}/ ./
RUN --mount=type=cache,target=/go/pkg/mod --mount=type=cache,target=/root/.cache/go-build \
    CGO_ENABLED=1 go build -tags "$GO_TAGS" -trimpath -ldflags '-s -w' -o /usr/bin/caddy . \
    # Lets a non-root caddy bind to ports below 1024, like the official image.
    # Set here rather than in the final stage, where changing the file would
    # store the whole binary in a second layer; COPY keeps the capability.
    && setcap cap_net_bind_service=+ep /usr/bin/caddy


# The official image provides the layout (/etc/caddy, /data, /config, default
# Caddyfile, XDG env, CMD); only the binary is replaced. Its tag can lag behind
# the Caddy version in go.mod: `caddy version` is what counts.
FROM caddy:2.11.9-alpine@sha256:003a97808e781aa9f7e75cc2f43d34d461099031faf5e20faefb9f61126836f0

ARG VARIANT=base
# The base image's packages are as old as its digest, so upgrade them. A new
# ALPINE_REFRESH value per build keeps this layer from coming out of the build
# cache (a declared ARG is part of the cache key of every RUN after it).
ARG ALPINE_REFRESH=
# The list of upgrades is kept for CI, which puts it into the run summary and
# an image label. (No pipe into tee: it would hide a failed upgrade.)
RUN mkdir -p /usr/share/caddy8d \
    && apk upgrade --no-cache > /tmp/upgrade.log && cat /tmp/upgrade.log \
    && sed -n 's/^([0-9]*\/[0-9]*) //p' /tmp/upgrade.log | sed 's/^Upgrading //' > /usr/share/caddy8d/alpine-upgrades.txt \
    && rm /tmp/upgrade.log \
    && if [ "$VARIANT" != minimal ]; then apk add --no-cache brotli-libs; fi
COPY --from=builder /usr/bin/caddy /usr/bin/caddy
RUN getcap /usr/bin/caddy | grep -q cap_net_bind_service \
    && caddy version \
    && if [ "$VARIANT" != minimal ]; then \
        caddy list-modules --skip-standard | grep -qx http.handlers.mercure \
        && caddy list-modules --skip-standard | grep -qx http.encoders.br; fi \
    && case "$VARIANT" in l4|*-l4) caddy list-modules --skip-standard | grep -qx caddy.listeners.layer4 ;; esac

# vendor and documentation would otherwise be those of the official image; CI
# adds the other labels, including the component versions
LABEL org.opencontainers.image.variant=${VARIANT} \
      org.opencontainers.image.vendor=https://github.com/bb \
      org.opencontainers.image.documentation=https://github.com/bb/caddy8d#readme
