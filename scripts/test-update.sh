#!/bin/bash
# Tests `nightwatch update` (src/nightwatch) without Docker: a stub `docker` on PATH plays the containers (image ids, health),
# the get address is a file:// folder holding a releases.json really signed, with a throwaway key written into the command
# under test. Checks that the command trusts only releases signed by the key it carries, checked on the host (the app plays no
# part), and that its own files (nightwatch, docker-compose.yml) are only ever replaced by ones matching that signed release,
# on dev and prod installs.   scripts/test-update.sh     (needs node, OpenSSL 3, python3)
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
  *"exec -T nightwatch"*) echo "the app was asked: $a" >> "$S/events"; exit 1 ;;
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

# two throwaway keys: ours (written into the command under test) and another one
node -e "const c=require('crypto'),fs=require('fs');for(const n of ['ours','other']){const k=c.generateKeyPairSync('ed25519');
  fs.writeFileSync(process.argv[1]+'/'+n+'.key',k.privateKey.export({type:'pkcs8',format:'pem'}));
  fs.writeFileSync(process.argv[1]+'/'+n+'.pem',k.publicKey.export({type:'spki',format:'pem'}))}" "$T"
cp "$SRC/src/nightwatch" "$T/cli"; (cd "$SRC" && node scripts/releases.js embed-key "$T/cli" --key "$T/ours.pem")
[ "$(cd "$SRC" && node scripts/releases.js embedded-key "$T/cli")" = "$(sed '/^$/d' "$T/ours.pem")" ] || fail "the key was not written into the command"

