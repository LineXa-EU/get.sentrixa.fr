# Releasing NightWatch (us)

A release is two projects, in this order, one right after the other:
1. **The image**: the dashboard project, `/root/linexa/SentriXaBackend`, builds and pushes `ghcr.io/linexa-eu/nightwatch:X.Y.Z`
   (its own release script; that project knows nothing of this one). Pushing that tag announces it: once a day every install
   reads its image's X.Y.Z tags, then shows a banner and sends one e-mail ("X.Y.Z is out", no notes).
2. **What installs download**: this repo signs and publishes `install.sh`, `nightwatch`, `docker-compose.yml`, `VERSION`,
   `SHA256SUMS` and `releases.json` for that version, through get.sentrixa.fr. Until it is published, `nightwatch update`
   says the installed version is the newest: publish it right after the image.

## Once: the signing key

`node scripts/release-key.js` makes it:
- the private key goes in `~/.sentrixa/release.key` (600). Back it up somewhere safe, never share it, never copy it into a
  repo. Without it, installs can't trust new releases; if it leaks, anyone can sign one.
- the public key goes in `release-key.pem` here (committed).

Who trusts it:
- every install, through its `nightwatch` command: `scripts/release.sh` writes `release-key.pem` into it (between the lines
  `# release-key begin` and `# release-key end`), and `nightwatch update` checks `releases.json` with it, on the server itself
  (OpenSSL 3 and python3; the app plays no part). `scripts/publish.sh` refuses a release whose `nightwatch` carries another key.
- get.sentrixa.fr's server: linexa-infra `products/sentrixa-get.yml`, `site.pull.key`.

It refuses to replace an existing key. A new key is not supported by the scripts yet: installs trust the key of the command
they run, so the first release carrying a new key has to be signed with the old one (and linexa-infra changed at the same
time). Plan it before it is needed.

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
3. it copies `src/install.sh`, `src/nightwatch`, `src/docker-compose.yml` to the root, the image and get address filled in,
   and `release-key.pem` written into `nightwatch`;
4. it writes `VERSION` and `SHA256SUMS`, and signs `releases.json` (`scripts/releases.js sign`): this version and its notes
   first, then the versions published before (kept from the current `releases.json`, which must verify), and each file's
   sha256;
5. it commits those six files as "Release X.Y.Z" (your name, `noreply@sentrixa.fr`) and tags `vX.Y.Z`. Locally.

The notes and `--security` are recorded in the signed `releases.json`. The app no longer shows them (its banner comes from the
image tags), so they are for the record, and for anything that reads `releases.json`.

`scripts/publish.sh` makes the server's checks first, on what is committed (not the working tree), and pushes nothing if one
fails: `releases.json` signed by `release-key.pem`, for nightwatch, every file it lists as signed; the released `nightwatch`
carrying that key; the real image and get address; not older than `origin/main`; every new commit by `noreply@sentrixa.fr`
(the repo is public). Then it pushes `main`. The tags stay local.

Installs see the new version within a day (from the image tag: a banner, one e-mail), then run `sudo nightwatch update`.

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
real key; a release without its image is refused; 0.4.2 then 0.4.3 go live, the second keeping the first in its list; the
released `nightwatch` carries the key, reads the live release itself and refuses one signed by another key; a tampered file
or a forged `releases.json` is refused by `publish.sh` and by the server; an older signed release is refused.

By hand, the same settings: `NIGHTWATCH_REGISTRY=localhost:5000/nightwatch NIGHTWATCH_GET_URL=http://172.17.0.1:8099` for
both scripts, `SENTRIXA_KEY` for another private key. Do it in a clone, not here: `release.sh` commits.

`scripts/test-update.sh` tests `nightwatch update` (prod and dev) without Docker: a stub `docker` plays the containers, and a
`releases.json` really signed with a throwaway key (written into the command under test) is served from a folder. It checks
that only releases signed by the command's key are trusted (another key, a tampered file, an older release: refused, nothing
changed), and that the app is never asked.

## Dev installs

A dev install (`setup --channel dev`, e.g. https://nightwatch.linexa.dev) follows the image tag `dev`, pushed by the dashboard
project. `sudo nightwatch-<x> update` there takes the newest dev build, and also `nightwatch` and `docker-compose.yml` from
the newest **signed release**, each checked against the sha256 that release gives (checked on the server, with the key the
command carries), exactly as on a prod install. Never files of a dev build: a dev build is not signed, and files that are not
signed by us never run as root on a server. So a change to `src/` reaches dev installs with the next release, and the dev
update only needs the dashboard's dev build for the app itself. A file that does not match stops the update before anything
changes; if the new build does not start, the files go back with it.

## Commands up to 0.4.1: one step by hand, on images from SentriXaBackend 7d9283e on

The commands released up to 0.4.1 asked the running app to check `releases.json` (`node server/src/releases.js` in the
container). The images from SentriXaBackend 7d9283e on no longer have that file, so on an install running such an image with
such a command, `nightwatch update` stops at "could not read the newest release". Today that is the dev install (it runs the
`dev` image). A prod install still on the 0.4.1 image updates fine: its image still has the check, and the update brings the
new command.

On such an install, once a release after 0.4.1 is published, put the new command in place once, checked the same way, with
our public key (this repo's `release-key.pem`). In the install's folder:

```bash
W=$(mktemp -d); G=https://get.sentrixa.fr
curl -fsSL "$G/releases.json" -o "$W/r.json" && curl -fsSL "$G/nightwatch" -o "$W/nightwatch"
cat > "$W/key.pem" <<'EOF'
-----BEGIN PUBLIC KEY-----
MCowBQYDK2VwAyEAMYiBOu8GKOV7pUPUMon2pJWl0puDbvG4sWQ6kkzcTJc=
-----END PUBLIC KEY-----
EOF
python3 -c 'import json,base64,sys; d=json.load(open(sys.argv[1])); open(sys.argv[2]+"/p","wb").write(d["payload"].encode()); open(sys.argv[2]+"/s","wb").write(base64.b64decode(d["signature"]))' "$W/r.json" "$W"
openssl pkeyutl -verify -pubin -inkey "$W/key.pem" -rawin -in "$W/p" -sigfile "$W/s" \
  && [ "$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["files"]["nightwatch"])' "$W/p")" = "$(sha256sum "$W/nightwatch" | cut -d' ' -f1)" ] \
  && sudo install -m 755 "$W/nightwatch" ./nightwatch && echo updated || echo "not signed by us or does not match: not installed"
rm -rf "$W"
```

Then `sudo ./nightwatch update` works as described above.
