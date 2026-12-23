# NightWatch, self-hosted

NightWatch runs on a machine of yours: the dashboard and its database.
It asks public sources (OSV, endoflife.date, npm, PyPI) about package names and versions. Once a day it tells us
which version you run (and, from 0.4.9 on, its domain name): [What is sent to us](#what-is-sent-to-us).

Needs: Linux with Docker and its compose plugin, OpenSSL 3 and python3 (Ubuntu 22.04, Debian 12). 1 CPU and 1 GB of memory.

## Install: one command

```bash
curl -fsSL https://get.sentrixa.fr/install.sh | sudo sh
```

It downloads `docker-compose.yml` and `nightwatch` into `/opt/nightwatch` (checked against `SHA256SUMS`), makes the command
`nwatch` (also `nightwatch`, its long name, the only one when the server has another program called `nwatch`). It asks nothing:
it scans, read-only, those of `/var/www`, `/srv`, `/opt` and `/home` that exist. Another one: `sudo nwatch add folder /path/to/apps`.

It writes `.env` (mode 600) with secrets made on this machine, picks the first free port from 8094, starts NightWatch,
and shows once:

```
  NightWatch dashboard: http://127.0.0.1:8094
  login: admin   password: …   (shown once: write it down)
```

That is the password: write it down, it is stored nowhere readable (the dashboard keeps only its hash). The first sign-in
opens a short setup: where the alerts go, then the first scan. No e-mail is needed to sign in.

Logins and passwords are not managed in the dashboard. A new password (forgotten, or to change it), on the server:
`sudo nwatch password` shows a new one, once; the old one stops working and its sessions end. The login stays. Another
login than `admin`: `--login` at install (below).

Other settings, as setup's options: `curl … | sudo sh -s -- --apps /srv/apps --port 8097 --login ops`
(`--login`: another login than `admin`; its password is shown once and leaves `.env` at the first start).

## Its FQDN

NightWatch listens on `127.0.0.1:PORT` only, and changes nothing else on the server: DNS, the certificate and the web server in
front of it are yours. `nwatch fqdn nightwatch.example.fr` only tells it its full domain name (FQDN), for the links in the e-mails, and
checks the DNS record. To open it at that name:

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

Before that, or with no FQDN at all, from your computer through SSH:
`ssh -L 8094:127.0.0.1:8094 you@server`, then `http://localhost:8094`.

Keep it reachable only from your network or VPN if you can: the dashboard lists what software you run.

## Two on one server: prod and dev

Each install is named after its folder: `/opt/nightwatch` is `nightwatch`, `/opt/nightwatch-dev` is `nightwatch-dev` (its
command, for short `nwatch` and `nwatch-dev`, its containers and database). A folder ending in `-dev` follows the dev builds (the image tag `dev`, pushed by the
dashboard project) instead of the releases, from port 8096:

```bash
curl -fsSL https://get.sentrixa.fr/install.sh | sudo NIGHTWATCH_DIR=/opt/nightwatch-dev sh
```

`sudo nwatch-dev update` takes the newest dev build, and `nightwatch` and `docker-compose.yml` from the newest signed
files (never files of a dev build, which is not signed).

## Alerts

An e-mail (and a Slack message) for each new critical or high vulnerability and each end of life, once each, to the addresses
set in the dashboard (Settings → Alerts, "Send the alerts to").
Set them in the dashboard (Settings → Alerts), or in `.env` (`SMTP_HOST`, `SMTP_USER`, `SMTP_PASS`, `MAIL_FROM`,
`SLACK_WEBHOOK`) then `nwatch start`.

## What it reads

Only what `nwatch folders` shares with it, read-only (`docker-compose.override.yml`): the app folders, and the system's
package records (`/var/lib/dpkg`, `/var/lib/apt/lists`), `/etc/os-release`, `/etc/hostname` and the global npm tools. Not the
rest of the disk. Programs installed without a package (nvm, by hand, snap) are not seen. It scans every folder shared.

Folders are not chosen in the dashboard, but on the server. To change
them, on the server (it restarts NightWatch; your files are never touched):

```bash
sudo nwatch folders                 # the list
sudo nwatch add folder /srv/other   # add one
sudo nwatch remove folder /home     # take one off the list
```

`sudo nwatch folders /var/www /srv/other` replaces the whole list.

## What is sent to us

From version 0.4.6 on, NightWatch sends a short report to `https://admin.nightwatch.linexa.cloud`, once a day, after it starts on
a new version, and when its domain name changes:

| | |
|---|---|
| your NightWatch ID | `XXXX-XXXX-XXXX`, which is also your login |
| the version | for example `0.4.6` |
| the kind of install | `prod`, `dev` or `local` |
| your NightWatch's domain name | from 0.4.9 on: the one set with `nwatch fqdn`. From 0.4.10 on, when none is set: the one you open it at (see below) |
| a random key | made by your install for this report only, so we know the next one comes from the same install. It opens nothing |
| the report's format | the number `1` |

Not sent: your password, e-mail addresses, your other sites, your software, its vulnerabilities, your scan results.

The domain name, from 0.4.10 on, when none is set with `nwatch fqdn`:

- NightWatch notes the name you open it at while signed in, and sends that name only: no port, no page address.
- Any name with a dot counts, even an internal one such as `server.lan`. An IP address, `localhost` or a name without a dot is
  never sent. NightWatch does not look up the server's own name.
- It keeps the name and goes on sending it, even if you stop using it, until you open NightWatch at another one.
- `nwatch fqdn none` does not stop this. A name set with `nwatch fqdn` is sent in place of the noted one.

As with any web request, our server sees the IP address it comes from.

No setting turns it off. If a firewall blocks it, NightWatch works the same.

## New versions

Once a day NightWatch reads the version tags of its image on ghcr.io (anonymously): a newer one shows a
banner and sends one e-mail to the alert addresses. Nothing installs by itself: `sudo nwatch update` does. It takes

- the app: the newest version of its image on ghcr.io (never an older one than runs now);
- `nightwatch` and `docker-compose.yml`, when newer ones are published: from get.sentrixa.fr, signed by our release key
  (which the command carries), each file checked on this server.

It saves the database, then starts the new version. If it doesn't start, it goes back by itself to the previous version and
data. Only the command changed: nothing restarts. `sudo nwatch update 1.2.0` takes that version of the app, and leaves
the files as they are.

## Every day

| | |
|---|---|
| `nwatch status` | every NightWatch on this server (prod, dev): running or down, version, port, address, folder |
| `nwatch fqdn NAME` | the full domain name you open it at (`none`: this machine only) |
| `nwatch password` | a new password for the first account, shown once; the old one stops working |
| `nwatch version` | the version of NightWatch, and of this command |
| `nwatch logs` | its log |
| `nwatch backup` | the database into `./backups` (the last 14 are kept). Back up `.env` too: without it the agents' tokens can't be read |
| `nwatch restore FILE` | put a backup back |
| `nwatch update [VERSION]` | backup, new version, health check. If the new version does not start: back to the previous one, with the data as it was |
| `nwatch stop` | stop (the data stays) |
| `nwatch down [WHICH]` | take one install down: asks which (prod, dev…), its data stays; `start` brings it back |
| `nwatch remove [WHICH]` | remove one for good: asks which (when there are several), then yes or no. A backup is kept first in `/var/backups/nightwatch` |

## Test an install: dev on your machine, then prod on the VPS

Like any user, with the published installer, but on the dev release: a folder ending in `-dev` takes the image tag `dev` of
ghcr.io, not the normal release. Nothing to prepare or build.

### 1. On your machine: dev

WSL Ubuntu, or any Linux with Docker.

1. Only for a fresh start, when NightWatch is installed there already (it asks y/n, and deletes it; a backup is kept):

   ```bash
   sudo nwatch-dev remove
   ```

2. Install. It asks nothing, and ends with the address, the login and the password (shown once: write it down):

   ```bash
   curl -fsSL https://get.sentrixa.fr/install.sh | sudo NIGHTWATCH_DIR=/opt/nightwatch-dev sh
   ```

3. Check: `running, healthy`, and a dev version, `NightWatch X.Y.Z-dev.…`. Without `-dev.` in it, it is not the dev release:

   ```bash
   sudo nwatch-dev status
   ```

4. Add your folder, then open the address, sign in and scan: your projects are listed.

   ```bash
   sudo nwatch-dev add folder /path/to/apps
   ```

5. A new dev release: no new install needed.

   ```bash
   sudo nwatch-dev update
   ```

### 2. On the VPS: prod

Once dev is good. The same installer, without `NIGHTWATCH_DIR`: it goes into `/opt/nightwatch`, takes the newest **release**
(not a dev build), and its command is `nwatch`.

1. Install. It asks nothing, and ends with the login and the password (shown once: write it down):

   ```bash
   curl -fsSL https://get.sentrixa.fr/install.sh | sudo sh
   ```

   "Installed here already": nothing was changed; `sudo nwatch update` takes the newest release and keeps your data.

2. Tell it its FQDN (full domain name), yours in place of `nightwatch.example.fr`. It answers with the port your web server must forward to (picked
   by itself, the first free one from 8094):

   ```bash
   sudo nwatch fqdn nightwatch.example.fr
   ```

3. Check: `running, healthy`, channel `prod`, and a version without `-dev.` in it:

   ```bash
   sudo nwatch status
   ```

4. Apps elsewhere than in `/var/www`, `/srv`, `/opt` and `/home`: add their folder.

   ```bash
   sudo nwatch add folder /path/to/apps
   ```

5. Open the address, sign in and scan. The page doesn't open: see [Its FQDN](#its-fqdn) (DNS and web server).
