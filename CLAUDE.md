# caddy8d

Custom Caddy image for several servers, replacing an older self-built xcaddy
image. Base variant: Caddy + Mercure + caddy-cbrotli. Extra variants: `souin`,
`anycable`, and a `-l4` twin of each (`l4`, `souin-l4`, `anycable-l4`) that
adds mholt/caddy-l4. `minimal` is Caddy without plugins.
Images are rebuilt automatically on every upstream stable release.
User-facing docs, tags and limitations live in README.md; it is also the
Docker Hub description.
Sibling project with the same CI approach: github.com/bb/frankenpress.

## How it works

- `variants/<name>/{main.go,go.mod,go.sum}`: one Go module per variant, built
  with plain `go build` (Caddy's build-from-source method), selected by
  `--build-arg VARIANT`. Upstream releases arrive as Dependabot `gomod` PRs.
- `Dockerfile`: golang builder → official `caddy:*-alpine` with the binary
  replaced. Base images pinned by digest.
- `.github/workflows/docker.yml`: every run (PR, push, weekly, dispatch)
  builds, runs `tests/smoke.sh`, and only then pushes. PRs: amd64 only, no push.
  `create-manifests` derives tags from `caddy version` of the built image.
  It assembles them from the digests the build jobs hand over (after checking
  that pushed and tested layers match) and signs the result.
  Component version labels are read from the tested binary (`caddy
  build-info`; for AnyCable the `=>` line counts). `image.version` is the
  dated tag, so all jobs share the `build-date` job's timestamp.
  Build jobs push to GHCR only; `create-manifests` copies the finished
  images to Docker Hub, whose pull limit once blocked a publish.
  `fixable-vulnerabilities` runs last and only turns the run red: a finding
  must never block publishing. PRs don't push, so all of this first runs on
  `main`.
- `dependabot-automerge.yml` merges non-major Dependabot PRs once checks pass,
  then dispatches `docker.yml` (merges by GITHUB_TOKEN trigger nothing).

## Verification bar

A change is done when `./build.sh` (all seven variants) ends with
`ALL CHECKS PASSED` for each. Smoke tests exercise each plugin for real
(publish/subscribe, cache hit, WebSocket broadcast, layer4 SNI split on a
TLS port), not just module presence.
When adding a check, run a negative control once to watch it go red; a check
that compared a constant string once passed for the wrong reason.

## Gotchas (each cost a debugging round)

- **xcaddy is avoided on purpose**: it pins Caddy to the builder image's
  version, so a plugin needing a newer Caddy breaks the build. That was why
  the old image no longer built (Mercure 1.0.3 needs Caddy ≥ 2.11.7, the
  builder had 2.11.6).
- **Mercure 1.0 is a protocol break.** 0.x Caddyfiles fail to start. We build
  with the `deprecated_*` tags in `GO_TAGS`
  (like official Mercure builds) so servers can run
  `protocol_version_compatibility 8` until their apps migrate. Every hub after
  the first needs `name`. `examples/Caddyfile` is a migrated production config and
  the smoke test validates it, so a release that breaks this config fails CI.
- **AnyCable is bumped by hand** (`anycable-updates.yml` opens an issue when
  AnyCable or nats-server has a new release): anycable-go is archived; development goes
  on in github.com/anycable/anycable, which kept the module path
  `github.com/anycable/anycable-go`. So it is only usable through the
  `replace` in both anycable `go.mod`s (Go ignores `replace` in
  dependencies, so the fork's own one doesn't count here). To bump: change
  that version in both, `go mod tidy`, build; if the plugin no longer
  compiles, fix the fork first. The `v1.5.x` in `require` has no effect.
  caddy_anycable has no tags (pseudo-version). The embedded `nats-server` is
  raised by hand in `variants/anycable/go.mod`; check that
  `embed_nats true` + `pubsub nats` still starts after bumping it or
  AnyCable, since the smoke test doesn't cover it. With embedded NATS, a
  forced `caddy reload` fails (also with 1.5.2): restart instead.
- **caddy_anycable comes from the fork** github.com/bb/caddy-anycable
  (`replace` in both anycable `go.mod`s, pinned to a commit). Upstream
  v0.0.0-…3210671cc381 passes Caddy's wrapped writer straight to anycable-go,
  which type-asserts `http.Hijacker`/`http.Flusher`; Caddy wrappers only
  offer them via `Unwrap()`. Since 2.11.8 `encode` wraps every response, so
  WebSocket → 500, SSE → 501. The fork wraps the writer with
  `http.ResponseController`. Its branch `anycable-1.6` (on top of the #11
  branch) adapts the plugin to AnyCable 1.6 (`config.Path` →
  `config.WS.Paths`), offered as anycable/caddy-anycable#12. Once upstream has both, drop its `replace`, bump
  caddy_anycable, and remove the fork note from README.md (limitations and
  licenses). Dependabot doesn't bump a `replace`d module.
  `reverse_proxy` WebSockets behind `encode` were never affected: test that
  with a readiness wait for the backend, or the proxy answers 500 too and
  the test lies.
- AnyCable's HTTP broadcaster binds `127.0.0.1:8090`, so the test broadcasts
  via `docker exec` + busybox `wget`.
- **`-l4` variants are full copies** of their parent's Go module plus
  `github.com/mholt/caddy-l4`; `smoke.sh` strips the suffix to pick the
  parent's checks. A hand-made pin in a parent's `go.mod` (e.g. anycable's
  `nats-server`) must be made in its `-l4` twin too. Test configs
  `tests/caddy/*-l4.Caddyfile` are the parent's plus `import
  l4-global.caddy` (inside the global block) and `import l4-site.caddy`.
- **`minimal` needs `dependency-type: all` in dependabot.yml**: its only direct
  dependency is Caddy, which asks for older versions. In the other variants
  Mercure's releases raise the indirect ones. It started from base's versions.
- **layer4 listener wrapper**: a lone `tls` in `listener_wrappers` is a
  config error ("unnecessary … first position"), so a negative control must
  drop the whole `servers` block, not just the `layer4` part. The test
  trusts Caddy's internal root from `/data/caddy/pki/authorities/local/`
  instead of skipping verification.
- `setcap` runs in the builder stage: doing it in the final stage duplicates
  the ~57MB binary in a new layer. The final stage asserts it with `getcap`.
- **Alpine fixes need `apk upgrade` plus a cache-buster**: the weekly rebuild
  once shipped old packages for weeks because the `apk` layer was `CACHED`.
  `ALPINE_REFRESH` must differ per run but match between CI's Build and Push
  steps. The smoke test fails if a package update is pending.
- The official caddy image lags Caddy releases; that's expected (binary is
  replaced).
- Run tag/regex snippets under `bash` locally: the user's shell is zsh, where
  `BASH_REMATCH` is empty.

## Secrets

Never copy Caddyfiles from servers into the repo: they contain real Mercure
JWT keys. Use `{env.*}` placeholders and test-only keys.

The repository is public: no server names, hostnames, paths, customer or
app names here, in examples or in commit messages. Keep per-server notes
outside the repo.

## Status and plan

Done (2026-10-04): github.com/bb/caddy8d publishes all variants for amd64
and arm64 (first build: Caddy 2.11.7, tags `2.11.7-20261004-1328`).

Repo setup done: Docker Hub secrets and description; branch protection on `main` requiring
`build (<variant>, linux/amd64)` for all variants (PRs build amd64
only, so never require arm64 checks), admins not enforced, no reviews;
repository auto-merge enabled (`gh pr merge --auto` needs it). When adding or
renaming a variant, update the required checks too.

Rollout recipe for a server: baseline with a check script, validate
the migrated Caddyfile with the new image in a `--network none` container
against copies of the bolt DBs (live ones are locked), stop, back up the DBs,
switch, rerun the check and diff. If the Caddyfile sends Caddy's own log to a
file, `caddy validate` errors land there, not on stderr.

Next:
1. Once the apps use Mercure 1.0 tokens/`match=`, drop compatibility mode
   on the servers.
2. Follow anycable/caddy-anycable#11 (fix for WebSocket/SSE behind
   `encode`) and #12 (AnyCable 1.6, builds on #11); drop the fork once both
   are merged.

Decided: image names `bock/caddy8d` and `ghcr.io/bb/caddy8d`; repository
license AGPL-3.0 (matches Mercure).
