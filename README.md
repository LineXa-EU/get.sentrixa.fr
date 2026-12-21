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
| `src/` | **the files you edit**: `install.sh`, `nightwatch` (the command), `docker-compose.yml` |
| the root: `install.sh`, `nightwatch`, `docker-compose.yml`, `VERSION`, `SHA256SUMS`, `releases.json` | **the signed release get.sentrixa.fr serves**, written by `scripts/release.sh` from `src/`. Never edit them by hand: unsigned changes are refused |
| `scripts/release.sh` | makes a release from `src/`: signs it, commits and tags it (locally) |
| `scripts/publish.sh` | checks it as get.sentrixa.fr's server will, then pushes `main` |
| `scripts/releases.js` | signs and checks `releases.json` (used by the two above) |
| `scripts/release-key.js` | makes the signing key, once |
| `scripts/try-local.sh` | serves a release of what is committed on this machine, to install it before releasing it |
| `release-key.pem` | the release public key |
| `docs/` | [install.md](docs/install.md) (for those who install it), [releasing.md](docs/releasing.md) (for us) |

A release: the dashboard pushes the image `X.Y.Z`; here `scripts/release.sh X.Y.Z --notes "…"`, then `scripts/publish.sh`;
get.sentrixa.fr publishes it within 5 minutes, once it has checked the signature. Details: [docs/releasing.md](docs/releasing.md).
