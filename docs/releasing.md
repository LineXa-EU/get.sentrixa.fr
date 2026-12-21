# Releasing NightWatch (us)

Two projects, two releases, each on its own, with its own number:

| What changed | Where | How |
|---|---|---|
| The app (dashboard, scans) | `/root/linexa/SentriXaBackend` | its image, `ghcr.io/linexa-eu/nightwatch:X.Y.Z`: nothing to do here |
| `install.sh`, `nightwatch`, `docker-compose.yml` | this repo | commit, then `scripts/release.sh publish`: nothing to do there |

An install and `nightwatch update` take the app's newest version from ghcr.io, and this command with its compose file from
get.sentrixa.fr. `VERSION` here is the number of these files, not the app's: `publish` counts it up by itself.

Why not a plain `git push`: these files run as root on clients' servers, so get.sentrixa.fr and every install take only what
our key signed. `publish` is that push, with the signature. After a plain push the site keeps the files it had.

## Once: the signing key

`scripts/release.sh key`: the private key in `~/.sentrixa/release.key` (600; back it up, never share it, never put it in
a repo), the public key in `release-key.pem` (committed). Who trusts it: every install, through the key `release.sh` writes
into each signed `nightwatch` (it checks `releases.json` on the server itself, with OpenSSL), and get.sentrixa.fr's server
(linexa-infra `products/sentrixa-get.yml`, `site.pull.key`). The app holds no key.

A new key is not supported by the scripts yet: installs trust the key of the command they run, so the first release carrying
a new key must be signed with the old one (and linexa-infra changed at the same time).

## This repo: try it, then publish

```bash
cd /root/linexa/SentriXa-nightwatch-get
git commit …                                             # your edits to install.sh, nightwatch, docker-compose.yml
```

**1. Local (WSL).** What is committed, signed with a test key kept on this machine, served on this machine only, installed as
an owner would. The same steps are in install.md, "Try it on your own machine first".

Before a release, the same install can run on a Linux machine of yours (here: WSL Ubuntu), from this repo, with nothing sent
anywhere: `scripts/release.sh try` releases what is committed with a test key (kept on this machine, in ~/.sentrixa/try: not the real key), puts the dashboard image in a registry on
this machine, and serves the files at `http://127.0.0.1:8099` in place of get.sentrixa.fr. Needs Docker, git, node, python3
and curl. Run everything as root (or with sudo), in this repo:

```bash
cd /root/linexa/SentriXa-nightwatch-get
```

**To see a new dashboard**, once a test install is there: one line, no release. It builds the dashboard's image from its
folder as it is now and restarts the test install on it; data, login and password stay. Run it after each change, then
reload the page (Ctrl+F5):

```bash
cd /root/linexa/SentriXa-nightwatch-get && scripts/release.sh try dashboard
```

The folders the test install reads (it restarts after a change; your files are never touched), then **Scan now** in the
dashboard:

```bash
sudo nightwatch-local folders                  # the list
sudo nightwatch-local folders add /folder      # add one (or -a)
sudo nightwatch-local folders remove /folder   # take one off the list (or -rm)
```

A change here (the command, install.sh, the compose file), or to test an update: a local release, then the update, no
reinstall either (also after a `try stop`: the test key and the version count are kept on this machine):

```bash
scripts/release.sh try next && sudo nightwatch-local update
```

"Not signed by our release key" at that update: the test install is from before the kept test key (an older local try).
Once, remove it and install again: `sudo nightwatch-local remove`, then steps a and the next one. After that, the line above.

**Starting fresh** (an old local try or test install from before, another dashboard): remove both, then start again
from step a.

```bash
sudo nightwatch-local remove                   # the old test install, if any: asks y/N
cd /root/linexa/SentriXa-nightwatch-get
scripts/release.sh try stop                    # the old local release, if any
```

**a. A local release**, served in the background. The dashboard in it is built from its folder, `/root/linexa/SentriXaBackend`,
as it is now (uncommitted changes included); it shows that commit in its version (e.g. `0.4.2-55d3bee`):

```bash
scripts/release.sh try
```

Another folder: `--app DIR`; a given image instead: `--image IMAGE`. "Already prepared and served"? A local try is running:
`scripts/release.sh try stop` first, or go on with it (step e).

**b. Install it, as an owner would**: the one command, into its own folder, so its command is `nightwatch-local`:

