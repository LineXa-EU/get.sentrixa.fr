# NightWatch, self-hosted

Everything runs on a machine of yours: the dashboard, its database and every report. Nothing is sent to us.
NightWatch itself asks only public sources (OSV, endoflife.date, npm, PyPI) about package names and versions.

Needs: Linux with Docker and its compose plugin, OpenSSL 3 and python3 (Ubuntu 22.04, Debian 12). 1 CPU and 1 GB of memory.

## Install: one command

```bash
curl -fsSL https://get.sentrixa.fr/install.sh | sudo sh
```

It asks nothing. It downloads `docker-compose.yml` and `nightwatch` into `/opt/nightwatch` (checked against `SHA256SUMS`),
makes the command `nightwatch`, writes `.env` (mode 600) with secrets made on this machine, shares the usual app folders
read-only (those of `/var/www`, `/srv`, `/opt`, `/home` that exist), picks the first free port from 8094, starts NightWatch,
and shows once:

```
  NightWatch dashboard: http://127.0.0.1:8094
  login: admin   password: …   (shown once: write it down)
```

That is the password: write it down, it is stored nowhere readable (the dashboard keeps only its hash). The first sign-in
opens a short setup: where the alerts go, then the first scan. No e-mail is needed to sign in.

Logins and passwords are not managed in the dashboard. A new password (forgotten, or to change it), on the server:
`sudo nightwatch password` shows a new one, once; the old one stops working and its sessions end. The login stays. Another
login than `admin`: `--login` at install (below).

Other settings, as setup's options: `curl … | sudo sh -s -- --apps /srv/apps --port 8097 --login ops`
(`--login`: another login than `admin`; its password is shown once and leaves `.env` at the first start).

## Its address

NightWatch listens on `127.0.0.1:PORT` only, and changes nothing else on the server: DNS, the certificate and the web server in
front of it are yours. `nightwatch address nightwatch.example.fr` only tells it its address, for the links in the e-mails, and
checks the DNS record. To open it at that address:

1. DNS: an `A` record, `nightwatch.example.fr` → this server's public IP.
2. Your web server forwards it to `http://127.0.0.1:8094`, keeping the `Host` header. nginx:

   ```nginx
   server {
     server_name nightwatch.example.fr;
     location / {
       proxy_pass http://127.0.0.1:8094;
       proxy_set_header Host $host;
       proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
       proxy_set_header X-Forwarded-Proto $scheme;
     }
   }
   ```
   then the certificate as for your other sites (e.g. `certbot --nginx -d nightwatch.example.fr`). Caddy: one line,
   `nightwatch.example.fr { reverse_proxy 127.0.0.1:8094 }`.

Before that, or with no address at all, from your computer through SSH:
`ssh -L 8094:127.0.0.1:8094 you@server`, then `http://localhost:8094`.

Keep it reachable only from your network or VPN if you can: the dashboard lists what software you run.

## Two on one server: prod and dev

Each install is named after its folder: `/opt/nightwatch` is `nightwatch`, `/opt/nightwatch-dev` is `nightwatch-dev` (its
command, containers and database). A folder ending in `-dev` follows the dev builds (the image tag `dev`, pushed by the
dashboard project) instead of the releases, from port 8096:

```bash
curl -fsSL https://get.sentrixa.fr/install.sh | sudo NIGHTWATCH_DIR=/opt/nightwatch-dev sh
```

`sudo nightwatch-dev update` takes the newest dev build, and `nightwatch` and `docker-compose.yml` from the newest signed
release (never files of a dev build, which is not signed).

## Alerts

An e-mail (and a Slack message) for each new critical or high vulnerability and each end of life, once each, to the addresses
set in the dashboard (Settings → Alerts, "Send the alerts to").
Set them in the dashboard (Settings → Alerts), or in `.env` (`SMTP_HOST`, `SMTP_USER`, `SMTP_PASS`, `MAIL_FROM`,
`SLACK_WEBHOOK`) then `nightwatch start`.

## What it reads

Only what `nightwatch folders` shares with it, read-only (`docker-compose.override.yml`): the app folders, and the system's
package records (`/var/lib/dpkg`, `/var/lib/apt/lists`), `/etc/os-release`, `/etc/hostname` and the global npm tools. Not the
rest of the disk. Programs installed without a package (nvm, by hand, snap) are not seen. It scans every folder shared.

