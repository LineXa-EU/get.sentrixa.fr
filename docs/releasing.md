# Releasing NightWatch (us)

A release is two projects, one right after the other:
1. **The image**: the dashboard project, `/root/linexa/SentriXaBackend`, builds and pushes `ghcr.io/linexa-eu/nightwatch:X.Y.Z`.
   That tag is the announcement: once a day every install reads its image's X.Y.Z tags (a banner, one e-mail).
2. **What installs download**, from this repo: `install.sh`, `nightwatch`, `docker-compose.yml`, `VERSION`, `SHA256SUMS` and
   `releases.json` (signed), through get.sentrixa.fr. Until it is published, `nightwatch update` says the installed version is
   the newest: publish it right after the image.

The image must have the password command the `nightwatch` command uses (`/app/server/src/account.js`, SentriXaBackend c5bd1c0 on):
`release.sh` refuses one without it.

## Once: the signing key

`scripts/release.sh key`: the private key in `~/.sentrixa/release.key` (600; back it up, never share it, never put it in
a repo), the public key in `release-key.pem` (committed). Who trusts it: every install, through the key `release.sh` writes
into each released `nightwatch` (it checks `releases.json` on the server itself, with OpenSSL), and get.sentrixa.fr's server
(linexa-infra `products/sentrixa-get.yml`, `site.pull.key`). The app holds no key.

A new key is not supported by the scripts yet: installs trust the key of the command they run, so the first release carrying
a new key must be signed with the old one (and linexa-infra changed at the same time).

## Each release: local, then dev, then prod

```bash
cd /root/linexa/SentriXa-nightwatch-get
git commit …                                             # your edits to install.sh, nightwatch, docker-compose.yml
```

**1. Local (WSL).** A release of what is committed, signed with a test key kept on this machine, served on this machine only, installed as
an owner would. The same steps are in install.md, "Try it on your own machine first".

Before a release, the same install can run on a Linux machine of yours (here: WSL Ubuntu), from this repo, with nothing sent
anywhere: `scripts/release.sh try` releases what is committed with a test key (kept on this machine, in ~/.sentrixa/try: not the real key), puts the dashboard image in a registry on
this machine, and serves the files at `http://127.0.0.1:8099` in place of get.sentrixa.fr. Needs Docker, git, node, python3
and curl. Run everything as root (or with sudo), in this repo:

```bash
cd /root/linexa/SentriXa-nightwatch-get
```

**Working on the dashboard: live.** Once a test install is there, one line, and it runs the dashboard's folder itself:
save a server file and it restarts in a second; save a screen and reload the page (Ctrl+F5). No build, no release, no
update; data, login and password stay. Releases are for dev and prod.

```bash
cd /root/linexa/SentriXa-nightwatch-get && scripts/release.sh try live
```

To check it works:

1. Open http://127.0.0.1:8095 and sign in with the test login (forgotten: `sudo nightwatch-local password`).
2. Change a screen in `/root/linexa/SentriXaBackend/web/src` (a title, say) and save.
3. About 2 seconds later, reload the page with Ctrl+F5: the change is there.
4. A server change (`server/src`): save, it restarts in about a second, then reload the page.

A change not shown? The screens' build log ends with "built in …"; an error there: fix it in the file and save again:

```bash
tail -5 /opt/nightwatch-local/.live-web.log
```

The log not moving: the watcher is not running (after a restart of the machine, say): `scripts/release.sh try live`
again. The install really runs the folder: three folders under `/root/linexa/SentriXaBackend` here:

```bash
docker inspect --format '{{range .Mounts}}{{println .Source}}{{end}}' nightwatch-local-nightwatch-1
```