# the release served at the get address: the command under test and the current compose file, signed
cp "$T/cli" "$T/get/nightwatch"; cp "$SRC/src/docker-compose.yml" "$T/get/"
sign_get() {   # $1 latest version, $2 key (ours)
  (cd "$SRC" && node -e "
    const fs=require('fs'),c=require('crypto'),r=require('./scripts/releases'),[dir,latest,key]=process.argv.slice(1);
    const files={};for(const f of ['docker-compose.yml','nightwatch'])files[f]=c.createHash('sha256').update(fs.readFileSync(dir+'/'+f)).digest('hex');
    const p={product:'nightwatch',image:'ghcr.io/linexa-eu/nightwatch',latest,published:new Date().toISOString(),files,versions:[{version:latest,date:'',security:false,notes:[]}]};
    fs.writeFileSync(dir+'/releases.json',JSON.stringify(r.sign(p,fs.readFileSync(key,'utf8')),null,1)+'\n')" "$T/get" "${1:-0.4.2}" "${2:-$T/ours.key}")
}
sha() { sha256sum "$1" | cut -d' ' -f1; }
install_dir() {   # $1 channel -> a fresh install in $D with older files (the command under test, plus a line)
  D="$T/nightwatch-$1-$RANDOM"; mkdir -p "$D"
  { cat "$T/cli"; echo "# an older version"; } > "$D/nightwatch"; chmod 755 "$D/nightwatch"
  { cat "$SRC/src/docker-compose.yml"; echo "# an older version"; } > "$D/docker-compose.yml"
  printf 'CHANNEL=%s\nNIGHTWATCH_VERSION=%s\nGET_URL=file://%s\nPORT=8096\n' "$1" "$([ "$1" = dev ] && echo dev || echo 0.4.1)" "$T/get" > "$D/.env"
  OLD_NW=$(sha "$D/nightwatch"); OLD_DC=$(sha "$D/docker-compose.yml")
  : > "$S/events"
}
state() { echo "$1" > "$S/running"; echo "$2" > "$S/pulled"; echo "$3" > "$S/health"; }
run() { (cd /; "$D/nightwatch" update "$@") < /dev/null > "$T/out" 2>&1; }
same_as_get() { [ "$(sha "$D/nightwatch")" = "$(sha "$T/get/nightwatch")" ] && [ "$(sha "$D/docker-compose.yml")" = "$(sha "$T/get/docker-compose.yml")" ]; }
unchanged() { [ "$(sha "$D/nightwatch")" = "$OLD_NW" ] && [ "$(sha "$D/docker-compose.yml")" = "$OLD_DC" ]; }
clean() { [ -z "$(ls -A "$D" | grep -E '^\.(new|old)\.')" ]; }
no_app() { ! grep -q "the app was asked" "$S/events"; }

echo "== dev: a new dev build and newer signed files"
sign_get; install_dir dev; state img1 img2 healthy
run || { cat "$T/out"; fail "update failed"; }
same_as_get && [ -x "$D/nightwatch" ] && clean && no_app && pass "image updated, nightwatch and docker-compose.yml from the release (still executable), the app not asked" || { cat "$T/out"; fail "files"; }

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
cp "$T/cli" "$T/get/nightwatch"

echo "== dev: a releases.json signed by another key"
sign_get 0.4.2 "$T/other.key"; install_dir dev; state img1 img2 healthy
if run; then cat "$T/out"; fail "trusted another key"; fi
grep -q "not signed by our release key" "$T/out" && unchanged && ! grep -q pulled "$S/events" \
  && pass "refused before anything changed" || { cat "$T/out"; fail "other key"; }
sign_get

echo "== dev: no releases.json to read: the image is updated, the files stay"
install_dir dev; state img1 img2 healthy; mv "$T/get/releases.json" "$T/releases.json.away"
run || { cat "$T/out"; fail "update failed"; }
unchanged && grep -q up "$S/events" && pass "image updated, files kept" || { cat "$T/out"; fail "unreachable"; }
mv "$T/releases.json.away" "$T/get/releases.json"

echo "== dev: the new build does not start: files back as they were"
install_dir dev; state img1 img2 unhealthy
if run; then cat "$T/out"; fail "reported success"; fi
unchanged && pass "rolled back: files as they were" || { cat "$T/out"; fail "rollback"; }

echo "== prod: 0.4.1 -> 0.4.2"
install_dir stable; state img1 img2 healthy
run || { cat "$T/out"; fail "update failed"; }
same_as_get && grep -q '^NIGHTWATCH_VERSION=0.4.2$' "$D/.env" && clean && no_app && pass "image 0.4.2, files from the release, the app not asked" || { cat "$T/out"; fail "prod"; }

echo "== prod: a served file that does not match"
install_dir stable; state img1 img2 healthy
cp "$T/get/docker-compose.yml" "$T/dc.orig"; echo '# changed' >> "$T/get/docker-compose.yml"
if run; then cat "$T/out"; fail "updated with a tampered file"; fi
unchanged && clean && grep -q '^NIGHTWATCH_VERSION=0.4.1$' "$D/.env" && pass "refused, nothing changed" || { cat "$T/out"; fail "prod tampered"; }
cp "$T/dc.orig" "$T/get/docker-compose.yml"

echo "== prod: a releases.json signed by another key"
sign_get 0.4.2 "$T/other.key"; install_dir stable; state img1 img2 healthy
if run; then cat "$T/out"; fail "trusted another key"; fi
grep -q "not signed by our release key" "$T/out" && unchanged && grep -q '^NIGHTWATCH_VERSION=0.4.1$' "$D/.env" \
  && pass "refused, nothing changed" || { cat "$T/out"; fail "prod other key"; }

echo "== prod: an older signed release served again"
sign_get 0.4.0; install_dir stable; state img1 img2 healthy
if run; then cat "$T/out"; fail "went back to an older release"; fi
grep -q "older than this one" "$T/out" && unchanged && grep -q '^NIGHTWATCH_VERSION=0.4.1$' "$D/.env" \
  && pass "refused, nothing changed" || { cat "$T/out"; fail "downgrade"; }

echo "== prod: no releases.json to read"
install_dir stable; state img1 img2 healthy; rm -f "$T/get/releases.json"
if run; then cat "$T/out"; fail "updated without a release"; fi
grep -q "could not download" "$T/out" && unchanged && pass "says so, nothing changed" || { cat "$T/out"; fail "prod unreachable"; }

echo; echo "update tests passed."