```bash
curl -fsSL http://127.0.0.1:8099/install.sh | sudo NIGHTWATCH_DIR=/opt/nightwatch-local sh
```

"Installed here already"? A test install is there: update it (step e), or remove it to start over
(`sudo nightwatch-local remove`).

**c. Sign in.** Open the address in the box it shows, with its login (`admin`) and password: the dashboard opens its setup
(the alerts, then the first scan).

**d. The commands:**

```bash
sudo nightwatch-local status       # every install on this machine, as a table
sudo nightwatch-local password     # a new password: the old one stops working
sudo nightwatch-local stop
sudo nightwatch-local start
sudo nightwatch-local help
```

**e. An update, or a new dashboard.** After a change to the dashboard (in its folder) or here (committed), one more local release, with the dashboard
built again, then update to it (no reinstall, also after a `try stop`):

```bash
scripts/release.sh try next
sudo nightwatch-local update
```

Only the dashboard changed, and no update to test: no release needed, it is built and run on the test install directly:

```bash
scripts/release.sh try dashboard
```

**f. The end:**

```bash
sudo nightwatch-local remove       # asks y/N; keeps a backup in /var/backups/nightwatch
scripts/release.sh try stop        # the local server, the registry and its images
```

Your real release key is not used, and nothing is pushed.

A local try that is already running, started with another dashboard: `scripts/release.sh try next --app
/root/linexa/SentriXaBackend` switches it to the dashboard built from its folder (`--image IMAGE`: to a given image).

**2. Publish.** One command, in place of `git push`:

```bash
cd /root/linexa/SentriXa-nightwatch-get && scripts/release.sh publish
```

It pushes nothing if a check fails:

- everything is committed, on `main`, on top of `origin/main`, every new commit by `noreply@sentrixa.fr` (the repo is public);
- the served files changed since they were signed: it signs them (the next number in `VERSION`, `SHA256SUMS`,
  `releases.json`; a commit "Release X.Y.Z"). Only docs or scripts changed: nothing to sign, just pushed;
- the app's newest version on ghcr.io works with them: it has the password command (`account.js`, SentriXaBackend c5bd1c0
  on). **0.4.1 does not have it: the app's next version has to be out before the first publish.** Once only;
- the server's own checks: signed by `release-key.pem`, every file as signed, not older than what is published.

Within 5 minutes get.sentrixa.fr has it: `curl -fsS https://get.sentrixa.fr/VERSION`. Not after 10: on its server,
`journalctl -u linexa-pull-get.sentrixa.fr` says why. Installs get it at their next `sudo nightwatch update` (the dev ones
too). They are not told about it: the dashboard announces new versions of the app only.

Published by mistake: fix it, commit, publish again (installs never go back to older files). Only signed, not pushed yet
(`scripts/release.sh sign`, or a push that failed): run `publish` again, or undo it with `git reset --hard HEAD~1`.

`NIGHTWATCH_REGISTRY` and `NIGHTWATCH_GET_URL` replace the image and the get address (`try` uses them),
`SENTRIXA_KEY` the private key.

## How get.sentrixa.fr gets a release

This repo is the clone of the public GitHub repo `LineXa-EU/get.sentrixa.fr`. get.sentrixa.fr's server pulls it every 5
minutes (linexa-infra: `site.pull`, the timer `linexa-pull-get.sentrixa.fr`, the script `roles/site_pull/files/linexa-signed-pull`)
and publishes it only if `releases.json` is signed by the key pinned on the server, every file it lists matches, and it is
not older than the live one (it compares `latest`, the app's newest version when it was signed; `release` is the number of
these files). It publishes only the files `releases.json` lists, into `/var/www/get.sentrixa.fr`;
`scripts/`, `docs/` and the README are never served. Edits committed or pushed after a release are not served either: they don't match the signed `releases.json`, so the server keeps the last release until the next one. A new file name must be added to `site.files` in linexa-infra first.

On the server: `journalctl -u linexa-pull-get.sentrixa.fr` ("published 0.4.2 (was 0.4.1)": the app's versions, or "refused, nothing published: …").

## Commands up to 0.4.1, on an image from SentriXaBackend 7d9283e on

Those commands asked the app to check `releases.json`; newer images no longer can, so `nightwatch update` stops at "could not
read the newest release". Today: the dev install. A prod install on the 0.4.1 image updates fine. On such an install, once
newer files are published, put the new command in place once, checked with our public key, in the install's folder:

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
