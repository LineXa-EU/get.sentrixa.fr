#!/bin/sh
# NightWatch: get it on this server. It downloads two files (docker-compose.yml, nightwatch) into /opt/nightwatch, makes the command
# `nightwatch` (a link in /usr/local/bin) and stops: nothing starts, nothing is read, until you run nightwatch setup.
#   curl -fsSL https://get.sentrixa.fr/install.sh | sudo sh
#   curl -fsSL https://get.sentrixa.fr/install.sh | sudo NIGHTWATCH_DIR=/opt/nightwatch-dev sh     a second one, side by side:
#        its command is named after its folder (nightwatch-dev); then: nightwatch-dev setup … --channel dev
# The command is `nightwatch`, wherever the folder is, except for a folder named nightwatch-<x> (its command: nightwatch-<x>), and
# except when `nightwatch` is another install's already (then: nightwatch-<the folder's name>).
set -eu
GET="${NIGHTWATCH_GET_URL:-https://get.sentrixa.fr}"
DIR="${NIGHTWATCH_DIR:-/opt/nightwatch}"
die() { echo "  x $*" >&2; exit 1; }
command -v curl >/dev/null || die "curl is needed"
command -v sha256sum >/dev/null || die "sha256sum is needed"
command -v docker >/dev/null && docker compose version >/dev/null 2>&1 || die "Docker with the compose plugin is needed first: https://docs.docker.com/engine/install/"
mkdir -p "$DIR" && cd "$DIR" && DIR=$(pwd -P)
# the command's name: nightwatch; a folder named nightwatch-<x> gives nightwatch-<x> (/opt/nightwatch-dev -> nightwatch-dev)
BASE=$(basename "$DIR" | tr 'A-Z' 'a-z' | tr -c 'a-z0-9_\n-' '-')
case "$(basename "$DIR" | tr A-Z a-z)" in nightwatch-*) NAME="$BASE" ;; *) NAME=nightwatch ;; esac
free() { [ ! -e "/usr/local/bin/$1" ] && [ ! -L "/usr/local/bin/$1" ] || [ "$(readlink "/usr/local/bin/$1")" = "$DIR/nightwatch" ]; }
# taken by another program or another NightWatch: the folder's name after nightwatch- (/var/www/watch -> nightwatch-watch)
free "$NAME" || { NAME="nightwatch-${BASE#nightwatch-}"; free "$NAME" || NAME=""; }
CMD="${NAME:-$DIR/nightwatch}"
[ -f .env ] && { echo "  NightWatch is installed here already ($DIR): $CMD update"; exit 0; }
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
for f in docker-compose.yml nightwatch VERSION SHA256SUMS; do curl -fsSL "$GET/$f" -o "$TMP/$f" || die "could not download $GET/$f"; done
(cd "$TMP" && grep -E ' (docker-compose.yml|nightwatch|VERSION)$' SHA256SUMS | sha256sum -c --quiet -) || die "the files do not match their checksums: nothing installed"
mv "$TMP/docker-compose.yml" "$TMP/nightwatch" "$TMP/VERSION" .
chmod 755 nightwatch
# the command, from any folder: a link to this one (not over another program of that name, nor over another NightWatch's)
if [ -n "$NAME" ]; then
  ln -sfn "$DIR/nightwatch" "/usr/local/bin/$NAME" 2>/dev/null || { echo "  ! could not make /usr/local/bin/$NAME (run as root): use $DIR/nightwatch"; CMD="$DIR/nightwatch"; }
else echo "  ! no free command name (nightwatch, nightwatch-$BASE): use $DIR/nightwatch"; fi
echo "  NightWatch $(cat VERSION) is in $DIR. Next:"
case "$BASE" in *-dev) CH=" --channel dev" ;; *) CH="" ;; esac
echo "    $CMD setup --apps /var/www --address nightwatch.example.fr --email you@example.fr$CH"
echo "    $CMD start"
