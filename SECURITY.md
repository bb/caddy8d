# Security Policy

## Supported Versions

Only the latest build of each variant receives fixes. Images are rebuilt weekly and on new upstream releases, which picks up Caddy, plugin, Go and Alpine security fixes. Tags of older Caddy versions and dated tags are never updated; pin a dated tag (see [Images and tags](README.md#images-and-tags)) only as long as you keep updating it.

AnyCable is the exception: it is updated by hand (see [Known limitations](README.md#known-limitations)).

## Reporting a Vulnerability

Please report vulnerabilities privately through GitHub: open the repository's **Security** tab and choose **Report a vulnerability**, or go to https://github.com/bb/caddy8d/security/advisories/new.

Please don't open a public issue for security problems.

In scope are the image itself (Dockerfile, build and publishing workflows, how the plugins are combined) and the [caddy_anycable fork](https://github.com/bb/caddy-anycable) it uses. Vulnerabilities in Caddy, Mercure, Souin, AnyCable or other bundled software belong with their maintainers. If a fix is already released there but missing from the latest image, a normal public issue is fine.
