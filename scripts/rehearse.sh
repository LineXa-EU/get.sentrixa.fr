#!/bin/bash
# A rehearsal of the whole release flow, on this machine only: nothing is pushed anywhere real, the release key is not used.
#   scripts/rehearse.sh
# In a temp folder: a clone of this repo (what is committed), whose origin is a file:// bare repo at origin/main; a throwaway
# signing key; a local registry (127.0.0.1:5000) with a tiny image tagged 0.4.2 and 0.4.3; and linexa-infra's
# linexa-signed-pull (read, not changed) publishing into a temp "live" folder, as get.sentrixa.fr's server does. Then:
#   0. the release published now (origin/main), checked with the real public key, goes live
#   1. a release whose image does not exist, or lacks the one-time login the command uses, is refused
#   2. 0.4.2 (with a new key: its list of versions starts again), publish.sh, the pull: live
#   3. 0.4.3: publish, pull: live, and its list keeps 0.4.2; the released nightwatch carries the key and checks the release itself
#   4. a tampered file: publish.sh refuses it; pushed anyway, the pull refuses it and the live files stay
#   5. an older signed release pushed: the pull refuses it
# Everything is removed at the end (the registry container too). Exit 0 only if every step went as expected.
set -euo pipefail
SRC="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)"
PULL="${NIGHTWATCH_PULL_SCRIPT:-$SRC/../linexa-infra/roles/site_pull/files/linexa-signed-pull}"
[ -f "$PULL" ] || { echo "no pull script at $PULL (NIGHTWATCH_PULL_SCRIPT)"; exit 1; }
T=$(mktemp -d /tmp/nightwatch-rehearsal.XXXXXX)
REG=nightwatch-rehearsal-registry
cleanup() {
  docker rm -f "$REG" >/dev/null 2>&1 || true
  docker rmi localhost:5000/nightwatch:0.4.2 localhost:5000/nightwatch:0.4.3 localhost:5000/nightwatch:0.4.8 >/dev/null 2>&1 || true
  rm -rf "$T"
}
trap cleanup EXIT
step() { echo; echo "== $*"; }
pass() { echo "  PASS $*"; }
fail() { echo "  FAIL $*" >&2; exit 1; }
G() { git -c user.name=Rehearsal -c user.email=noreply@sentrixa.fr "$@"; }

export NIGHTWATCH_REGISTRY=localhost:5000/nightwatch NIGHTWATCH_GET_URL=http://172.17.0.1:8099
export SENTRIXA_KEY="$T/key/release.key"
export GET_REPO="file://$T/origin.git" GET_CHECKOUT="$T/checkout" GET_LIVE="$T/live" GET_PRODUCT=nightwatch
mkdir -p "$T/live"
pull() { GET_KEY="$1" bash "$PULL"; }

step "setup: bare repo at origin/main, a clone of HEAD, a local registry"
git clone -q --bare "$SRC" "$T/origin.git"
git -C "$T/origin.git" update-ref refs/heads/main "$(git -C "$SRC" rev-parse origin/main)"
git -C "$T/origin.git" tag -l | xargs -r git -C "$T/origin.git" tag -d >/dev/null
git clone -q "$SRC" "$T/work"; W="$T/work"
git -C "$W" remote set-url origin "file://$T/origin.git"; git -C "$W" fetch -q origin
docker rm -f "$REG" >/dev/null 2>&1 || true
docker run -d --name "$REG" -p 127.0.0.1:5000:5000 registry:2 >/dev/null
# a tiny image with what the command needs in it (the one-time login), and an older one without it
mkdir -p "$T/img/app/server/src" "$T/old"; echo rehearsal > "$T/img/app/server/src/account.js"; echo old > "$T/old/f"
printf 'FROM scratch\nCOPY app /app\nCMD ["/none"]\n' > "$T/img/Dockerfile"; printf 'FROM scratch\nCOPY f /f\nCMD ["/none"]\n' > "$T/old/Dockerfile"
for i in $(seq 20); do curl -fs http://127.0.0.1:5000/v2/ >/dev/null && break; sleep 0.5; done
for v in 0.4.2 0.4.3; do docker build -q -t "localhost:5000/nightwatch:$v" "$T/img" >/dev/null; docker push -q "localhost:5000/nightwatch:$v" >/dev/null; done
docker build -q -t localhost:5000/nightwatch:0.4.8 "$T/old" >/dev/null; docker push -q localhost:5000/nightwatch:0.4.8 >/dev/null
pass "ready in $T"

