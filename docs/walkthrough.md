# Walkthrough: rehearse, be a client, release, update

Run every command in the Ubuntu (WSL) terminal, as root. Two projects take part:

| Project | Its part |
| --- | --- |
| `/root/linexa/SentriXaBackend` (the dashboard) | builds and pushes the image `ghcr.io/linexa-eu/nightwatch:X.Y.Z` (and `dev`) |
| `/root/linexa/SentriXa-nightwatch-get` (this repo) | the files installs download, signed, published through get.sentrixa.fr |

What get.sentrixa.fr serves (the root of this repo, written by `scripts/release.sh`):

| File | Used by |
| --- | --- |
| `install.sh` | the first install (`curl … \| sudo sh`): downloads the next three files, checks them, starts nothing |
| `docker-compose.yml`, `nightwatch`, `VERSION` | the install's folder (`/opt/nightwatch`) |
| `SHA256SUMS` | `install.sh`, to check what it downloaded |
| `releases.json` (signed) | `nightwatch update`, which checks it on the server with the key the command carries |

The app itself only announces: once a day it reads its image's X.Y.Z tags on ghcr.io (a banner, one e-mail).

## Step 1. Rehearse (as us, nothing leaves this machine)

```bash
cd /root/linexa/SentriXa-nightwatch-get && scripts/rehearse.sh
```

It ends with "Rehearsal passed." (docs/releasing.md, "Rehearse it on this machine", says what it checks). Run it after any
change to `scripts/`, and before the first real release after a change to the pull script in linexa-infra.

## Step 1b. Install what is committed, on this machine, before releasing it

```bash
cd /root/linexa/SentriXa-nightwatch-get && scripts/try-local.sh       # prints the next commands
curl -fsSL http://127.0.0.1:8099/install.sh | sudo NIGHTWATCH_DIR=/opt/nightwatch-local sh
sudo nightwatch-local setup --apps /root/linexa --email you@example.fr --port 8197
sudo nightwatch-local start                                            # http://localhost:8197
sudo nightwatch-local status; sudo nightwatch-local down; sudo nightwatch-local start
scripts/try-local.sh next && sudo nightwatch-local update              # an update, to the next local release
sudo nightwatch-local remove && scripts/try-local.sh stop              # the end
```

It releases what is committed here, in a clone, signed with a throwaway key (the real one is not used), with the app's
newest dev build (`--image` for another) in a local registry, and serves it at `http://127.0.0.1:8099` in place of
get.sentrixa.fr. Nothing leaves this machine.

## Step 2. Be a client (on a test server, or a WSL folder)

```bash
curl -fsSL https://get.sentrixa.fr/install.sh | sudo NIGHTWATCH_DIR=/opt/nightwatch-demo sh
sudo nightwatch-demo setup --apps /var/www --email you@example.fr --port 8194     # prints the password once
sudo nightwatch-demo start
```

- **install.sh** downloads `docker-compose.yml`, `nightwatch` and `VERSION`, checks them against `SHA256SUMS`, makes the
  command (`nightwatch-demo`: the folder is named `nightwatch-demo`), and starts nothing.
- **setup** makes the secrets on this machine, pins the version, and shares the app folders and the system's package records
  with NightWatch, read-only.
- **start** downloads the public image from ghcr.io (no login) and waits until NightWatch answers.

Open http://localhost:8194 and sign in; a three-step wizard (your apps, alerts, first scan) does the rest.
**Settings → Version** says which version runs and whether it is the newest. `sudo nightwatch-demo status` lists every
NightWatch on the server.

## Step 3. Release a new version (as us)

1. The image: release the dashboard in SentriXaBackend (its own docs), so that `ghcr.io/linexa-eu/nightwatch:X.Y.Z` exists.
   That tag announces it to every install within a day, so do step 2 right after.
2. Here, with the changes to `src/` committed:

```bash
cd /root/linexa/SentriXa-nightwatch-get
scripts/release.sh 0.4.2 --notes "What changed, in a client's words"      # add --security for a security fix
scripts/publish.sh                                                       # needs your OK to push: it is public
```

