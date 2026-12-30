# caddy8d

[Caddy](https://caddyserver.com) with [Mercure](https://mercure.rocks) and
[Brotli](https://github.com/dunglas/caddy-cbrotli) compression, plus variants
with the [Souin](https://github.com/darkweak/souin) HTTP cache or
[AnyCable](https://github.com/evilmartians/caddy_anycable). Each of these is
also available with [layer4](https://github.com/mholt/caddy-l4) (TCP/TLS
routing). A `minimal` variant has no plugins at all. A drop-in replacement for the official `caddy` image: same paths,
same default command.

New Caddy, Mercure and plugin releases are picked up automatically. Each one
is built and smoke-tested before it is published.

## Images and tags

Published to Docker Hub (`bock/caddy8d`) and GHCR (`ghcr.io/bb/caddy8d`) for
`linux/amd64` and `linux/arm64`.

| Variant    | Contents                          | Floating tags                     | Pinned tags                              |
|------------|-----------------------------------|-----------------------------------|------------------------------------------|
| `base`     | Caddy, Mercure, cbrotli           | `latest`, `2`, `2.11`, `2.11.9`   | `2.11.9-20261228-1505`                   |
| `souin`    | base + Souin HTTP cache           | `souin`, `2-souin`, `2.11-souin`, `2.11.9-souin` | `2.11.9-souin-20261228-1504` |
| `anycable` | base + AnyCable (WebSocket)       | `anycable`, `2-anycable`, `2.11-anycable`, `2.11.9-anycable` | `2.11.9-anycable-20261228-1504` |
| `l4`       | base + layer4                     | `l4`, `2-l4`, `2.11-l4`, `2.11.9-l4` | `2.11.9-l4-20261228-1504` |
| `souin-l4` | souin + layer4                    | `souin-l4`, `2-souin-l4`, `2.11-souin-l4`, `2.11.9-souin-l4` | `2.11.9-souin-l4-20261228-1505` |
| `anycable-l4` | anycable + layer4              | `anycable-l4`, `2-anycable-l4`, `2.11-anycable-l4`, `2.11.9-anycable-l4` | `2.11.9-anycable-l4-20261228-1504` |
| `minimal`  | Caddy only, no plugins            | `minimal`, `2-minimal`, `2.11-minimal`, `2.11.9-minimal` | `2.11.9-minimal-20261228-1504` |

`minimal` contains what the official `caddy` image does, but is rebuilt weekly
with current Go, Alpine and dependency versions, so security fixes in those
don't have to wait for the next Caddy release.

The version in the tag is the Caddy version compiled in. The floating tags
follow rebuilds: new plugin releases and weekly Alpine updates. A dated tag
always points to one specific build, so use it to pin a server or roll back.

### Checking the versions of an image

Labels hold the version of each component in the image. Read them from the
registry, without pulling (a multi-arch tag needs a platform):

```sh
docker buildx imagetools inspect bock/caddy8d:2 \
  --format '{{json (index .Image "linux/amd64").Config.Labels}}'
```

or from a running container:

```sh
docker inspect --format '{{index .Config.Labels "io.github.bb.caddy8d.mercure.version"}}' <container>
```

- `io.github.bb.caddy8d.<component>.version`, with `caddy` and `go` in every
  image and `mercure`, `cbrotli`, `souin`, `anycable` and `l4` in the variants
  that contain them.
- `org.opencontainers.image.version` is the dated tag of that exact build,
  whichever tag you pulled: use it to pin or to roll back to this image.

Builds up to 2026-12-28 don't have the component labels, and their
`image.version` is only the Caddy version.

## Verifying an image

Each published multi-arch image has a signed attestation of the commit and
workflow run that built it. Check it with the
[GitHub CLI](https://cli.github.com):

```sh
gh attestation verify oci://index.docker.io/bock/caddy8d:2 --repo bb/caddy8d
```

An SBOM (SPDX) and the build provenance are attached to the image:

```sh
docker buildx imagetools inspect bock/caddy8d:2 --format '{{json .SBOM}}'
docker buildx imagetools inspect bock/caddy8d:2 --format '{{json .Provenance}}'
```

The Alpine packages that were upgraded compared to the official `caddy` image
are listed in a label:

```sh
docker pull bock/caddy8d:2
docker image inspect bock/caddy8d:2 \
  --format '{{index .Config.Labels "io.github.bb.caddy8d.alpine-upgrades"}}'
```

Images are scanned with Trivy; the summary of each
[workflow run](https://github.com/bb/caddy8d/actions/workflows/docker.yml)
lists the HIGH and CRITICAL findings. Findings don't block a release, so that
they can't hold back other security fixes, but a fixable one marks the run as
failed. A pending Alpine package update does block it.

## Usage

```yaml
services:
  caddy:
    image: bock/caddy8d:2
    environment:
      MERCURE_PUBLISHER_JWT_KEY: ${MERCURE_PUBLISHER_JWT_KEY:?}
      MERCURE_SUBSCRIBER_JWT_KEY: ${MERCURE_SUBSCRIBER_JWT_KEY:?}
    volumes:
      - ./Caddyfile:/etc/caddy/Caddyfile:ro
      - ./mercure:/mercure
      - caddy_data:/data
      - caddy_config:/config
volumes:
  caddy_data:
  caddy_config:
```

See [examples/](examples/) for a complete Caddyfile with two Mercure hubs.

## Layer 4 (TCP/TLS routing)

The `*-l4` variants add the [layer4 app](https://github.com/mholt/caddy-l4).
Its most useful mode next to websites is a listener wrapper: the HTTPS
server keeps port 443, and connections for selected TLS names are taken off
before HTTP sees them, terminated with the certificate Caddy already manages
for that name, and proxied as plain TCP. That puts, for example, a TURN
server (`turns:` over TLS) on 443 next to the websites, for clients on
networks that only allow port 443:

```caddyfile
{
	servers :443 {
		listener_wrappers {
			layer4 {
				@turn tls sni turn.example.com
				route @turn {
					tls
					proxy tcp/turn-backend:3478
				}
			}
			tls
		}
	}
}

# Makes Caddy obtain and renew the certificate for the diverted name
turn.example.com {
	respond 404
}
```

Every other connection falls through to the `tls` wrapper and is served as
usual; HTTP/3 (UDP 443) is not affected. The smoke test checks both paths on
one port. Upstream marks the layer4 app as experimental: its configuration
may change between releases.

## Upgrading from Mercure 0.x

Mercure 1.0 changed the protocol: tokens are OAuth access tokens, subscribers
use `match=` instead of `topic=`, and JWT keys move into `issuer` blocks
([upgrade guide](https://github.com/dunglas/mercure/blob/main/docs/UPGRADE.md)).
A 0.x Caddyfile **fails to start** without changes. These images are built
with the same compatibility tags as the official Mercure builds, so existing
apps keep working once each `mercure` block gets two changes:

```caddyfile
mercure {
	name app                          # required when there is more than one hub
	protocol_version_compatibility 8  # accept 0.x clients and tokens
	publisher_jwt {env.MERCURE_PUBLISHER_JWT_KEY}
	subscriber_jwt {env.MERCURE_SUBSCRIBER_JWT_KEY}
	transport bolt {
		path /mercure/app-mercure.db
	}
}
```

Compatibility mode relaxes token validation and accepts the token in the URL
query, so also redact `authorization` from access logs (see
[examples/Caddyfile](examples/Caddyfile)). Plan to migrate the apps' tokens
and subscribe URLs and then remove `protocol_version_compatibility`.

## Known limitations

- The `anycable` variants build caddy_anycable from a
  [fork](https://github.com/bb/caddy-anycable) with two changes. It supports
  AnyCable 1.6, and it fixes a bug: without the fix, on
  Caddy 2.11.8+ the WebSocket upgrade answers `500` and SSE answers `501`
  when `encode` runs in front of `anycable`.
  Both are offered upstream
  ([AnyCable 1.6](https://github.com/anycable/caddy-anycable/pull/12),
  [fix](https://github.com/anycable/caddy-anycable/pull/11)); the fork is used
  until they are merged.
- AnyCable (v1.6.24) is updated by hand, not automatically: it moved to
  [a new repository](https://github.com/anycable/anycable) but kept its old Go
  module path. Since AnyCable 1.6, WebSocket writes time out after 2 seconds
  (`ws_write_timeout`), and clients with more than 1 MB of queued messages are
  disconnected (`ws_max_pending_size`).
- Souin logs a warning that its default in-memory storage is meant for
  development. It works; for a shared or persistent cache, a storage module
  from [darkweak/storages](https://github.com/darkweak/storages) would need to
  be added to `variants/souin`.
- The official `caddy` base image can lag behind Caddy releases. Only the
  binary is replaced, so trust `caddy version`, not the base image tag.

## Building locally

```sh
./build.sh                # build and smoke-test all seven variants
./build.sh souin          # just one
tests/smoke.sh caddy8d:base base
```

Each variant is a small Go module in `variants/<name>/` (`main.go` imports the
plugins, `go.mod` pins their versions). To add a plugin, add its import to
`main.go` and run `go get <module>@latest && go mod tidy` in that directory.

## Licenses

This repository is licensed under the [AGPL-3.0](LICENSE). Depending on the
variant, the images bundle Caddy and caddy-l4 (Apache-2.0), Mercure (AGPL-3.0), and cbrotli, Souin and
caddy_anycable (MIT). All are unmodified except caddy_anycable, which is
built from [a fork](https://github.com/bb/caddy-anycable) with two changes (see
Known limitations). This repository (the `go.mod`/`go.sum` files pin exact
versions) is the corresponding source.
