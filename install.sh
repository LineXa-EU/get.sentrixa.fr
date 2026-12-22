#!/bin/sh
RELEASE="0.4.4"   # the version of this installer and of the nwatch command it installs (written by scripts/release.sh)
# NightWatch on this server, in one command, with no questions: it downloads two files (docker-compose.yml, nightwatch) into
# /opt/nightwatch, checked, makes the command `nightwatch` (a link in /usr/local/bin), sets it up (secrets made here, the usual
# app folders read-only: others with nwatch add folder; the first free port from 8094) and starts it, then shows the dashboard's address and its login, once.
# Where the alerts go is chosen in the dashboard at the first sign-in; the folders, with: nightwatch folders
# The command's short name is `nwatch` (nightwatch-<x>: nwatch-<x>), the one shown.
#   curl -fsSL https://get.sentrixa.fr/install.sh | sudo sh
#   curl -fsSL https://get.sentrixa.fr/install.sh | sudo sh -s -- --port 8097 --apps /srv/apps     setup's options (nightwatch help)
#   curl -fsSL https://get.sentrixa.fr/install.sh | sudo NIGHTWATCH_DIR=/opt/nightwatch-dev sh     a second one, side by side:
#        its command is named after its folder (nightwatch-dev), and a folder ending in -dev follows the dev builds
# The command is `nightwatch`, wherever the folder is, except for a folder named nightwatch-<x> (its command: nightwatch-<x>), and
# except when `nightwatch` is another install's already (then: nightwatch-<the folder's name>).
set -eu
GET="${NIGHTWATCH_GET_URL:-https://get.sentrixa.fr}"
DIR="${NIGHTWATCH_DIR:-/opt/nightwatch}"
die() { echo "  x $*" >&2; exit 1; }
command -v curl >/dev/null || die "curl is needed"
command -v sha256sum >/dev/null || die "sha256sum is needed"
command -v docker >/dev/null && docker compose version >/dev/null 2>&1 || die "Docker with the compose plugin is needed first: https://docs.docker.com/engine/install/"
docker info >/dev/null 2>&1 || die "Docker does not answer to this user: run it with sudo (curl … | sudo sh)"
mkdir -p "$DIR" && cd "$DIR" && DIR=$(pwd -P)
# the command's name: nightwatch; a folder named nightwatch-<x> gives nightwatch-<x> (/opt/nightwatch-dev -> nightwatch-dev)
BASE=$(basename "$DIR" | tr 'A-Z' 'a-z' | tr -c 'a-z0-9_\n-' '-')
case "$(basename "$DIR" | tr A-Z a-z)" in nightwatch-*) NAME="$BASE" ;; *) NAME=nightwatch ;; esac
free() { [ ! -e "/usr/local/bin/$1" ] && [ ! -L "/usr/local/bin/$1" ] || [ "$(readlink "/usr/local/bin/$1")" = "$DIR/nightwatch" ]; }
# taken by another program or another NightWatch: the folder's name after nightwatch- (/var/www/watch -> nightwatch-watch)
free "$NAME" || { NAME="nightwatch-${BASE#nightwatch-}"; free "$NAME" || NAME=""; }
CMD="${NAME:-$DIR/nightwatch}"
# its short name, made by the command itself (nwatch): the one to show, when it is this install's
SHORT="nwatch${NAME#nightwatch}"; [ -n "$NAME" ] && [ "$(readlink "/usr/local/bin/$SHORT" 2>/dev/null)" = "$DIR/nightwatch" ] && CMD="$SHORT"
[ -f .env ] && { echo "  NightWatch is installed here already ($DIR): nothing changed."
  echo "    The command there: $(cat VERSION 2>/dev/null || echo unknown). This installer: $RELEASE."
  echo "    Its newest version, data kept:  sudo $CMD update"
  echo "    Start over (a backup is kept):  sudo $CMD remove, then this command again"; exit 0; }
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
for f in docker-compose.yml nightwatch VERSION SHA256SUMS; do curl -fsSL "$GET/$f" -o "$TMP/$f" || die "could not download $GET/$f"; done
(cd "$TMP" && grep -E ' (docker-compose.yml|nightwatch|VERSION)$' SHA256SUMS | sha256sum -c --quiet -) || die "the files do not match their checksums: nothing installed"
mv "$TMP/docker-compose.yml" "$TMP/nightwatch" "$TMP/VERSION" .
chmod 755 nightwatch
# the command, from any folder: a link to this one (not over another program of that name, nor over another NightWatch's)
if [ -n "$NAME" ]; then
  ln -sfn "$DIR/nightwatch" "/usr/local/bin/$NAME" 2>/dev/null || { echo "  ! could not make /usr/local/bin/$NAME (run as root): use $DIR/nightwatch"; CMD="$DIR/nightwatch"; }
else echo "  ! no free command name (nightwatch, nightwatch-$BASE): use $DIR/nightwatch"; fi
# set up and started. Their input is not this script's (`curl … | sh` reads the script from stdin): setup asks nothing.
case "$BASE" in *-dev) case " $* " in *" --channel "*) ;; *) set -- "$@" --channel dev ;; esac ;; esac
NIGHTWATCH_FROM_INSTALL="$RELEASE" ./nightwatch setup "$@" < /dev/null || die "setup stopped (see above): fix it, remove $DIR/.env if it was written, then run this again"
./nightwatch start < /dev/null || die "it did not start (see above). Then: $CMD start"