3. After 5 minutes: `curl -fsS https://get.sentrixa.fr/VERSION` prints the new version. If not: on the server,
   `journalctl -u linexa-pull-get.sentrixa.fr` says why it refused.

## Step 4. The client is told, then updates

NightWatch reads its image's version tags once a day. A newer one: a banner on every page, the version in Settings, and one
e-mail per account (with a mail server set).

```bash
sudo nightwatch-demo update
```

1. It downloads `releases.json` and checks it on the server: signed by the key the command carries, for NightWatch, not older
   than the version running. Anything else: "not signed by our release key: nothing changed".
2. It downloads `docker-compose.yml` and `nightwatch` when they changed, each checked against the sha256 in the signed
   release. A file that does not match stops everything: "does not match the signed release: nothing changed".
3. It saves the database to `backups/`, pulls the new image and restarts on it.
4. If the new version does not start, it goes back to the previous one and the saved data by itself.

## Step 5. Clean up

```bash
sudo nightwatch-demo remove      # asks its name to confirm; keeps a backup in /var/backups/nightwatch
```

Or keep its data and only stop it: `sudo nightwatch-demo down` (`start` brings it back).

## Prod and dev on our server

On 91.134.135.97, two installs side by side, each with its own folder, command, port and address. The sites in front
(certificate, https, forwarding to the port) are linexa-infra's (`products/nightwatch.yml`).

| | Prod: https://nightwatch.linexa.cloud | Dev: https://nightwatch.linexa.dev |
| --- | --- | --- |
| Runs | the releases (this repo) | the dev builds: the image tag `dev` (SentriXaBackend) |
| Update | `sudo nightwatch update`: the release's image, command and compose file, all checked | `sudo nightwatch-<x> update`: the newest dev build, and the newest release's command and compose file, checked |

`sudo nightwatch status` (in the releases after 0.4.1) lists both, with their folders and commands. A change to the app goes
to dev first (a dev build, then the dev update), then into a release. A change to the command (`src/`) reaches both with the
next release. A dev install still on a command from 0.4.1 or before needs the newer one once by hand: docs/releasing.md,
"Dev installs". If `nightwatch` is "command not found" there, the command has another name: `ls -l /usr/local/bin/nightwatch*`,
or run it by its path (`sudo /path/to/the/folder/nightwatch status`).

## If something goes wrong

| What you see | Why, and what to do |
| --- | --- |
| `release.sh`: "commit your changes first" | the release is what is committed: `git status`, commit, run it again |
| `release.sh`: "no image ghcr.io/linexa-eu/nightwatch:X.Y.Z" | the dashboard's release did not push it (yet), or a typo in the version |
| `release.sh`: "the releases published before can't be read" | `releases.json` is not signed by `release-key.pem` (a new key?): docs/releasing.md, "Once: the signing key" |
| `publish.sh`: "the released nightwatch carries another key" | the root `nightwatch` was not written by `release.sh` (or `release-key.pem` changed since): make the release again |
| `nightwatch update`: "could not read the newest release" | a command from 0.4.1 or before on an image from SentriXaBackend 7d9283e on: docs/releasing.md, "Commands up to 0.4.1" |
| `nightwatch update`: "needs OpenSSL 3 and python3" | install them (`apt install openssl python3`): the update checks the signature on the server |
| the banner says X.Y.Z is out, `update` says "already on the newest" | the image is pushed but the release is not published yet: `scripts/release.sh`, `scripts/publish.sh` |
| `publish.sh`: "commits not by noreply@sentrixa.fr" | a commit carries a personal e-mail: amend it (`git commit --amend --reset-author`, with `user.email` set to noreply@sentrixa.fr in this repo) |
| `curl …/VERSION` still the old one after 5 minutes | the server refused it: `journalctl -u linexa-pull-get.sentrixa.fr` |
| `nightwatch start`: "denied" pulling the image | the package is private on ghcr.io: make it public (the package page → Package settings) |
| Settings → Version: "The last check failed" | the app could not read its image's tags on ghcr.io (the network, or the package not public) |