step "0. what is published now goes live, checked with the real key"
pull "$SRC/release-key.pem"
[ "$(cat "$T/live/VERSION")" = "$(git -C "$SRC" show origin/main:VERSION)" ] && pass "live: $(cat "$T/live/VERSION")" || fail "not live"

step "a throwaway key for the rehearsal (the real one is not used)"
(cd "$W" && SENTRIXA_KEY_DIR="$T/key" node scripts/release-key.js >/dev/null)
G -C "$W" commit -q -am "Rehearsal: a throwaway release key"
pass "key made, release-key.pem committed in the clone"

step "1. a release without its image is refused"
if (cd "$W" && scripts/release.sh 0.4.9 --notes "no image"); then fail "released without an image"; fi
[ -z "$(git -C "$W" status --porcelain)" ] && pass "refused, nothing changed" || fail "files changed"
if (cd "$W" && scripts/release.sh 0.4.8 --notes "an image without the one-time login"); then fail "released an image the command cannot use"; fi
[ -z "$(git -C "$W" status --porcelain)" ] && pass "an image without the one-time login: refused, nothing changed" || fail "files changed"

step "2. 0.4.2: release, publish, pull"
(cd "$W" && NIGHTWATCH_NEW_HISTORY=1 scripts/release.sh 0.4.2 --notes "Rehearsal 0.4.2")
(cd "$W" && scripts/publish.sh)
pull "$W/release-key.pem"
[ "$(cat "$T/live/VERSION")" = 0.4.2 ] && pass "live: 0.4.2" || fail "0.4.2 not live"
(cd "$T/live" && sha256sum -c --quiet SHA256SUMS) && pass "live files match SHA256SUMS" || fail "SHA256SUMS"
grep -q 'localhost:5000/nightwatch' "$T/live/docker-compose.yml" && grep -q 'http://172.17.0.1:8099' "$T/live/install.sh" \
  && pass "image and get address filled in" || fail "not filled in"
[ "$(ls "$T/live" | sort | tr '\n' ' ')" = "SHA256SUMS VERSION docker-compose.yml install.sh nightwatch releases.json " ] \
  && pass "live holds only the release (no src/, scripts/, docs/)" || fail "live holds: $(ls "$T/live")"

step "3. 0.4.3: release, publish, pull; history kept; the released command checks it"
(cd "$W" && scripts/release.sh 0.4.3 --notes "Rehearsal 0.4.3" --security)
(cd "$W" && scripts/publish.sh)
pull "$W/release-key.pem"
[ "$(cat "$T/live/VERSION")" = 0.4.3 ] && pass "live: 0.4.3" || fail "0.4.3 not live"
LIST=$(node -e "const d=require(process.argv[1]);console.log(JSON.parse(d.payload).versions.map(v=>v.version+(v.security?'!':'')).join(' '))" "$T/live/releases.json")
[ "$LIST" = "0.4.3! 0.4.2" ] && pass "versions: $LIST" || fail "versions: $LIST"
[ "$(cd "$W" && node scripts/releases.js embedded-key "$T/live/nightwatch")" = "$(sed '/^$/d' "$W/release-key.pem")" ] \
  && pass "the released nightwatch carries the rehearsal key" || fail "the released nightwatch carries another key"
