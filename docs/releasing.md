# Releasing NightWatch (us)

A release is two projects, in this order:
1. **The image**: the dashboard project, `/root/linexa/SentriXaBackend`, builds and pushes `ghcr.io/linexa-eu/nightwatch:X.Y.Z`
   (its own release script; that project knows nothing of this one).
2. **What installs download**: this repo signs and publishes `install.sh`, `nightwatch`, `docker-compose.yml`, `VERSION`,
   `SHA256SUMS` and `releases.json` for that version, through get.sentrixa.fr.

## Once: the signing key

`node scripts/release-key.js` makes it:
- the private key goes in `~/.sentrixa/release.key` (600). Back it up somewhere safe, never share it, never copy it into a
  repo. Without it, installs can't trust new releases; if it leaks, anyone can sign one.
- the public key goes in `release-key.pem` here (committed).

It refuses to replace an existing key. A new key must be trusted where the old one was, or every release is refused:
SentriXaBackend `shared/release-key.pem` (built into the image: installed apps check with it; a new image, and installs on an
older image still trust only the old key) and linexa-infra `products/sentrixa-get.yml`, `site.pull.key` (get.sentrixa.fr's
server). `scripts/publish.sh` refuses to push when `release-key.pem` differs from SentriXaBackend's copy.

## Each release

```bash
cd /root/linexa/SentriXa-nightwatch-get
git commit …                                   # changes to src/: the release is what is committed
scripts/release.sh 0.4.2 --notes "What changed, for clients" [--notes "…"] [--security]
scripts/publish.sh                             # checks, then pushes main; get.sentrixa.fr publishes it within 5 minutes
curl -fsS https://get.sentrixa.fr/VERSION      # after 5 minutes: the new version
```

`scripts/release.sh X.Y.Z` stops at the first check that fails, and changes nothing then:
1. a clean git tree, a version newer than `VERSION`, no tag `vX.Y.Z` yet, the signing key;
2. the image `ghcr.io/linexa-eu/nightwatch:X.Y.Z` exists (`docker manifest inspect`): release the dashboard first;
3. it copies `src/install.sh`, `src/nightwatch`, `src/docker-compose.yml` to the root, the image and get address filled in;
4. it writes `VERSION` and `SHA256SUMS`, and signs `releases.json` (`scripts/releases.js sign`): this version and its notes
   first, then the versions published before (kept from the current `releases.json`, which must verify), and each file's
   sha256;
5. it commits those six files as "Release X.Y.Z" (your name, `noreply@sentrixa.fr`) and tags `vX.Y.Z`. Locally.

The notes are what clients read: in the banner, in Settings and in the e-mail. `--security` makes the banner red and the e-mail
say "a security fix".

`scripts/publish.sh` makes the server's checks first, on what is committed (not the working tree), and pushes nothing if one
fails: `releases.json` signed by `release-key.pem`, for nightwatch, every file it lists as signed; that key the one installed
apps trust; the real image and get address; not older than `origin/main`; every new commit by `noreply@sentrixa.fr` (the repo
is public). Then it pushes `main`. The tags stay local.

Installs see the new version within a day (a banner, one e-mail), then run `sudo nightwatch update`.

## How get.sentrixa.fr gets a release

This repo is the clone of the public GitHub repo `LineXa-EU/get.sentrixa.fr`. get.sentrixa.fr's server pulls it every 5
minutes (linexa-infra, `products/sentrixa-get.yml`, `site.pull`; the timer `linexa-pull-get.sentrixa.fr`, the script
`roles/site_pull/files/linexa-signed-pull`) and publishes it only if:
1. `releases.json` is signed by the key pinned on the server (`/etc/linexa-infra/pull/get.sentrixa.fr.pem`), never the repo's;
2. every file it lists is there with that sha256;
3. it is for nightwatch, and not older than the release live now (not even a signed old one).

Otherwise nothing changes. It publishes only the files `releases.json` lists, and `releases.json` last, into
`/var/www/get.sentrixa.fr`; `src/`, `scripts/`, `docs/`, this README are never served, and nginx serves only the six names
(`site.files`). A release that adds a file name must add it to `site.files` in linexa-infra first, or it answers 404.

Nobody needs access to the server to publish, and pushing to the repo is not enough: a release needs the signing key.

On the server: `journalctl -u linexa-pull-get.sentrixa.fr` (silent when nothing is new; "published 0.4.2 (was 0.4.1)" or
"refused, nothing published: …"). The checkout is `/var/lib/linexa-pull-get.sentrixa.fr/repo`.

## Rehearse it on this machine

```bash
scripts/rehearse.sh
```

It runs the whole flow on what is committed here, in a temp folder, and removes everything after: a local registry
(127.0.0.1:5000) with a tiny image, a `file://` bare repo as origin, a throwaway signing key (the real one is not used), and
linexa-infra's `linexa-signed-pull` publishing into a temp "live" folder. It checks: the release live now verifies with the
real key; a release without its image is refused; 0.4.2 then 0.4.3 go live, the second keeping the first in its list, and
SentriXaBackend's own check (`server/src/releases.js`) accepts them; a tampered file or a forged `releases.json` is refused by
`publish.sh` and by the server; an older signed release is refused.

By hand, the same settings: `NIGHTWATCH_REGISTRY=localhost:5000/nightwatch NIGHTWATCH_GET_URL=http://172.17.0.1:8099` for
both scripts, `SENTRIXA_KEY` for another private key, `NIGHTWATCH_APP_KEY` for the key installed apps trust. Do it in a clone,
not here: `release.sh` commits.

## Dev installs

A dev install (`setup --channel dev`, e.g. https://nightwatch.linexa.dev) follows the image tag `dev`, pushed by the dashboard
project. `sudo nightwatch-<x> update` there takes the newest dev build, and also `nightwatch` and `docker-compose.yml` from
the newest **signed release**, each checked against the sha256 that release gives (asked of the running NightWatch, which has
our public key), exactly as on a prod install. Never files of a dev build: a dev build is not signed, and files that are not
signed by us never run as root on a server. So a change to `src/` reaches dev installs with the next release, and the dev
update only needs the dashboard's dev build for the app itself. A file that does not match stops the update before anything
changes; if the new build does not start, the files go back with it.

`scripts/test-update.sh` tests this (and the prod update) without Docker: a stub `docker` plays the running NightWatch.

The commands released up to 0.4.1 replace only the image on a dev install, so a dev install still on such a command needs
the newer one once, by hand, after it is published. The same check, in the dev install's folder:

```bash
P=$(basename "$PWD" | tr 'A-Z' 'a-z' | tr -c 'a-z0-9_\n-' '-')
WANT=$(sudo docker compose -p "$P" exec -T nightwatch node server/src/releases.js sha256 nightwatch)
curl -fsSL https://get.sentrixa.fr/nightwatch -o /tmp/nightwatch.new
[ -n "$WANT" ] && [ "$(sha256sum /tmp/nightwatch.new | cut -d' ' -f1)" = "$WANT" ] \
  && sudo install -m 755 /tmp/nightwatch.new ./nightwatch && echo updated || echo "does not match: not installed"
```
