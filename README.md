# NightWatch: install, run, release (get.sentrixa.fr)

NightWatch (by SentriXa) is a self-hosted Docker app (the app and MySQL 8.4), one per server. It scans the server's programs and
its apps' lockfiles, and checks them against OSV, endoflife.date, npm and PyPI. This repo is everything needed to install it,
run it, update it, take it down and remove it, and to release and publish that. The app itself (its Docker image) is built
and pushed by the dashboard project, SentriXaBackend; this repo only refers to its image, `ghcr.io/linexa-eu/nightwatch`.

```bash
curl -fsSL https://get.sentrixa.fr/install.sh | sudo sh
sudo nightwatch setup --apps /var/www --address nightwatch.example.fr --email you@example.fr
sudo nightwatch start
```

## What is where

| | |
| --- | --- |
| `src/` | **the files you edit**: `install.sh` (what `curl … \| sudo sh` runs), `nightwatch` (the command: setup, start, update, status, down, remove…), `docker-compose.yml` |
| `scripts/release.sh` | makes a release: checks the image exists, copies `src/` to the root, signs `releases.json`, commits and tags (locally) |
| `scripts/publish.sh` | checks the committed release as get.sentrixa.fr's server will, then pushes `main` |
| `scripts/releases.js` | signs and checks `releases.json`, compares versions (used by the two above) |
| `scripts/release-key.js` | makes the release signing key, once |
| `scripts/rehearse.sh` | the whole flow on this machine (a local registry, a `file://` repo, the server's pull script), tampering included |
| `scripts/try-local.sh` | install what is committed on this machine (WSL), with real containers, before releasing it |
| `scripts/test-update.sh` | tests `nightwatch update` (prod and dev) without Docker: only files matching the signed release replace the command's own |
| `release-key.pem` | the release public key |
| `docs/` | [install.md](docs/install.md) (for those who install it), [releasing.md](docs/releasing.md) (for us), [walkthrough.md](docs/walkthrough.md) |
| the root: `install.sh`, `nightwatch`, `docker-compose.yml`, `VERSION`, `SHA256SUMS`, `releases.json` | **the signed release that get.sentrixa.fr serves**. Written by `scripts/release.sh`, never by hand: a change there that is not signed is refused |

## How a release reaches the servers

1. The dashboard's release (SentriXaBackend) pushes the image `ghcr.io/linexa-eu/nightwatch:X.Y.Z`. That tag is what tells
   installs: once a day the app reads its image's X.Y.Z tags on ghcr.io, then shows a banner and sends one e-mail. So step 2
   follows right after, or owners hear of a version `nightwatch update` cannot install yet.
2. Here: `scripts/release.sh X.Y.Z --notes "…"`, then `scripts/publish.sh`: this repo is the clone of the public GitHub repo
   `LineXa-EU/get.sentrixa.fr`.
3. get.sentrixa.fr's server pulls that repo every 5 minutes and publishes the root files, only if `releases.json` is signed by
   the key pinned on the server (linexa-infra), every file it lists matches, and the version is not older than the live one.
   It publishes nothing else: `src/`, `scripts/` and `docs/` are never served.
4. `sudo nightwatch update` reads `releases.json` and checks it on the server itself, with the key the command carries (the app
   plays no part): the newest version, its image, and the command and compose file, each checked against the signed release.

Details: [docs/releasing.md](docs/releasing.md).

## One key, three places

`release-key.pem` must be the same in three places, or releases are refused:
- here (`scripts/release.sh` signs with the matching private key, `~/.sentrixa/release.key`, which never leaves that machine);
- in every released `nightwatch` (`scripts/release.sh` writes it in): installs check releases with the key of the command
  they run;
- linexa-infra `products/sentrixa-get.yml`, `site.pull.key`: get.sentrixa.fr's server checks releases with it.

The app (SentriXaBackend) holds no key and reads no release: it only announces new image tags.
