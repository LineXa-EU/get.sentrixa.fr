# Releasing NightWatch (us)

Two projects, two releases, each on its own, with its own number:

| What changed | Where | How |
|---|---|---|
| The app (dashboard, scans) | `/root/linexa/SentriXaBackend` | its image, `ghcr.io/linexa-eu/nightwatch:X.Y.Z`: nothing to do here |
| `install.sh`, `nightwatch`, `docker-compose.yml` | this repo | commit, then `scripts/release.sh publish`: nothing to do there |

An install and `nwatch update` (`nightwatch`, the same command) take the app's newest version from ghcr.io, and this command with its compose file from
get.sentrixa.fr. `VERSION` here is the number of these files, not the app's: `publish` counts it up by itself. It is also
on the second line of `install.sh` and `nightwatch`; on a server, `nwatch version` gives both numbers. What is live:
`curl -fsSL https://get.sentrixa.fr/install.sh | sed -n 2p`.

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

After editing `install.sh`, `nightwatch` or `docker-compose.yml`: try, commit, publish.

**1. Try it.** The same steps are in install.md.
On this machine only (WSL Ubuntu, or any Linux with Docker, git, node, python3, curl), nothing sent anywhere. The script finds
the app's newest version on ghcr.io by itself, as a real install does; only the files and their (test) signature are local.

1. Prepare: the files as they are here (committed or not), signed with a test key, served at `http://127.0.0.1:8099` in place of get.sentrixa.fr:

   ```bash
   cd /root/linexa/SentriXa-nightwatch-get && scripts/release.sh try
   ```

2. Install it as an owner would; it ends with the address, the login and the password:

   ```bash
   curl -fsSL http://127.0.0.1:8099/install.sh | sudo NIGHTWATCH_DIR=/opt/nightwatch-test sh
   ```

3. Add your folder, `sudo nwatch-test add folder /root/linexa`, then use it: open the address, sign in, scan; `sudo nwatch-test status`, `folders`, `password`, `backup`, `stop`, `start`,
   `help`.

4. An update: change something, then:

   ```bash
   scripts/release.sh try && sudo nwatch-test update
   ```

5. The end (the first asks y/n):

   ```bash
   sudo nwatch-test remove
   ```
   ```bash
   scripts/release.sh try stop
   ```

The test key and its count stay in `~/.sentrixa/try`, so a test install takes the next try. The real key is not used.

**2. Commit, then publish.** One command, in place of `git push`:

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

`NIGHTWATCH_REGISTRY` and `NIGHTWATCH_GET_URL` replace the image and the get address (`try` uses the second),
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