Off (back to the image the install runs): `scripts/release.sh try live stop`. Still on after a restart of the machine or
of NightWatch, except the screens' watcher: `try live` again starts it. A new npm package in the dashboard: `try
dashboard` (builds its image and runs it); a new migration: `sudo nightwatch-local start` (it runs them at start).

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

**2. Dev.** The dev install runs the dashboard's dev builds (`sudo nightwatch-dev update`). A change to the command reaches it with
the next release (its update takes the command and compose file of the newest signed release). Where dev could get release
candidates before prod: not decided yet.

**3. Prod: the real release.** Not `try`: this one is signed with the real key (`~/.sentrixa/release.key`), in this repo,
and goes out to every install. Steps, in this order, e.g. 0.4.2:

1. **The dashboard first.** The dashboard project (SentriXaBackend) publishes `ghcr.io/linexa-eu/nightwatch:0.4.2`, from a
   commit that has what the command needs (the password command: c5bd1c0 on; the login without e-mail: 031f241 on; the shown password is the password: 0de5b2b on). That tag is
   what tells every install a new version is out, so do steps 2 and 3 right after it: until then their update says there is
   nothing newer. Check it is there:

   ```bash
   docker manifest inspect ghcr.io/linexa-eu/nightwatch:0.4.2 >/dev/null && echo there
   ```

2. **Sign the release, locally** (nothing goes out). Your edits committed first; the notes are shown to clients:

   ```bash
   cd /root/linexa/SentriXa-nightwatch-get
   scripts/release.sh new 0.4.2 --notes "What changed" [--notes "…"] [--security]
   ```

   Then look at it before it goes out: `git show --stat HEAD` (the commit "Release 0.4.2": `install.sh`, `nightwatch`,
   `docker-compose.yml`, `VERSION`, `SHA256SUMS`, `releases.json`).

3. **Publish**: the server's checks, then a push of `main` to the public GitHub repo (with every commit not pushed yet, all
   by `noreply@sentrixa.fr`):

   ```bash
   scripts/release.sh publish
   ```

4. **Check it is live**, within 5 minutes:

   ```bash
   curl -fsS https://get.sentrixa.fr/VERSION                # 0.4.2
   ```

   Not there after 10 minutes: on get.sentrixa.fr's server, `journalctl -u linexa-pull-get.sentrixa.fr` says why.

5. **The installs.** Within a day each one shows a banner and sends one e-mail; owners run `sudo nightwatch update`. An
   install whose command is from 0.4.1 or before, and runs a dashboard from SentriXaBackend 7d9283e on (today: the dev install
   on the VPS), cannot update its command by itself: once, the command in "Commands up to 0.4.1" below, then
   `sudo nightwatch-dev update`.

Something wrong before step 3: nothing is out. Undo step 2 with `git tag -d v0.4.2 && git reset --hard HEAD~1`, fix, commit,
and run it again. After step 3 a release cannot be taken back: the next version fixes it (installs never go back to an older
one by themselves).

`release.sh new X.Y.Z` stops at the first check that fails, and changes nothing then: a clean tree, a version newer than
`VERSION`, no tag `vX.Y.Z`, the signing key, the image `ghcr.io/linexa-eu/nightwatch:X.Y.Z` with the password command in it (`account.js`).
Then it writes `release-key.pem` into `nightwatch` (and another image or get address, if set), writes
`VERSION` and `SHA256SUMS`, signs `releases.json` (this version and its notes, the versions before it, each file's sha256),
commits "Release X.Y.Z" (your name, `noreply@sentrixa.fr`) and tags `vX.Y.Z`, locally.

`release.sh publish` makes the server's checks on what is committed, and pushes nothing if one fails: signed by `release-key.pem`,
every file as signed, the released `nightwatch` carrying that key, the real image and get address, not older than
`origin/main`, every new commit by `noreply@sentrixa.fr`. Then it pushes `main` (the tags stay local).

`NIGHTWATCH_REGISTRY` and `NIGHTWATCH_GET_URL` replace the image and the get address (`try` uses them),
`SENTRIXA_KEY` the private key.

## How get.sentrixa.fr gets a release

This repo is the clone of the public GitHub repo `LineXa-EU/get.sentrixa.fr`. get.sentrixa.fr's server pulls it every 5
minutes (linexa-infra: `site.pull`, the timer `linexa-pull-get.sentrixa.fr`, the script `roles/site_pull/files/linexa-signed-pull`)
and publishes it only if `releases.json` is signed by the key pinned on the server, every file it lists matches, and it is
not older than the live release. It publishes only the files `releases.json` lists, into `/var/www/get.sentrixa.fr`;
`scripts/`, `docs/` and the README are never served. Edits committed or pushed after a release are not served either: they don't match the signed `releases.json`, so the server keeps the last release until the next one. A new file name must be added to `site.files` in linexa-infra first.

On the server: `journalctl -u linexa-pull-get.sentrixa.fr` ("published 0.4.2 (was 0.4.1)", or "refused, nothing published: …").

## Commands up to 0.4.1, on an image from SentriXaBackend 7d9283e on

Those commands asked the app to check `releases.json`; newer images no longer can, so `nightwatch update` stops at "could not
read the newest release". Today: the dev install. A prod install on the 0.4.1 image updates fine. On such an install, once a
release after 0.4.1 is published, put the new command in place once, checked with our public key, in the install's folder:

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
