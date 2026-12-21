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

At the first sign-in you choose your password (the shown one then stops working), then the folders to scan and where the
alerts go. The login stays `admin` (no e-mail is needed to sign in). The password is written nowhere.

Logins and passwords are not managed in the dashboard. To change or recover the password, on the server:
`sudo nightwatch password` gives a new one-time password, shown once (the old one stops working); at the next sign-in you
choose your own again. Another login than `admin`: `--login` at install (below).

Other settings, as setup's options: `curl … | sudo sh -s -- --apps /srv/apps --port 8097 --login ops`
(`--login`: another login than `admin`; its one-time password is shown once and leaves `.env` at the first start).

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
rest of the disk. Programs installed without a package (nvm, by hand, snap) are not seen. To change the folders:
`nightwatch folders /var/www /srv/other`; the dashboard chooses which of them to scan.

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
| `nightwatch password` | a new one-time password for the first account, shown once |
| `nightwatch logs` | its log |
| `nightwatch backup` | the database into `./backups` (the last 14 are kept). Back up `.env` too: without it the agents' tokens can't be read |
| `nightwatch restore FILE` | put a backup back |
| `nightwatch update [VERSION]` | backup, new version, health check. If the new version does not start: back to the previous one, with the data as it was |
| `nightwatch stop` | stop (the data stays) |
| `nightwatch down [WHICH]` | take one install down: asks which (prod, dev…), its data stays; `start` brings it back |
| `nightwatch remove [WHICH]` | remove one for good: asks which, then its name to confirm. A backup is kept first in `/var/backups/nightwatch` |

## Try it on your own machine first

Before a release, the same install can run on a Linux machine of yours (here: WSL Ubuntu), from this repo, with nothing sent
anywhere: `scripts/release.sh try` releases what is committed with a throwaway key, puts the dashboard image in a registry on
this machine, and serves the files at `http://127.0.0.1:8099` in place of get.sentrixa.fr. Needs Docker, git, node, python3
and curl. Run everything as root (or with sudo), in this repo:

```bash
cd /root/linexa/SentriXa-nightwatch-get
```

**1. The dashboard to try.** An image built from the dashboard project, as it is in its folder (uncommitted changes included):

```bash
docker build -t nightwatch-local:app /root/linexa/SentriXaBackend
```

**2. A local release of it**, served in the background:

```bash
scripts/release.sh try --image nightwatch-local:app
```

"Already prepared and served"? A local try is running: `scripts/release.sh try stop` first, or go on with it.

**3. Install it, as an owner would**: the one command, into its own folder, so its command is `nightwatch-local`:

```bash
curl -fsSL http://127.0.0.1:8099/install.sh | sudo NIGHTWATCH_DIR=/opt/nightwatch-local sh
```

"Installed here already"? Remove the old test install first: `sudo nightwatch-local remove`.

**4. Sign in.** Open the address in the box it shows, with its login (`admin`) and one-time password: the dashboard asks only
for a password of your own, then the folders and the alerts.

**5. The commands:**

```bash
sudo nightwatch-local status       # every install on this machine, as a table
sudo nightwatch-local password     # a new one-time password: the old one stops working
sudo nightwatch-local stop
sudo nightwatch-local start
sudo nightwatch-local help
```

**6. An update.** Commit a change here, then one more local release, and update to it:

```bash
scripts/release.sh try next
sudo nightwatch-local update
```

**7. The end:**

```bash
sudo nightwatch-local remove       # asks its name; keeps a backup in /var/backups/nightwatch
scripts/release.sh try stop        # the local server, the registry and its images
```

Each local release is the same dashboard image under a new version number, so the dashboard keeps showing the version it was
built with. Your real release key is not used, and nothing is pushed.
