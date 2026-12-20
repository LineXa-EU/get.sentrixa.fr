#!/bin/bash
# Tests `nightwatch update` (src/nightwatch) without Docker: a stub `docker` on PATH plays the running NightWatch (the sha256
# the signed release gives, the image ids, the health), and the get address is a file:// folder. Checks that the command's own
# files (nightwatch, docker-compose.yml) are only ever replaced by ones matching the signed release, on dev and prod installs.
#   scripts/test-update.sh
set -euo pipefail
SRC="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)"
T=$(mktemp -d /tmp/nightwatch-test-update.XXXXXX); trap 'rm -rf "$T"' EXIT
S="$T/state"; mkdir -p "$S" "$T/bin" "$T/get"
pass() { echo "  PASS $*"; }
fail() { echo "  FAIL $*" >&2; exit 1; }

cat > "$T/bin/docker" <<EOF
#!/bin/bash
S="$S"
EOF
cat >> "$T/bin/docker" <<'EOF'
echo "docker $*" >> "$S/log"
a="$*"
case "$a" in
  "compose version") exit 0 ;;
  *" ps -q nightwatch") echo cid1 ;;
  *" ps -q "*) echo ;;
  *"exec -T nightwatch node server/src/releases.js sha256 "*) f="${a##* }"; [ -f "$S/sha_$f" ] && cat "$S/sha_$f" || exit 2 ;;
  *"exec -T nightwatch node server/src/releases.js latest") cat "$S/latest" ;;
  *"exec -T db sh -c exec mysqldump"*) echo "-- dump" ;;
  *"exec -T db"*) cat >/dev/null ;;
  *" pull nightwatch") echo pulled >> "$S/events" ;;
  *" up -d nightwatch") echo up >> "$S/events"; cp "$S/pulled" "$S/running" ;;
  "inspect --format {{.Image}} "*) cat "$S/running" ;;
  "inspect --format {{if .State.Health}}"*) cat "$S/health" ;;
  "image inspect --format {{.Id}} "*) cat "$S/pulled" ;;
  *) : ;;
esac
EOF
chmod 755 "$T/bin/docker"
export PATH="$T/bin:$PATH"

# the release served at the get address: the current src/ files; the install starts with older ones
cp "$SRC/src/nightwatch" "$SRC/src/docker-compose.yml" "$T/get/"
sha() { sha256sum "$1" | cut -d' ' -f1; }
sign_get() { sha "$T/get/nightwatch" > "$S/sha_nightwatch"; sha "$T/get/docker-compose.yml" > "$S/sha_docker-compose.yml"; }
install_dir() {   # $1 channel -> a fresh install in $D with older files
  D="$T/nightwatch-$1-$RANDOM"; mkdir -p "$D"
  { cat "$SRC/src/nightwatch"; echo "# an older version"; } > "$D/nightwatch"; chmod 755 "$D/nightwatch"
  { cat "$SRC/src/docker-compose.yml"; echo "# an older version"; } > "$D/docker-compose.yml"
  printf 'CHANNEL=%s\nNIGHTWATCH_VERSION=%s\nGET_URL=file://%s\nPORT=8096\n' "$1" "$([ "$1" = dev ] && echo dev || echo 0.4.1)" "$T/get" > "$D/.env"
  OLD_NW=$(sha "$D/nightwatch"); OLD_DC=$(sha "$D/docker-compose.yml")
  : > "$S/events"
}
state() { echo "$1" > "$S/running"; echo "$2" > "$S/pulled"; echo "$3" > "$S/health"; echo 0.4.2 > "$S/latest"; }
run() { (cd /; "$D/nightwatch" update "$@") > "$T/out" 2>&1; }
same_as_get() { [ "$(sha "$D/nightwatch")" = "$(sha "$T/get/nightwatch")" ] && [ "$(sha "$D/docker-compose.yml")" = "$(sha "$T/get/docker-compose.yml")" ]; }
unchanged() { [ "$(sha "$D/nightwatch")" = "$OLD_NW" ] && [ "$(sha "$D/docker-compose.yml")" = "$OLD_DC" ]; }
clean() { [ -z "$(ls -A "$D" | grep -E '^\.(new|old)\.')" ]; }

echo "== dev: a new dev build and newer signed files"
sign_get; install_dir dev; state img1 img2 healthy
run || { cat "$T/out"; fail "update failed"; }
same_as_get && [ -x "$D/nightwatch" ] && clean && pass "image updated, nightwatch and docker-compose.yml from the release (still executable)" || { cat "$T/out"; fail "files"; }

echo "== dev: the same dev build, newer signed files"
install_dir dev; state img1 img1 healthy
run || { cat "$T/out"; fail "update failed"; }
same_as_get && grep -q up "$S/events" && pass "files updated, restarted on them" || { cat "$T/out"; fail "files-only update"; }

echo "== dev: nothing new"
run || { cat "$T/out"; fail "update failed"; }
grep -q "already on the newest dev build" "$T/out" && pass "already on the newest" || { cat "$T/out"; fail "nothing new"; }

echo "== dev: a served file that does not match the signed release"
install_dir dev; state img1 img2 healthy
echo 'echo pwned' >> "$T/get/nightwatch"            # served, but the signed sha256 is the genuine one's
if run; then cat "$T/out"; fail "updated with a tampered file"; fi
grep -q "nightwatch does not match the signed release" "$T/out" && unchanged && clean && ! grep -q pulled "$S/events" \
  && pass "refused before anything changed (no pull, files as they were)" || { cat "$T/out"; fail "tampered"; }
cp "$SRC/src/nightwatch" "$T/get/nightwatch"

echo "== dev: no signed release to read (NightWatch not answering): the files stay"
install_dir dev; state img1 img2 healthy; rm -f "$S/sha_nightwatch" "$S/sha_docker-compose.yml"
run || { cat "$T/out"; fail "update failed"; }
unchanged && grep -q up "$S/events" && pass "image updated, files kept" || { cat "$T/out"; fail "unsigned"; }
sign_get

echo "== dev: the new build does not start: files back as they were"
install_dir dev; state img1 img2 unhealthy
if run; then cat "$T/out"; fail "reported success"; fi
unchanged && pass "rolled back: files as they were" || { cat "$T/out"; fail "rollback"; }

echo "== prod: 0.4.1 -> 0.4.2"
install_dir stable; state img1 img2 healthy
run || { cat "$T/out"; fail "update failed"; }
same_as_get && grep -q '^NIGHTWATCH_VERSION=0.4.2$' "$D/.env" && clean && pass "image 0.4.2, files from the release" || { cat "$T/out"; fail "prod"; }

echo "== prod: a served file that does not match"
install_dir stable; state img1 img2 healthy
echo '# changed' >> "$T/get/docker-compose.yml"
if run; then cat "$T/out"; fail "updated with a tampered file"; fi
unchanged && clean && grep -q '^NIGHTWATCH_VERSION=0.4.1$' "$D/.env" && pass "refused, nothing changed" || { cat "$T/out"; fail "prod tampered"; }

echo; echo "update tests passed."
