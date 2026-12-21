#!/bin/bash
# Releasing NightWatch from this repo. The files at the root (install.sh, nightwatch, docker-compose.yml) are the ones you edit;
# a release signs them as they are committed. get.sentrixa.fr serves only a signed release: an edit committed or pushed without
# one is refused there, and the release before stays live.
#
#   scripts/release.sh new X.Y.Z --notes "What changed" [--notes "…"] [--security]
#        a release of what is committed, locally: checks (a clean tree, a newer version, the key, the image X.Y.Z with the
#        one-time login), then release-key.pem written into nightwatch, VERSION, SHA256SUMS and releases.json signed,
#        committed as "Release X.Y.Z" and tagged vX.Y.Z. Nothing pushed.
#   scripts/release.sh publish
#        get.sentrixa.fr's checks on what is committed, then pushes main (the public repo LineXa-EU/get.sentrixa.fr; the
#        server publishes it within 5 minutes). Nothing pushed if a check fails.
#   scripts/release.sh try [--image IMAGE] | try next | try stop
#        before a release: what is committed, released for real in a clone with a throwaway key, its image in a local registry,
#        served at http://127.0.0.1:8099, to install it as an owner would. IMAGE: the app to run (default the newest dev build);
#        one built here: docker build -t nightwatch-local:app /root/linexa/SentriXaBackend. next: one more release (an update);
#        stop: everything removed but the test install (sudo nightwatch-local remove).
#   scripts/release.sh key
#        makes the signing key, once: ~/.sentrixa/release.key (never in a repo) and release-key.pem.
#
# Settings (environment): SENTRIXA_KEY the private key; NIGHTWATCH_REGISTRY and NIGHTWATCH_GET_URL another image and get address
# (try uses them); NIGHTWATCH_ALLOW_DIRTY=1 new with uncommitted changes (they are not part of the release).
set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")/.."
ok()  { echo "  ✓ $*"; }
die() { echo "  ✗ $*" >&2; exit 1; }

IMAGE_DEFAULT=ghcr.io/linexa-eu/nightwatch
GET_DEFAULT=https://get.sentrixa.fr
OUT=(install.sh nightwatch docker-compose.yml VERSION SHA256SUMS releases.json)   # the release
REPO="${NIGHTWATCH_REGISTRY:-$IMAGE_DEFAULT}"; REPO="${REPO%/}"
GET="${NIGHTWATCH_GET_URL:-$GET_DEFAULT}"; GET="${GET%/}"

