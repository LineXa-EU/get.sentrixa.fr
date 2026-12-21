# NightWatch: install, run, release (get.sentrixa.fr)

NightWatch (by SentriXa) is a self-hosted Docker app (the app and MySQL 8.4), one per server. It scans the server's programs and
its apps' lockfiles against OSV, endoflife.date, npm and PyPI. This repo is everything to install, run, update and remove it,
and to release that. The app itself (its image, `ghcr.io/linexa-eu/nightwatch`) is built by the dashboard project,
SentriXaBackend.

```bash
curl -fsSL https://get.sentrixa.fr/install.sh | sudo sh      # installs, sets up, starts; shows the login once
```

## What is where

| | |
| --- | --- |
| `install.sh`, `nightwatch` (the command), `docker-compose.yml` | **what servers download, and the files you edit** |
| `VERSION`, `SHA256SUMS`, `releases.json` | the signature of the last release, written by `scripts/release.sh new`. get.sentrixa.fr serves only files that match it: an edit is served once it is released |
| `scripts/release.sh` | `try` (install what is committed on this machine), `new X.Y.Z` (sign a release), `publish` (check, then push), `key` (once) |
| `scripts/releases.js` | the signing and checking it uses |
| `release-key.pem` | the release public key |
| `docs/` | [install.md](docs/install.md) (for those who install it), [releasing.md](docs/releasing.md) (for us) |

A release: the dashboard pushes the image `X.Y.Z`; here `scripts/release.sh new X.Y.Z --notes "…"`, then
`scripts/release.sh publish`; get.sentrixa.fr publishes it within 5 minutes, once it has checked the signature.
Details: [docs/releasing.md](docs/releasing.md).