Folders are not chosen in the dashboard. At install: those of `/var/www`, `/srv`, `/opt` and `/home` that exist. To change
them, on the server (it restarts NightWatch; your files are never touched):

```bash
sudo nightwatch folders                     # the list
sudo nightwatch folders add /srv/other      # add one (or -a)
sudo nightwatch folders remove /home        # take one off the list (or -rm)
```

`sudo nightwatch folders /var/www /srv/other` replaces the whole list.

## New versions

Once a day NightWatch reads the version tags of its image on ghcr.io (anonymously; it sends nothing): a newer one shows a
banner and sends one e-mail to the alert addresses. To update, `sudo nightwatch update`: it reads `https://get.sentrixa.fr/releases.json`
and checks it on this server (signed by our release key, which the command carries; not older than the version running),
refreshes `docker-compose.yml` and `nightwatch` (each checked against the signed release), saves the database, and starts the
new version. If it doesn't start, it goes back by itself to the previous version and data.

## Every day

| | |
|---|---|
| `nightwatch status` | every NightWatch on this server (prod, dev): running or down, version, port, address, folder |
| `nightwatch password` | a new password for the first account, shown once; the old one stops working |
| `nightwatch logs` | its log |
| `nightwatch backup` | the database into `./backups` (the last 14 are kept). Back up `.env` too: without it the agents' tokens can't be read |
| `nightwatch restore FILE` | put a backup back |
| `nightwatch update [VERSION]` | backup, new version, health check. If the new version does not start: back to the previous one, with the data as it was |
| `nightwatch stop` | stop (the data stays) |
| `nightwatch down [WHICH]` | take one install down: asks which (prod, dev…), its data stays; `start` brings it back |
| `nightwatch remove [WHICH]` | remove one for good: asks which (when there are several), then yes or no. A backup is kept first in `/var/backups/nightwatch` |

## Try it on your own machine first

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

A change here (the command, install.sh, the compose file), or to test an update: a local release, then the update, no
reinstall either (also after a `try stop`: the test key and the version count are kept on this machine):

```bash
scripts/release.sh try next && sudo nightwatch-local update
```

"Not signed by our release key" at that update: the test install is from before the kept test key (an older local try).
Once, remove it and install again: `sudo nightwatch-local remove`, then steps 1 and the next one. After that, the line above.

**Starting fresh** (an old local try or test install from before, another dashboard): remove both, then start again
from step 1.

```bash
sudo nightwatch-local remove                   # the old test install, if any: asks y/N
cd /root/linexa/SentriXa-nightwatch-get
scripts/release.sh try stop                    # the old local release, if any
```

**1. A local release**, served in the background. The dashboard in it is built from its folder, `/root/linexa/SentriXaBackend`,
as it is now (uncommitted changes included); it shows that commit in its version (e.g. `0.4.2-55d3bee`):

```bash
scripts/release.sh try
```

Another folder: `--app DIR`; a given image instead: `--image IMAGE`. "Already prepared and served"? A local try is running:
`scripts/release.sh try stop` first, or go on with it (step 5).

**2. Install it, as an owner would**: the one command, into its own folder, so its command is `nightwatch-local`:

```bash
curl -fsSL http://127.0.0.1:8099/install.sh | sudo NIGHTWATCH_DIR=/opt/nightwatch-local sh
```

"Installed here already"? A test install is there: update it (step 5), or remove it to start over
(`sudo nightwatch-local remove`).

**3. Sign in.** Open the address in the box it shows, with its login (`admin`) and password: the dashboard opens its setup
(the alerts, then the first scan).

**4. The commands:**

```bash
sudo nightwatch-local status       # every install on this machine, as a table
sudo nightwatch-local password     # a new password: the old one stops working
sudo nightwatch-local stop
sudo nightwatch-local start
sudo nightwatch-local help
```

**5. An update, or a new dashboard.** After a change to the dashboard (in its folder) or here (committed), one more local release, with the dashboard
built again, then update to it (no reinstall, also after a `try stop`):

```bash
scripts/release.sh try next
sudo nightwatch-local update
```

Only the dashboard changed, and no update to test: no release needed, it is built and run on the test install directly:

```bash
scripts/release.sh try dashboard
```

**6. The end:**

```bash
sudo nightwatch-local remove       # asks y/N; keeps a backup in /var/backups/nightwatch
scripts/release.sh try stop        # the local server, the registry and its images
```

Your real release key is not used, and nothing is pushed.
