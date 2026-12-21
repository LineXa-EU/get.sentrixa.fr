#!/bin/bash
# Releasing NightWatch from this repo. The files at the root (install.sh, nightwatch, docker-compose.yml) are the ones you edit;
# a release signs them as they are committed. get.sentrixa.fr serves only a signed release: an edit committed or pushed without
# one is refused there, and the release before stays live.
#
#   scripts/release.sh new X.Y.Z --notes "What changed" [--notes "…"] [--security]
#        a release of what is committed, locally: checks (a clean tree, a newer version, the key, the image X.Y.Z with the
#        password command), then release-key.pem written into nightwatch, VERSION, SHA256SUMS and releases.json signed,
#        committed as "Release X.Y.Z" and tagged vX.Y.Z. Nothing pushed.
#   scripts/release.sh publish
#        get.sentrixa.fr's checks on what is committed, then pushes main (the public repo LineXa-EU/get.sentrixa.fr; the
#        server publishes it within 5 minutes). Nothing pushed if a check fails.
#   scripts/release.sh try [--app DIR | --image IMAGE] | try next | try stop
#        before a release: what is committed, released for real in a clone with a test key (kept on this machine), its image in a local registry,
#        served at http://127.0.0.1:8099, to install it as an owner would. The dashboard: built at each release from its folder
#        as it is (default /root/linexa/SentriXaBackend, or --app DIR), or a given --image. next: one more release, with what is
#        committed here and the dashboard built again (an update); dashboard: just the new dashboard, built and run on the
#        test install, no release; live: the test install runs the dashboard's folder itself, changes seen on save (live
#        stop: off); stop: everything removed but the test install.
#   scripts/release.sh key
#        makes the signing key, once: ~/.sentrixa/release.key (never in a repo) and release-key.pem.
#
# Settings (environment): SENTRIXA_KEY the private key; NIGHTWATCH_REGISTRY and NIGHTWATCH_GET_URL another image and get address
# (try uses them); NIGHTWATCH_ALLOW_DIRTY=1 new with uncommitted changes (they are not part of the release).
set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")/.."
# the look of the nightwatch command: a heading, a spinner then ✓ (the output only when it fails), boxes
B=$'\e[1m'; GRN=$'\e[32m'; YEL=$'\e[33m'; RED=$'\e[31m'; CYN=$'\e[36m'; DIM=$'\e[2m'; R=$'\e[0m'
[ -t 1 ] || { B=; GRN=; YEL=; RED=; CYN=; DIM=; R=; }
if [[ "$(locale charmap 2>/dev/null)" == UTF-8 ]]; then BX=(─ │ ╭ ╮ ╰ ╯); SPIN='⠋⠙⠹⠸⠼⠴⠦⠧⠇⠏'; else BX=(- '|' + + + +); SPIN='|/-\'; fi
ok()    { echo "  ${GRN}✓${R} $*"; }
warn()  { echo "  ${YEL}!${R} $*"; }
die()   { echo "  ${RED}✗${R} $*" >&2; exit 1; }
title() { echo ""; echo "  ${B}${CYN}▸${R} ${B}$*${R}"; }
hint()  { echo "    ${DIM}$*${R}"; }
step() {
  local label="$1" log rc=0 pid i=0; shift; log=$(mktemp)
  if [ -t 1 ]; then
    "$@" > "$log" 2>&1 & pid=$!
    while kill -0 "$pid" 2>/dev/null; do printf '\r  %s%s%s %s' "$CYN" "${SPIN:$((i++ % ${#SPIN})):1}" "$R" "$label"; sleep 0.12; done
    wait "$pid" || rc=$?; printf '\r\e[K'
  else "$@" > "$log" 2>&1 || rc=$?; fi
  if [ "$rc" = 0 ]; then ok "$label"; else echo "  ${RED}✗${R} $label" >&2; sed 's/^/    /' "$log" | tail -25 >&2; fi
  rm -f "$log"; return "$rc"
}
box() {
  local c="$1" w=0 l t; shift
  for l in "$@"; do t=$(printf '%s' "$l" | sed 's/\x1b\[[0-9;]*m//g'); [ ${#t} -gt $w ] && w=${#t}; done
  rule() { printf "%$((w+2))s" "" | sed "s/ /${BX[0]}/g"; }
  echo "  $c${BX[2]}$(rule)${BX[3]}$R"
  for l in "$@"; do t=$(printf '%s' "$l" | sed 's/\x1b\[[0-9;]*m//g'); printf '  %s%s%s %s%*s %s%s%s\n' "$c" "${BX[1]}" "$R" "$l" $((w - ${#t})) "" "$c" "${BX[1]}" "$R"; done
  echo "  $c${BX[4]}$(rule)${BX[5]}$R"
}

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

  title "Release $VERSION"
  hint "image $REPO:$VERSION, downloaded from $GET"
  # the image: pushed by the dashboard's release. A registry on this machine (try) speaks http: --insecure
  case "$REPO" in localhost[:/]*|127.0.0.1[:/]*) INSECURE=--insecure ;; esac
  step "image $REPO:$VERSION on the registry" docker manifest inspect $INSECURE "$REPO:$VERSION" \
    || die "no image $REPO:$VERSION: release the dashboard first (SentriXaBackend), or check the name"
  # what the nightwatch command runs in it: account.js, the password (nightwatch password, the first start), SentriXaBackend c5bd1c0 on
  has_login() { local c rc=0; c=$(docker create "$REPO:$VERSION") || return 1
    docker cp "$c:/app/server/src/account.js" - >/dev/null || rc=1; docker rm "$c" >/dev/null 2>&1 || true; return $rc; }
  step "the password command the nightwatch command uses, in the image" has_login \
    || die "$REPO:$VERSION has no /app/server/src/account.js (the password command): a dashboard release from SentriXaBackend c5bd1c0 on is needed"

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
  ok "signed: releases.json ($VERSION, the versions before it, each file's sha256), with release-key.pem in nightwatch"
  # a public repo: your name, never your own e-mail
  git add -- "${OUT[@]}"
  git -c user.name="$(git config user.name || echo NightWatch)" -c user.email=noreply@sentrixa.fr commit -q -m "Release $VERSION" -- "${OUT[@]}"
  git tag "v$VERSION"
  trap - ERR
  ok "committed and tagged v$VERSION (locally, nothing pushed)"
  [ "$REPO" = "$IMAGE_DEFAULT" ] && [ "$GET" = "$GET_DEFAULT" ] || warn "not the real image or get address ($REPO, $GET): publish pushes it only with the same settings"
  echo ""
  box "$GRN" "${B}Release $VERSION is ready${R}" "" "  Last step  ${B}scripts/release.sh publish${R}" \
      "${DIM}It checks the release, then pushes; $GET takes it within 5 minutes.${R}"
}

cmd_publish() {
  local EMAIL=noreply@sentrixa.fr VERSION IMAGE EMBEDDED PUB BAD   # TMP: global, for the EXIT trap
  title "Publish"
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
  else warn "the released nightwatch ($VERSION) predates the key it carries: it checks releases through the app"; fi
  # 3. the real image and get address, unless the same settings as the release's
  [ "$IMAGE" = "$REPO" ] || die "nothing pushed: the release's image is $IMAGE, not $REPO (the same NIGHTWATCH_REGISTRY as its release?)"
  grep -qF "\${NIGHTWATCH_GET_URL:-$GET}" "$TMP/install.sh" || die "nothing pushed: install.sh does not download from $GET (the same NIGHTWATCH_GET_URL?)"
  ok "image $IMAGE:$VERSION, downloaded from $GET"
  # 4. not older than what is published, and only commits that carry no one's own e-mail (the repo is public)
  step "fetched origin" git fetch -q origin main || die "could not fetch origin (signed in to GitHub? gh auth status)"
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
  step "pushed main" git push -q origin main || die "the push failed (signed in to GitHub? gh auth status)"
  echo ""
  box "$GRN" "${B}Release $VERSION is published${R}" "" "  $GET serves it within 5 minutes." \
      "  Check  ${B}curl -fsS $GET/VERSION${R}" "${DIM}Installs see it within a day (a banner, one e-mail).${R}"
}

cmd_try() {
  local SRC W REG=nightwatch-local-registry IMAGE br
  SRC="$PWD"; W="${NIGHTWATCH_TRY_DIR:-/tmp/nightwatch-local}"
  # the test key and the last version: kept on this machine across try stop and try (not the real key), so a test install
  # always trusts the next local release and never sees an older version
  local K="${NIGHTWATCH_TRY_KEY_DIR:-$HOME/.sentrixa/try}"
  export NIGHTWATCH_REGISTRY=localhost:5001/nightwatch NIGHTWATCH_GET_URL=http://127.0.0.1:8099 SENTRIXA_KEY="$K/release.key"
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
  # the dashboard of this release: built now from the dashboard's folder, as it is (the default: every release has its code as
  # it is now, uncommitted changes included), or a given image ($W/image)
  release() {
    local v img app sha last; v=$(bump "$W/repo/VERSION")
    last=$(cat "$K/last-version" 2>/dev/null || true)
    if [ -n "$last" ] && [ "$(node scripts/releases.js cmp "$v" "$last")" != 1 ]; then
      v=$(echo "$last" > "$W/.last"; bump "$W/.last"); fi
    if [ -f "$W/app" ]; then
      app=$(cat "$W/app"); img=nightwatch-local:app
      sha=$(git -C "$app" rev-parse --short HEAD 2>/dev/null || echo local)
      [ -z "$(git -C "$app" status --porcelain 2>/dev/null)" ] || sha="$sha+changes"
      step "the dashboard built from $app ($sha)" docker build -q --build-arg VERSION="$v-$sha" -t "$img" "$app" \
        || die "the dashboard does not build (see above)"
    else img=$(cat "$W/image"); fi
    step "the app as $NIGHTWATCH_REGISTRY:$v" sh -c 'docker tag "$1" "$2" && docker push -q "$2"' _ "$img" "$NIGHTWATCH_REGISTRY:$v" \
      || die "could not push to the local registry"
    step "release $v signed (test key)" sh -c 'cd "$1" && NIGHTWATCH_NEW_HISTORY="$2" scripts/release.sh new "$3" --notes "Local try $3"' _ "$W/repo" "${1:+quiet}" "$v" \
      || die "the release of $v was refused (see above)"
    mkdir -p "$W/get"
    for f in "${OUT[@]}"; do install -m 644 "$W/repo/$f" "$W/get/$f"; done
    RELEASED=$v; echo "$v" > "$K/last-version"
  }
  case "${1:-}" in
    stop)
      serving && kill "$(cat "$W/http.pid")" || true
      docker rm -f "$REG" >/dev/null 2>&1 || true
      docker images --format '{{.Repository}}:{{.Tag}}' | grep "^$NIGHTWATCH_REGISTRY:" | xargs -r docker rmi >/dev/null 2>&1 || true
      rm -rf "$W"
      title "Local try: stopped"
      ok "the server, the registry, its images and $W removed"
      hint "The test install, if any, stays: sudo nightwatch-local remove" ;;
    live)
      # the test install runs the dashboard's folder itself: server/src and shared mounted read-only, the server restarted on
      # each save (node --watch); the screens rebuilt on each save into web/dist (vite build --watch, here), served from there.
      # COMPOSE_FILE in its .env adds docker-compose.live.yml, so every nightwatch-local command keeps it. live stop: back to
      # its image. A new npm package or migration: try dashboard (the image), or start (migrations run at start).
      local D="${NIGHTWATCH_TRY_INSTALL:-/opt/nightwatch-local}" app pid
      [ -f "$D/.env" ] && [ -x "$D/nightwatch" ] || die "no test install in $D: install it first (scripts/release.sh try, then the one command)"
      app=$(cat "$W/app" 2>/dev/null || echo "${NIGHTWATCH_APP_DIR:-/root/linexa/SentriXaBackend}"); app=$(readlink -f "$app")
      [ -f "$app/server/src/main.js" ] && [ -f "$app/web/package.json" ] || die "no dashboard folder in $app"
      if [ "${2:-}" = stop ]; then
        title "Local try: live off"
        [ -f "$D/.live-web.pid" ] && { kill -- "-$(cat "$D/.live-web.pid")" 2>/dev/null || kill "$(cat "$D/.live-web.pid")" 2>/dev/null || true; }
        rm -f "$D/.live-web.pid" "$D/docker-compose.live.yml"; sed -i '/^COMPOSE_FILE=/d' "$D/.env"
        ok "the screens' watcher stopped, the live files removed"
        "$D/nightwatch" start < /dev/null; exit 0
      fi
      [ -z "${2:-}" ] || die "scripts/release.sh try live | try live stop"
      title "Local try: live from $app"
      cat > "$D/docker-compose.live.yml" <<EOF
# scripts/release.sh try live: the dashboard's folder itself, read-only; the server restarts on each save. Off: try live stop
services:
  nightwatch:
    volumes:
      - $app/server/src:/app/server/src:ro
      - $app/shared:/app/shared:ro
      - $app/web/dist:/app/web/dist:ro
    entrypoint: ["sh", "-c", "cd /app/server && node src/migrate.js --wait && exec node --watch-path=src --watch-path=/app/shared src/main.js"]
EOF
      sed -i '/^COMPOSE_FILE=/d' "$D/.env"
      echo "COMPOSE_FILE=docker-compose.yml:$( [ -f "$D/docker-compose.override.yml" ] && echo docker-compose.override.yml: )docker-compose.live.yml" >> "$D/.env"
      ok "server code and screens mounted from $app (read-only)"
      pid=$(cat "$D/.live-web.pid" 2>/dev/null || true)
      if [ -z "$pid" ] || ! kill -0 "$pid" 2>/dev/null; then
        # its own session, nothing inherited: it outlives this script and holds none of its output open
        : > "$D/.live-web.log"
        (cd "$app" && exec setsid nohup npm run build --workspace web -- --watch < /dev/null > "$D/.live-web.log" 2>&1) &
        echo $! > "$D/.live-web.pid"
        live_built() { for _ in $(seq 120); do grep -q "built in" "$D/.live-web.log" && return 0
          grep -qi "error" "$D/.live-web.log" && return 1; sleep 1; done; return 1; }
        step "the screens built, and rebuilt on each save (vite build --watch)" live_built \
          || die "the screens did not build: $D/.live-web.log"
      else ok "the screens' watcher runs already"; fi
      "$D/nightwatch" start < /dev/null
      echo ""
      box "$GRN" "${B}Live: the dashboard runs from its folder${R}" "" \
          "  Server code  save a file: it restarts in a second" \
          "  Screens      save a file: reload the page (Ctrl+F5)" "" \
          "${DIM}Off: scripts/release.sh try live stop. A new package or migration: try dashboard.${R}"
      ;;
    dashboard)
      # just the new dashboard, no release: built from its folder, tagged as the image the test install runs, and that install
      # restarted on it. Its data, login and password stay; its version number too (the dashboard's own shows the commit).
      local D="${NIGHTWATCH_TRY_INSTALL:-/opt/nightwatch-local}" app img ver sha
      [ -f "$D/.env" ] && [ -x "$D/nightwatch" ] || die "no test install in $D: install it first (scripts/release.sh try, then the one command)"
      app=$(cat "$W/app" 2>/dev/null || echo "${NIGHTWATCH_APP_DIR:-/root/linexa/SentriXaBackend}")
      [ -f "$app/Dockerfile" ] || die "no dashboard to build in $app"
      ver=$(sed -n 's/^NIGHTWATCH_VERSION=//p' "$D/.env" | tail -1)
      img=$(sed -n 's/^NIGHTWATCH_IMAGE=//p' "$D/.env" | tail -1)
      [ -n "$img" ] || img=$(sed -n 's|^ *image: ${NIGHTWATCH_IMAGE:-\([^}]*\)}.*|\1|p' "$D/docker-compose.yml" | head -1)
      [ -n "$ver" ] && [ -n "$img" ] || die "could not read which image $D runs"
      sha=$(git -C "$app" rev-parse --short HEAD 2>/dev/null || echo local)
      [ -z "$(git -C "$app" status --porcelain 2>/dev/null)" ] || sha="$sha+changes"
      title "Local try: the new dashboard ($sha), no release"
      step "the dashboard built from $app ($sha)" docker build -q --build-arg VERSION="$ver-$sha" -t "$img:$ver" "$app" \
        || die "the dashboard does not build (see above)"
      "$D/nightwatch" start < /dev/null ;;
    next)
      [ -d "$W/repo" ] || die "nothing prepared: scripts/release.sh try first"
      # next --image IMAGE: that image from now on; next --app DIR: built from DIR from now on
      case "${2:-}" in
        --image) echo "${3:?--image IMAGE}" > "$W/image"; rm -f "$W/app" ;;
        --app) readlink -f "${3:?--app DIR}" > "$W/app" ;;
        "") ;; *) die "scripts/release.sh try next [--image IMAGE | --app DIR]" ;; esac
      # what is committed here now, into the clone; its own releases (VERSION, the signed history) stay
      br=$(git rev-parse --abbrev-ref HEAD)
      title "Local try: one more release"
      G -C "$W/repo" fetch -q origin "$br"
      git -C "$W/repo" ls-tree -r --name-only FETCH_HEAD | grep -vxE 'releases.json|release-key.pem|VERSION|SHA256SUMS' \
        | (cd "$W/repo" && xargs git checkout FETCH_HEAD --)
      G -C "$W/repo" commit -q -am "Local try: what is committed at $(git rev-parse --short HEAD)" || true
      ok "what is committed here now ($(git rev-parse --short HEAD))"
      release; serve; ok "served at $NIGHTWATCH_GET_URL"
      echo ""
      box "$GRN" "${B}Release $RELEASED is served${R}" "" "  Now  ${B}sudo nightwatch-local update${R}" ;;
    ""|--image|--app)
      IMAGE=""; APP="${NIGHTWATCH_APP_DIR:-/root/linexa/SentriXaBackend}"
      [ "${1:-}" = --image ] && IMAGE="${2:?--image IMAGE}"
      [ "${1:-}" = --app ] && APP="${2:?--app DIR}"
      for c in docker git node python3 curl; do command -v $c >/dev/null || die "$c is needed"; done
      serving && die "already prepared and served ($W): scripts/release.sh try next, or try stop"
      if [ -n "$IMAGE" ]; then
        docker image inspect "$IMAGE" >/dev/null 2>&1 || docker pull -q "$IMAGE" >/dev/null || die "no image $IMAGE"
      else [ -f "$APP/Dockerfile" ] || die "no dashboard to build in $APP (--app DIR, or --image IMAGE)"; fi
      rm -rf "$W"; mkdir -p "$W/get"
      if [ -n "$IMAGE" ]; then echo "$IMAGE" > "$W/image"; else readlink -f "$APP" > "$W/app"; fi
      title "Local try"
      hint "what is committed here, released for real with the test key, on this machine only"
      docker rm -f "$REG" >/dev/null 2>&1 || true
      step "a registry on 127.0.0.1:5001" sh -c 'docker run -d --name "$1" -p 127.0.0.1:5001:5000 registry:2 >/dev/null &&
        for _ in $(seq 20); do curl -fs http://127.0.0.1:5001/v2/ >/dev/null && exit 0; sleep 0.5; done; exit 1' _ "$REG" || die "could not start the registry"
      git clone -q "$SRC" "$W/repo"
      if [ -f "$K/release.key" ] && [ -f "$K/release-key.pem" ]; then cp "$K/release-key.pem" "$W/repo/release-key.pem"
      else (cd "$W/repo" && SENTRIXA_KEY_DIR="$K" node scripts/releases.js keygen >/dev/null) && cp "$W/repo/release-key.pem" "$K/release-key.pem"; fi
      G -C "$W/repo" commit -q -am "Local try: the test release key"
      ok "a clone of what is committed ($(git rev-parse --short HEAD)), with the test key of this machine ($K)"
      release 1; serve; ok "served at $NIGHTWATCH_GET_URL (in the background, until try stop)"
      echo ""
      box "$GRN" "${B}Release $RELEASED is served: install it as an owner would${R}" "" \
          "  ${B}curl -fsSL $NIGHTWATCH_GET_URL/install.sh | sudo NIGHTWATCH_DIR=/opt/nightwatch-local sh${R}" "" \
          "  Then    sudo nightwatch-local status | password | stop | start | help" \
          "  Update  scripts/release.sh try next, then sudo nightwatch-local update" \
          "  End     sudo nightwatch-local remove, then scripts/release.sh try stop"
      ;;
    *) die "scripts/release.sh try [--app DIR | --image IMAGE] | try next [--app DIR | --image IMAGE] | try dashboard | try live [stop] | try stop" ;;
  esac
}

case "${1:-}" in
  new)     shift; cmd_new "$@" ;;
  publish) cmd_publish ;;
  try)     shift; cmd_try "$@" ;;
  key)     node scripts/releases.js keygen ;;
  *) sed -n '2,/^set -euo/p' "$0" | sed '$d' | sed 's/^# \{0,1\}//'; exit 1 ;;
esac
