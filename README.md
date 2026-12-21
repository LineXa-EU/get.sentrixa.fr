# NightWatch: install, run, release (get.sentrixa.fr)

NightWatch (by SentriXa) is a self-hosted Docker app (the app and MySQL 8.4), one per server. It scans the server's programs and
its apps' lockfiles against OSV, endoflife.date, npm and PyPI. This repo is everything to install, run, update and remove it,
and to publish that. The app itself (its image, `ghcr.io/linexa-eu/nightwatch`) is built by the dashboard project,
SentriXaBackend, with its own releases.

```bash
curl -fsSL https://get.sentrixa.fr/install.sh | sudo sh      # installs, sets up, starts; shows the login once
```

## What is where

| | |
| --- | --- |
| `install.sh`, `nightwatch` (the command), `docker-compose.yml` | **what servers download, and the files you edit** |
| `VERSION`, `SHA256SUMS`, `releases.json` | the number and signature of these files, written by `scripts/release.sh publish`. get.sentrixa.fr serves only files that match it |
| `scripts/release.sh` | `publish` (in place of git push: signs what changed, then pushes), `try` (install what is committed on this machine), `key` (once) |
| `scripts/releases.js` | the signing and checking it uses |
| `release-key.pem` | the release public key |
| `docs/` | [install.md](docs/install.md) (for those who install it), [releasing.md](docs/releasing.md) (for us) |

Changed something here: commit, then `scripts/release.sh publish`; get.sentrixa.fr has it within 5 minutes, once it has checked
the signature. The app's releases (its image) are the dashboard project's, on their own.
Details: [docs/releasing.md](docs/releasing.md).