cmd_new() {
  local VERSION="${1:-}" NOTES=() SECURITY="" CURRENT INSECURE="" C HAS; shift || true
  while [ $# -gt 0 ]; do case "$1" in
    --notes) [ $# -ge 2 ] || die "--notes needs a text"; NOTES+=(--notes "$2"); shift 2 ;;
    --security) SECURITY=--security; shift ;;
    *) die "unknown option: $1" ;;
  esac; done
  [[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "usage: scripts/release.sh new X.Y.Z --notes \"what changed\" [--security]"
  [ ${#NOTES[@]} -gt 0 ] || die "say what changed: --notes \"…\" (shown to clients)"
  CURRENT=$(cat VERSION 2>/dev/null || echo 0.0.0)
  [ "$(node scripts/releases.js cmp "$VERSION" "$CURRENT")" = 1 ] || die "$VERSION is not newer than $CURRENT"
  [ -z "$(git status --porcelain)" ] || [ -n "${NIGHTWATCH_ALLOW_DIRTY:-}" ] || die "commit your changes first (the release is what is committed)"
  [ -f "${SENTRIXA_KEY:-$HOME/.sentrixa/release.key}" ] || die "no signing key: scripts/release.sh key (once)"
  git rev-parse -q --verify "refs/tags/v$VERSION" >/dev/null && die "the tag v$VERSION exists already"

  echo "Release $VERSION ($REPO:$VERSION, downloaded from $GET)"
  # the image: pushed by the dashboard's release. A registry on this machine (try) speaks http: --insecure
  case "$REPO" in localhost[:/]*|127.0.0.1[:/]*) INSECURE=--insecure ;; esac
  docker manifest inspect $INSECURE "$REPO:$VERSION" >/dev/null 2>&1 \
    || die "no image $REPO:$VERSION: release the dashboard first (SentriXaBackend), or check the name (docker manifest inspect $REPO:$VERSION)"
  ok "image $REPO:$VERSION exists"
  # what the nightwatch command runs in it: the one-time login (nightwatch password, the first start), SentriXaBackend c5bd1c0 on
  C=$(docker create "$REPO:$VERSION" 2>/dev/null) || die "could not pull $REPO:$VERSION to look inside it"
  docker cp "$C:/app/server/src/account.js" - >/dev/null 2>&1 && HAS=1 || HAS=""
  docker rm "$C" >/dev/null 2>&1 || true
  [ -n "$HAS" ] || die "$REPO:$VERSION has no /app/server/src/account.js (the one-time login): a dashboard release from SentriXaBackend c5bd1c0 on is needed"
  ok "it has the one-time login the command uses"

  # from here on the root files change: put them back as committed if anything fails
  trap 'echo "  ✗ stopped: the files are put back as they were committed" >&2; git checkout -q HEAD -- "${OUT[@]}" 2>/dev/null || true' ERR
  # another image or get address (try): filled in
  sed -i -e "s|$IMAGE_DEFAULT|$REPO|g" -e "s|$GET_DEFAULT|$GET|g" install.sh nightwatch docker-compose.yml
  node scripts/releases.js embed-key nightwatch      # the key the command checks releases with: release-key.pem
  echo "$VERSION" > VERSION
  chmod 755 install.sh nightwatch; chmod 644 docker-compose.yml VERSION
  sha256sum docker-compose.yml nightwatch install.sh VERSION > SHA256SUMS
  node scripts/releases.js sign --dir . --version "$VERSION" --image "$REPO" $SECURITY "${NOTES[@]}"
  node scripts/releases.js verify --dir . >/dev/null
  # a public repo: your name, never your own e-mail
  git add -- "${OUT[@]}"
  git -c user.name="$(git config user.name || echo NightWatch)" -c user.email=noreply@sentrixa.fr commit -q -m "Release $VERSION" -- "${OUT[@]}"
  git tag "v$VERSION"
  trap - ERR
  ok "committed and tagged v$VERSION (locally)"
  [ "$REPO" = "$IMAGE_DEFAULT" ] && [ "$GET" = "$GET_DEFAULT" ] || echo "  ! not the real image or get address ($REPO, $GET): publish pushes it only with the same settings"
  echo ""
  echo "  Last step: scripts/release.sh publish (checks it, pushes main; $GET takes it within 5 minutes)."
}

cmd_publish() {
  local EMAIL=noreply@sentrixa.fr VERSION IMAGE EMBEDDED PUB BAD   # TMP: global, for the EXIT trap
  [ "$(git rev-parse --abbrev-ref HEAD)" = main ] || die "not on main"
  TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
  # 1. what is committed: the release as signed (an edit committed after it, without a new release, is refused here)
  git archive HEAD | tar -x -C "$TMP"
  read -r VERSION IMAGE < <(node scripts/releases.js verify --dir "$TMP" --key "$TMP/release-key.pem") \
    || die "nothing pushed: what is committed is not a signed release (edits since the last one? scripts/release.sh new)"
  ok "release $VERSION, signed, every file as signed"
  # 2. the released command checks the next releases with release-key.pem (the key it carries)
  if EMBEDDED=$(node scripts/releases.js embedded-key "$TMP/nightwatch" 2>/dev/null); then
    [ "$EMBEDDED" = "$(tr -d '\r' < "$TMP/release-key.pem" | sed '/^$/d')" ] \
      || die "nothing pushed: the released nightwatch carries another key than release-key.pem"
    ok "the released nightwatch carries release-key.pem"
  else echo "  ! the released nightwatch ($VERSION) predates the key it carries: it checks releases through the app"; fi
  # 3. the real image and get address, unless the same settings as the release's
  [ "$IMAGE" = "$REPO" ] || die "nothing pushed: the release's image is $IMAGE, not $REPO (the same NIGHTWATCH_REGISTRY as its release?)"
  grep -qF "\${NIGHTWATCH_GET_URL:-$GET}" "$TMP/install.sh" || die "nothing pushed: install.sh does not download from $GET (the same NIGHTWATCH_GET_URL?)"
  ok "image $IMAGE:$VERSION, downloaded from $GET"
  # 4. not older than what is published, and only commits that carry no one's own e-mail (the repo is public)
  git fetch -q origin main 2>/dev/null || die "could not fetch origin (signed in to GitHub? gh auth status)"
  if PUB=$(git show origin/main:releases.json 2>/dev/null > "$TMP/.published.json" && node -e "
      const r=require('./scripts/releases');
      process.stdout.write(r.verify(require(process.argv[1]), require('fs').readFileSync(process.argv[2],'utf8')).latest)" \
      "$TMP/.published.json" "$TMP/release-key.pem" 2>/dev/null); then
    [ "$(node scripts/releases.js cmp "$VERSION" "$PUB")" -ge 0 ] || die "nothing pushed: $VERSION is older than the published $PUB"
  fi
  git merge-base --is-ancestor origin/main HEAD || die "nothing pushed: origin/main has commits that main does not (git pull first)"
  BAD=$(git log --format='%h %ae %ce' origin/main..HEAD | awk -v e="$EMAIL" '$2!=e || $3!=e')
  [ -z "$BAD" ] || die "nothing pushed: commits not by $EMAIL (this repo is public): $(echo $BAD)"
  if [ -z "$(git log --oneline origin/main..HEAD)" ]; then ok "already published: origin/main is this release ($VERSION)"; exit 0; fi
  git push -q origin main || die "the push failed (signed in to GitHub? gh auth status)"
  ok "pushed $VERSION: $GET publishes it within 5 minutes (check: curl -fsS $GET/VERSION)"
}

cmd_try() {
  local SRC W REG=nightwatch-local-registry IMAGE br
  SRC="$PWD"; W="${NIGHTWATCH_TRY_DIR:-/tmp/nightwatch-local}"
  export NIGHTWATCH_REGISTRY=localhost:5001/nightwatch NIGHTWATCH_GET_URL=http://127.0.0.1:8099 SENTRIXA_KEY="$W/key/release.key"
  G() { git -c user.name="Local try" -c user.email=noreply@sentrixa.fr "$@"; }
  bump() { local a b c; IFS=. read -r a b c < "$1"; echo "$a.$b.$((c + 1))"; }
  serving() { [ -f "$W/http.pid" ] && kill -0 "$(cat "$W/http.pid")" 2>/dev/null; }
  serve() {
    serving && return 0
    nohup python3 -m http.server 8099 --bind 127.0.0.1 --directory "$W/get" > "$W/http.log" 2>&1 & echo $! > "$W/http.pid"
    for _ in $(seq 20); do curl -fs -o /dev/null http://127.0.0.1:8099/VERSION && return 0; sleep 0.3; done
    die "could not serve $W/get on 127.0.0.1:8099 (in use? $W/http.log)"
  }
  # a release in the clone: its image re-tagged, `new`, the files served as get.sentrixa.fr's server would (644)
  release() {
    local v; v=$(bump "$W/repo/VERSION")
    docker tag "$(cat "$W/image")" "$NIGHTWATCH_REGISTRY:$v"
    docker push -q "$NIGHTWATCH_REGISTRY:$v" >/dev/null || die "could not push to the local registry"
    (cd "$W/repo" && NIGHTWATCH_NEW_HISTORY="${1:+quiet}" scripts/release.sh new "$v" --notes "Local try $v" >/dev/null) \
      || die "the release of $v was refused (run scripts/release.sh new $v --notes x in $W/repo to see why)"
    mkdir -p "$W/get"
    for f in "${OUT[@]}"; do install -m 644 "$W/repo/$f" "$W/get/$f"; done
    ok "release $v ($(cat "$W/image") as $NIGHTWATCH_REGISTRY:$v), served at $NIGHTWATCH_GET_URL"
  }
  case "${1:-}" in
    stop)
      serving && kill "$(cat "$W/http.pid")" || true
      docker rm -f "$REG" >/dev/null 2>&1 || true
      docker images --format '{{.Repository}}:{{.Tag}}' | grep "^$NIGHTWATCH_REGISTRY:" | xargs -r docker rmi >/dev/null 2>&1 || true
      rm -rf "$W"
      ok "stopped and removed. The test install, if any, stays: sudo nightwatch-local remove" ;;
    next)
      [ -d "$W/repo" ] || die "nothing prepared: scripts/release.sh try first"
      # what is committed here now, into the clone; its own releases (VERSION, the signed history) and throwaway key stay
      br=$(git rev-parse --abbrev-ref HEAD)
      G -C "$W/repo" fetch -q origin "$br"
      git -C "$W/repo" ls-tree -r --name-only FETCH_HEAD | grep -vxE 'releases.json|release-key.pem|VERSION|SHA256SUMS' \
        | (cd "$W/repo" && xargs git checkout FETCH_HEAD --)
      G -C "$W/repo" commit -q -am "Local try: what is committed at $(git rev-parse --short HEAD)" || true
      ok "what is committed here now ($(git rev-parse --short HEAD))"
      release; serve
      echo "  Now: sudo nightwatch-local update     (then: sudo nightwatch-local status)" ;;
    ""|--image)
      IMAGE=ghcr.io/linexa-eu/nightwatch:dev
      [ "${1:-}" = --image ] && IMAGE="${2:?--image IMAGE}"
      for c in docker git node python3 curl; do command -v $c >/dev/null || die "$c is needed"; done
      serving && die "already prepared and served ($W): scripts/release.sh try next, or try stop"
      rm -rf "$W"; mkdir -p "$W/get"; echo "$IMAGE" > "$W/image"
      docker image inspect "$IMAGE" >/dev/null 2>&1 || docker pull -q "$IMAGE" >/dev/null || die "no image $IMAGE"
      docker rm -f "$REG" >/dev/null 2>&1 || true
      docker run -d --name "$REG" -p 127.0.0.1:5001:5000 registry:2 >/dev/null
      for _ in $(seq 20); do curl -fs http://127.0.0.1:5001/v2/ >/dev/null && break; sleep 0.5; done
      git clone -q "$SRC" "$W/repo"
      (cd "$W/repo" && SENTRIXA_KEY_DIR="$W/key" node scripts/releases.js keygen >/dev/null) && G -C "$W/repo" commit -q -am "Local try: a throwaway release key"
      ok "a clone of what is committed ($(git rev-parse --short HEAD)), with a throwaway release key"
      release 1; serve
      cat <<EOF

  Now, as a server owner (served in the background until scripts/release.sh try stop), one command: it installs, sets up,
  starts, and shows the dashboard's address and a one-time login:
    curl -fsSL $NIGHTWATCH_GET_URL/install.sh | sudo NIGHTWATCH_DIR=/opt/nightwatch-local sh
  Then:   sudo nightwatch-local status | password | stop | start | down | help
  Update: scripts/release.sh try next, then sudo nightwatch-local update
  End:    sudo nightwatch-local remove (asks its name), then scripts/release.sh try stop
EOF
      ;;
    *) die "scripts/release.sh try [--image IMAGE] | try next | try stop" ;;
  esac
}

case "${1:-}" in
  new)     shift; cmd_new "$@" ;;
  publish) cmd_publish ;;
  try)     shift; cmd_try "$@" ;;
  key)     node scripts/releases.js keygen ;;
  *) sed -n '2,/^set -euo/p' "$0" | sed '$d' | sed 's/^# \{0,1\}//'; exit 1 ;;
esac
