#!/bin/sh
# NightWatch: get it on this server. It downloads two files (docker-compose.yml, nightwatch) into /opt/nightwatch, makes the command
# `nightwatch` (a link in /usr/local/bin) and stops: nothing starts, nothing is read, until you run nightwatch setup.
#   curl -fsSL https://get.sentrixa.fr/install.sh | sudo sh
#   curl -fsSL https://get.sentrixa.fr/install.sh | sudo NIGHTWATCH_DIR=/opt/nightwatch-dev sh     a second one, side by side:
#        its command is named after its folder (nightwatch-dev); then: nightwatch-dev setup … --channel dev
set -eu
GET="${NIGHTWATCH_GET_URL:-https://get.sentrixa.fr}"
DIR="${NIGHTWATCH_DIR:-/opt/nightwatch}"
die() { echo "  x $*" >&2; exit 1; }
command -v curl >/dev/null || die "curl is needed"
command -v sha256sum >/dev/null || die "sha256sum is needed"
command -v docker >/dev/null && docker compose version >/dev/null 2>&1 || die "Docker with the compose plugin is needed first: https://docs.docker.com/engine/install/"
mkdir -p "$DIR" && cd "$DIR" && DIR=$(pwd -P)
# the command's name: the folder's, when it starts with nightwatch (/opt/nightwatch-dev -> nightwatch-dev); otherwise no command,
# the file itself ($DIR/nightwatch)
NAME=$(basename "$DIR" | tr 'A-Z' 'a-z')
case "$NAME" in nightwatch|nightwatch-*) CMD="$NAME" ;; *) CMD="$DIR/nightwatch"; NAME="" ;; esac
[ -f .env ] && { echo "  NightWatch is installed here already ($DIR): $CMD update"; exit 0; }
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
for f in docker-compose.yml nightwatch VERSION SHA256SUMS; do curl -fsSL "$GET/$f" -o "$TMP/$f" || die "could not download $GET/$f"; done
(cd "$TMP" && grep -E ' (docker-compose.yml|nightwatch|VERSION)$' SHA256SUMS | sha256sum -c --quiet -) || die "the files do not match their checksums: nothing installed"
mv "$TMP/docker-compose.yml" "$TMP/nightwatch" "$TMP/VERSION" .
chmod 755 nightwatch
# the command, from any folder: a link to this one (not over another program of that name, nor over another NightWatch's)
if [ -n "$NAME" ]; then
  BIN=/usr/local/bin/$NAME
  if [ ! -e "$BIN" ] || [ "$(readlink "$BIN" 2>/dev/null)" = "$DIR/nightwatch" ]; then
    ln -sf "$DIR/nightwatch" "$BIN" 2>/dev/null || { echo "  ! could not make $BIN (run as root): use $DIR/nightwatch"; CMD="$DIR/nightwatch"; }
  else echo "  ! $BIN exists and is not this one: use $DIR/nightwatch"; CMD="$DIR/nightwatch"; fi
fi
echo "  NightWatch $(cat VERSION) is in $DIR. Next:"
case "$NAME" in *-dev) CH=" --channel dev" ;; *) CH="" ;; esac
echo "    $CMD setup --apps /var/www --address nightwatch.example.fr --email you@example.fr$CH"
echo "    $CMD start"
