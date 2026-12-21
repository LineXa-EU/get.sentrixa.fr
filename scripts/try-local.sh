#!/bin/bash
# Try NightWatch on this machine (WSL) with real containers, as a server owner would, before anything is released:
# what is committed here, released for real (scripts/release.sh, in a clone) but signed with a throwaway key (the command
# carries it, the app needs none), its image in a local registry, served at http://127.0.0.1:8099 instead of get.sentrixa.fr.
#   scripts/try-local.sh [--image IMAGE]   release A (VERSION + 0.0.1) of what is committed, served. IMAGE: the app to run
#                                          (default ghcr.io/linexa-eu/nightwatch:dev, the newest dev build), re-tagged A.
#                                          It must have the one-time login (SentriXaBackend c5bd1c0 on); one built here:
#                                          docker build -t nightwatch-local:app /root/linexa/SentriXaBackend, then --image nightwatch-local:app
#   scripts/try-local.sh next              release B (one more) of what is committed now, served in A's place: then test
#                                          `nightwatch-local update` (it brings the new command and compose file)
#   scripts/try-local.sh stop              stop serving, remove the registry, its images and the work folder
# Then, as the script says: install, setup, start, status, down, update, remove. The install is yours to remove
# (sudo nightwatch-local remove). Nothing leaves this machine; the real release key is not used.
set -euo pipefail
SRC="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)"
W="${NIGHTWATCH_TRY_DIR:-/tmp/nightwatch-local}"
REG=nightwatch-local-registry
export NIGHTWATCH_REGISTRY=localhost:5001/nightwatch NIGHTWATCH_GET_URL=http://127.0.0.1:8099 SENTRIXA_KEY="$W/key/release.key"
ok()  { echo "  ✓ $*"; }
die() { echo "  ✗ $*" >&2; exit 1; }
G() { git -c user.name="Local try" -c user.email=noreply@sentrixa.fr "$@"; }
bump() { local a b c; IFS=. read -r a b c < "$1"; echo "$a.$b.$((c + 1))"; }

serving() { [ -f "$W/http.pid" ] && kill -0 "$(cat "$W/http.pid")" 2>/dev/null; }
serve() {
  serving && return 0
  nohup python3 -m http.server 8099 --bind 127.0.0.1 --directory "$W/get" > "$W/http.log" 2>&1 & echo $! > "$W/http.pid"
  for _ in $(seq 20); do curl -fs -o /dev/null http://127.0.0.1:8099/VERSION && return 0; sleep 0.3; done
  die "could not serve $W/get on 127.0.0.1:8099 (in use? $W/http.log)"
}
# a release of the clone: its image re-tagged, release.sh, the files served as get.sentrixa.fr's server would (644)
release() {
  local v; v=$(bump "$W/repo/VERSION")
  docker tag "$(cat "$W/image")" "$NIGHTWATCH_REGISTRY:$v"
  docker push -q "$NIGHTWATCH_REGISTRY:$v" >/dev/null || die "could not push to the local registry"
  (cd "$W/repo" && NIGHTWATCH_NEW_HISTORY="${1:-}" scripts/release.sh "$v" --notes "Local try $v" >/dev/null) || die "release.sh refused $v (run it in $W/repo to see why)"
  mkdir -p "$W/get"
  for f in install.sh nightwatch docker-compose.yml VERSION SHA256SUMS releases.json; do install -m 644 "$W/repo/$f" "$W/get/$f"; done
  ok "release $v ($(cat "$W/image") as $NIGHTWATCH_REGISTRY:$v), served at $NIGHTWATCH_GET_URL"
}

case "${1:-}" in
  stop)
    serving && kill "$(cat "$W/http.pid")" || true
    docker rm -f "$REG" >/dev/null 2>&1 || true
    docker images --format '{{.Repository}}:{{.Tag}}' | grep "^$NIGHTWATCH_REGISTRY:" | xargs -r docker rmi >/dev/null 2>&1 || true
    rm -rf "$W"
    ok "stopped and removed. The test install, if any, stays: sudo nightwatch-local remove"
    ;;
  next)
    [ -d "$W/repo" ] || die "nothing prepared: scripts/try-local.sh first"
    # what is committed here now, on top of the clone (its throwaway key and releases stay)
    G -C "$W/repo" pull -q --no-rebase --no-edit origin "$(git -C "$SRC" rev-parse --abbrev-ref HEAD)" \
      || die "could not take what is committed here into $W/repo: scripts/try-local.sh stop, then start again"
    ok "what is committed here now ($(git -C "$SRC" rev-parse --short HEAD))"
    release; serve
    echo "  Now: sudo nightwatch-local update     (then: sudo nightwatch-local status)"
    ;;
  ""|--image)
    IMAGE=ghcr.io/linexa-eu/nightwatch:dev
    [ "${1:-}" = --image ] && { IMAGE="${2:?--image IMAGE}"; }
    for c in docker git node python3 curl; do command -v $c >/dev/null || die "$c is needed"; done
    serving && die "already prepared and served ($W): scripts/try-local.sh next, or stop"
    rm -rf "$W"; mkdir -p "$W/get"; echo "$IMAGE" > "$W/image"
    docker image inspect "$IMAGE" >/dev/null 2>&1 || docker pull -q "$IMAGE" >/dev/null || die "no image $IMAGE"
    docker rm -f "$REG" >/dev/null 2>&1 || true
    docker run -d --name "$REG" -p 127.0.0.1:5001:5000 registry:2 >/dev/null
    for _ in $(seq 20); do curl -fs http://127.0.0.1:5001/v2/ >/dev/null && break; sleep 0.5; done
    git clone -q "$SRC" "$W/repo"
    (cd "$W/repo" && SENTRIXA_KEY_DIR="$W/key" node scripts/release-key.js >/dev/null) && G -C "$W/repo" commit -q -am "Local try: a throwaway release key"
    ok "a clone of what is committed ($(git -C "$SRC" rev-parse --short HEAD)), with a throwaway release key"
    release 1; serve
    cat <<EOF

  Now, as a server owner (it is served in the background until scripts/try-local.sh stop), one command: it installs, sets up,
  starts, and shows the dashboard's address and a one-time login:
    curl -fsSL $NIGHTWATCH_GET_URL/install.sh | sudo NIGHTWATCH_DIR=/opt/nightwatch-local sh
  Then:
    sudo nightwatch-local status         # every install of this machine, with the banner
    sudo nightwatch-local password       # a new one-time password, shown once
    sudo nightwatch-local down           # asks which; sudo nightwatch-local start brings it back
  An update:  scripts/try-local.sh next, then sudo nightwatch-local update
  The end:    sudo nightwatch-local remove (asks its name), then scripts/try-local.sh stop
EOF
    ;;
  *) die "scripts/try-local.sh [--image IMAGE] | next | stop" ;;
esac
