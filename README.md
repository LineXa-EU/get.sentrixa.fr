# NightWatch

**NightWatch keeps watch over your server's software.** It lists what runs on your server and in your apps, and warns you when
something has a known vulnerability or is no longer supported.

> **Beta version.** NightWatch is provided as is, without warranty of any kind.

It runs on your own server, in Docker, with its own database. It asks public sources (OSV, endoflife.date, npm, PyPI) about
package names and versions, and ghcr.io whether a newer NightWatch is out.

Once a day it tells us which version you run and, in versions after 0.4.8, the domain name you gave it: see
[What is sent to us](docs/install.md#what-is-sent-to-us). Never your password, your software or your scan results.

## Install

You need Linux with Docker and its compose plugin, OpenSSL 3 and python3 (Ubuntu 22.04 or Debian 12, for example), 1 CPU and
1 GB of memory.

```bash
curl -fsSL https://get.sentrixa.fr/install.sh | sudo sh
```

It asks nothing. At the end it shows the dashboard's address, your login and your password, once: write them down.

## Use

| Command | What it does |
|---|---|
| `sudo nwatch status` | is it running, which version, at which address |
| `sudo nwatch fqdn nightwatch.example.fr` | the domain name you open it at |
| `sudo nwatch add folder /path/to/apps` | scan another folder (read-only) |
| `sudo nwatch update` | the newest version, with a backup first |
| `sudo nwatch password` | a new password |
| `sudo nwatch help` | every command |

Opening it at your own domain name, alerts, backups, updates: see the [full guide](docs/install.md).

## Is it safe to run?

- **Read-only:** NightWatch reads the folders you share with it and never changes them.
- **Private by default:** it listens on the server itself only (`127.0.0.1`). You decide whether to open it to a domain name.
- **Signed updates:** `nwatch update` installs a new `nwatch` command or `docker-compose.yml` only if our key signed it.
- **Secrets made on your server:** in a file only root can read.
- **Nothing hidden:** the installer and the command are in this repo. Read them before you run them.

## In this repo

| | |
|---|---|
| `install.sh` | the installer |
| `nightwatch` | the `nwatch` command |
| `docker-compose.yml` | the containers: NightWatch and its MySQL database |
| `VERSION`, `SHA256SUMS`, `releases.json`, `release-key.pem` | the version of these files, their checksums, their signature and the public key that checks it |
| `docs/install.md` | the full guide |
| `scripts/` | how we sign and publish these files |

The dashboard itself is a Docker image, [`ghcr.io/linexa-eu/nightwatch`](https://github.com/orgs/LineXa-EU/packages/container/package/nightwatch),
with its own version number: `nwatch version` shows both.

## Contact

NightWatch, by SentriXa, is a [**LineXa Consulting**](https://linexa.eu) product.

- Email: [contact@sentrixa.fr](mailto:contact@sentrixa.fr)
- Phone: [+33 1 85 39 04 42](tel:+33185390442)
