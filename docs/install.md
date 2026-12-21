# NightWatch, self-hosted

Everything runs on a machine of yours: the dashboard, its database and every report. Nothing is sent to us.
NightWatch itself asks only public sources (OSV, endoflife.date, npm, PyPI) about package names and versions.

Needs: Linux with Docker and its compose plugin, OpenSSL 3 and python3 (Ubuntu 22.04, Debian 12). 1 CPU and 1 GB of memory.

## Install: one command

```bash
curl -fsSL https://get.sentrixa.fr/install.sh | sudo sh
```

It downloads `docker-compose.yml` and `nightwatch` into `/opt/nightwatch` (checked against `SHA256SUMS`), makes the command
`nightwatch`, then asks one thing, the folders it may scan (read-only):

```
  ▸ The folders it may scan (read-only)
    Now: /var/www /srv /opt /home
    Add one: type its path, e.g. /root/linexa   Take one off: -/home   Go on: Enter
  Folder: /root/linexa
```

Proposed: those of `/var/www`, `/srv`, `/opt`, `/home` that exist. Not asked with `--apps` (below), or without a terminal
(a script, Ansible): the proposed ones are taken. Later: `sudo nightwatch folders`.

Then it writes `.env` (mode 600) with secrets made on this machine, picks the first free port from 8094, starts NightWatch,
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
files (never files of a dev build, which is not signed).

## Alerts

An e-mail (and a Slack message) for each new critical or high vulnerability and each end of life, once each, to the addresses
set in the dashboard (Settings → Alerts, "Send the alerts to").
Set them in the dashboard (Settings → Alerts), or in `.env` (`SMTP_HOST`, `SMTP_USER`, `SMTP_PASS`, `MAIL_FROM`,
`SLACK_WEBHOOK`) then `nightwatch start`.

## What it reads

Only what `nightwatch folders` shares with it, read-only (`docker-compose.override.yml`): the app folders, and the system's
package records (`/var/lib/dpkg`, `/var/lib/apt/lists`), `/etc/os-release`, `/etc/hostname` and the global npm tools. Not the
rest of the disk. Programs installed without a package (nvm, by hand, snap) are not seen. It scans every folder shared.

Folders are not chosen in the dashboard, but at install. To change
them, on the server (it restarts NightWatch; your files are never touched):

```bash
sudo nightwatch folders                     # the list
sudo nightwatch folders add /srv/other      # add one (or -a)
sudo nightwatch folders remove /home        # take one off the list (or -rm)
```

`sudo nightwatch folders /var/www /srv/other` replaces the whole list.

## New versions

Once a day NightWatch reads the version tags of its image on ghcr.io (anonymously; it sends nothing): a newer one shows a
banner and sends one e-mail to the alert addresses. Nothing installs by itself: `sudo nightwatch update` does. It takes

- the app: the newest version of its image on ghcr.io (never an older one than runs now);
- `nightwatch` and `docker-compose.yml`, when newer ones are published: from get.sentrixa.fr, signed by our release key
  (which the command carries), each file checked on this server.

It saves the database, then starts the new version. If it doesn't start, it goes back by itself to the previous version and
data. Only the command changed: nothing restarts. `sudo nightwatch update 1.2.0` takes that version of the app, and leaves
the files as they are.

## Every day

`nwatch` is a shortcut for `nightwatch`: `sudo nwatch status` (a second install, `nightwatch-dev`: `nwatch-dev`). Not made when
the server already has a program of that name.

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

On this machine only (WSL Ubuntu, or any Linux with Docker, git, node, python3, curl), nothing sent anywhere. The script finds
the app's newest version on ghcr.io by itself, as a real install does; only the files and their (test) signature are local.

1. Prepare: what is committed here, signed with a test key, served at `http://127.0.0.1:8099` in place of get.sentrixa.fr:

   ```bash
   cd /root/linexa/SentriXa-nightwatch-get && scripts/release.sh try
   ```

2. Install it as an owner would; it asks for the folders to scan, and ends with the address, the login and the password:

   ```bash
   curl -fsSL http://127.0.0.1:8099/install.sh | sudo NIGHTWATCH_DIR=/opt/nightwatch-test sh
   ```

3. Use it: open the address, sign in, scan; `sudo nightwatch-test status`, `folders`, `password`, `backup`, `stop`, `start`,
   `help`.

4. An update: change something, commit, then:

   ```bash
   scripts/release.sh try && sudo nightwatch-test update
   ```

5. The end (the first asks y/N):

   ```bash
   sudo nightwatch-test remove
   ```
   ```bash
   scripts/release.sh try stop
   ```

The test key and its count stay in `~/.sentrixa/try`, so a test install takes the next try. The real key is not used.