# the released command itself reads the live release, as an install's update does (a stub docker: only the check runs)
I="$T/install"; mkdir -p "$I" "$T/bin"; cp "$T/live/nightwatch" "$T/live/docker-compose.yml" "$I/"
chmod 755 "$I/nightwatch"   # served as 644; install.sh makes it executable
printf '#!/bin/sh\nexit 0\n' > "$T/bin/docker"; chmod 755 "$T/bin/docker"
printf 'CHANNEL=stable\nNIGHTWATCH_VERSION=0.4.3\nGET_URL=file://%s\n' "$T/live" > "$I/.env"
OUT=$(PATH="$T/bin:$PATH" "$I/nightwatch" update 2>&1) && echo "$OUT" | grep -q "already on 0.4.3" \
  && pass "the released nightwatch verifies the live release itself: $(echo $OUT | sed 's/.*✓ //')" || fail "nightwatch update: $OUT"
mkdir "$T/other"; git -C "$SRC" show origin/main:releases.json > "$T/other/releases.json"   # signed, but by another key
sed -i "s|^GET_URL=.*|GET_URL=file://$T/other|" "$I/.env"
if OUT=$(PATH="$T/bin:$PATH" "$I/nightwatch" update 2>&1); then fail "it trusted a release signed by another key: $OUT"; fi
echo "$OUT" | grep -q "not signed by our release key" && pass "and refuses one signed by another key" || fail "$OUT"

step "4. a tampered file"
LIVE_BEFORE=$(sha256sum "$T/live/nightwatch")
echo 'echo pwned' >> "$W/nightwatch"; G -C "$W" commit -q -am "tampered"
if (cd "$W" && scripts/publish.sh); then fail "publish.sh pushed a tampered file"; fi
pass "publish.sh refused it"
G -C "$W" push -q origin main
pull "$W/release-key.pem" || true          # releases.json unchanged: nothing new to publish
[ "$(sha256sum "$T/live/nightwatch")" = "$LIVE_BEFORE" ] && pass "pushed anyway: live unchanged" || fail "live changed"
mkdir "$T/live2"   # a server that has nothing live yet: the pull checks every file
if GET_LIVE="$T/live2" GET_CHECKOUT="$T/checkout2" pull "$W/release-key.pem"; then fail "the pull published a tampered file"; fi
[ -z "$(ls "$T/live2")" ] && pass "on a fresh server too: refused, nothing published" || fail "live2: $(ls "$T/live2")"
# the file's new sha256 written into releases.json: the signature no longer holds
node -e "const fs=require('fs'),c=require('crypto'),f=process.argv[1],d=JSON.parse(fs.readFileSync(f,'utf8')),p=JSON.parse(d.payload);
  p.files.nightwatch=c.createHash('sha256').update(fs.readFileSync(process.argv[2])).digest('hex'); d.payload=JSON.stringify(p);
  fs.writeFileSync(f,JSON.stringify(d,null,1)+'\n')" "$W/releases.json" "$W/nightwatch"
G -C "$W" commit -q -am "tampered releases.json"
if (cd "$W" && scripts/publish.sh); then fail "publish.sh pushed a forged releases.json"; fi
G -C "$W" push -q origin main
if pull "$W/release-key.pem"; then fail "the pull published a forged releases.json"; fi
[ "$(sha256sum "$T/live/nightwatch")" = "$LIVE_BEFORE" ] && pass "releases.json forged to match: refused (signature), live unchanged" || fail "live changed"
G -C "$W" reset -q --hard HEAD~2; G -C "$W" push -q -f origin main

step "5. an older signed release"
OLD=$(git -C "$W" rev-parse v0.4.2)
G -C "$W" push -q -f origin "$OLD:refs/heads/main"
if pull "$W/release-key.pem"; then fail "the pull published an older release"; fi
[ "$(cat "$T/live/VERSION")" = 0.4.3 ] && pass "refused, 0.4.3 stays live" || fail "live changed"

echo; echo "Rehearsal passed."
