# NightWatch, self-hosted

Everything runs on a machine of yours: the dashboard, its database and every report. Nothing is sent to us.
NightWatch itself asks only public sources (OSV, endoflife.date, npm, PyPI) about package names and versions.

Needs: Linux with Docker and its compose plugin. 1 CPU and 1 GB of memory are enough.

## Install

```bash
curl -fsSL https://get.sentrixa.fr/install.sh | sudo sh   # downloads docker-compose.yml and nightwatch into /opt/nightwatch, checked
sudo nightwatch setup --apps /var/www --address nightwatch.example.fr --email you@example.fr
sudo nightwatch start
```

`install.sh` starts nothing: it downloads two files, checks them against `SHA256SUMS`, and makes the command `nightwatch` (a link
in `/usr/local/bin`), which works from any folder.

`setup` writes `.env` (mode 600) with secrets made on this machine: the database passwords, the encryption key, and the first
account's password, which it prints once (change it after signing in). Without the options it asks: where the apps are, the
address, your e-mail.

## Its address

NightWatch listens on `127.0.0.1:8094` only, and changes nothing else on the server: DNS, the certificate and the web server in
front of it are yours. `--address` (or `nightwatch address nightwatch.example.fr` later) only tells it its address, for the
links in the e-mails, and checks the DNS record. To open it at that address:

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
3. Open `https://nightwatch.example.fr` and sign in: a short wizard does the rest.

Before that, or with no address at all, from your computer through SSH:
`ssh -L 8094:127.0.0.1:8094 you@server`, then `http://localhost:8094`.

Keep it reachable only from your network or VPN if you can: the dashboard lists what software you run.

## Two on one server: prod and dev

Each install's command is `nightwatch`, except in a folder named `nightwatch-<x>` (`/opt/nightwatch-dev`: `nightwatch-dev`), or
when `nightwatch` is another install's already (then `nightwatch-<folder>`). Its containers and database are named after its
folder. So a second one can run next to the first, each on its own port and address:

```bash
curl -fsSL https://get.sentrixa.fr/install.sh | sudo NIGHTWATCH_DIR=/opt/nightwatch-dev sh
sudo nightwatch-dev setup --apps /var/www --address nightwatch.example.dev --email you@example.fr --channel dev
sudo nightwatch-dev start
```

`--channel dev` makes it follow the dev builds (the image tag `dev`, pushed by the dashboard project's dev build) instead of
the releases, on port 8096 unless `--port` says otherwise. `nightwatch-dev update` takes the newest dev build (a backup first,
and the build before it back if the new one does not start). It shows no banner and sends no e-mail about releases. Setup
refuses a port already in use.

On a dev install, `update` also takes `nightwatch` and `docker-compose.yml` from the newest release, checked against its
signature as on a prod install: never files of a dev build, which is not signed. (An install whose command is older than the
releases after 0.4.1 replaces only the image: docs/releasing.md, "Dev installs", says how to bring it up to date once.)

## Alerts

An e-mail to every account (and a Slack message) for each new critical or high vulnerability and each end of life, once each.
Fill in `SMTP_HOST`, `SMTP_USER`, `SMTP_PASS`, `MAIL_FROM` (and `SLACK_WEBHOOK`) in `.env`, then `nightwatch start`. A project's
page has "send a test e-mail". Without a mail server, alerts are off: the dashboard still shows everything.

## What it reads

Only what `nightwatch folders` shares with it, read-only (`docker-compose.override.yml`): the folders where your apps are, and the
system's package records (`/var/lib/dpkg`, `/var/lib/apt/lists`), `/etc/os-release`, `/etc/hostname` and the global npm tools. Not the
rest of the disk. Programs installed without a package (nvm, by hand, snap) are not seen. To change the folders:
`nightwatch folders /var/www /srv/other`. The first sign-in opens a short wizard: the folders, the alerts, the first scan.

## New versions

Once a day NightWatch reads the list of version tags of its image on ghcr.io (anonymously; it sends nothing). When a newer
version is out, a banner shows on every page, Settings shows it under Version, and every account gets one e-mail (and Slack),
once per version.

To update, run `sudo nightwatch update`. It reads `https://get.sentrixa.fr/releases.json` and checks it on this server: signed
by our release key (the one the command carries; a file someone else made is refused), not older than the version running.
Then it refreshes `docker-compose.yml` and `nightwatch` (each checked against the signed release), saves the database, and
starts the new version. If the new version doesn't start, it goes back by itself to the previous version and data. It needs
OpenSSL 3 and python3 on the server (Ubuntu 22.04 and Debian 12 have both).

## Every day

| | |
|---|---|
| `nightwatch status` | every NightWatch on this server (prod, dev): running or down, version, port, address, folder |
| `nightwatch logs` | its log |
| `nightwatch backup` | the database into `./backups` (the last 14 are kept). Back up `.env` too: without it the agents' tokens can't be read |
| `nightwatch restore FILE` | put a backup back |
| `nightwatch update [VERSION]` | backup, new version, health check. If the new version does not start: back to the previous one, with the data as it was |
| `nightwatch stop` | stop (the data stays, in the Docker volume `nightwatch_db-data`) |
| `nightwatch down [WHICH]` | take one install down: asks which (prod, dev…), its data stays; `start` brings it back |
| `nightwatch remove [WHICH]` | remove one for good: asks which, then its name to confirm. A backup is kept first in `/var/backups/nightwatch` |
