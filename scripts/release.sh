#!/bin/bash
# Publishing this repo's files: install.sh, nightwatch, docker-compose.yml (at the root: the ones you edit). The app is released
# on its own, by its project (its image on ghcr.io): installs take its newest version from there, nothing to do here.
#
#   scripts/release.sh tool
#        once: a copy of this script and of what it runs, in ~/.sentrixa/tool, and the command sentrixa-publish. It publishes, so
#        that nothing pulled from GitHub runs before you read it; publish keeps the copy up to date with what you confirmed.
#   sentrixa-publish   (scripts/release.sh publish hands over to it)
#        commit, then this, instead of git push: signs the files if they changed, and pushes main (the public repo
#        LineXa-EU/get.sentrixa.fr; then git pull on its server). They run as root on clients' servers, so
#        get.sentrixa.fr serves only what our key signed: a plain git push changes nothing there. Before it signs, it shows every
#        change since the last signed release and who made it, and asks you to type the version: in a terminal only.
#   scripts/release.sh sign
#        the first half only, nothing pushed: the next number in VERSION, SHA256SUMS, releases.json, committed.
#   scripts/release.sh try | try stop
#        before publishing: the files as they are, committed or not, signed with a test key (kept on this machine) and served at
#        http://127.0.0.1:8099, to install it as an owner would, with the app's newest version from ghcr.io. After a change:
#        try again, then update the test install. stop: no longer served.
#   scripts/release.sh key
#        makes the signing key, once: ~/.sentrixa/release.key (never in a repo) and release-key.pem.
#
# Settings (environment): SENTRIXA_KEY the private key; NIGHTWATCH_REGISTRY and NIGHTWATCH_GET_URL another image and get address
# (try uses them); NIGHTWATCH_VERSION_NEXT the number to sign (try).
set -euo pipefail
# TOOL: where this script runs from. The repo, or the trusted copy in ~/.sentrixa/tool (scripts/release.sh tool), which publishes:
# what someone pushed to GitHub is in the repo after a git pull, and must be read before any of it runs next to the signing key.
TOOL=$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd); TRUSTED="$HOME/.sentrixa/tool"; TOOL_FILES=(scripts/release.sh scripts/releases.js release-key.pem nightwatch)
if [ "$TOOL" = "$(readlink -f "$TRUSTED")" ]; then cd "$(cat "$TOOL/repo")"; else cd "$TOOL"; fi
trusted() { [ "$TOOL" = "$(readlink -f "$TRUSTED")" ]; }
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

# the app's newest version on its registry: the nightwatch command's own function (in the trusted copy: that of its own nightwatch)
eval "$(sed -n '/^app_latest() {/,/^}/p' "$TOOL/nightwatch")"
# the number in file $1: X.Y.Z and nothing else (bash would run what hides in a number it counts with)
number() { local v; v=$(head -c 40 "$1" | tr -d '\0'); [[ "$v" =~ ^(0|[1-9][0-9]{0,6})\.(0|[1-9][0-9]{0,6})\.(0|[1-9][0-9]{0,6})$ ]] || die "$1 is not a version (X.Y.Z): nothing done"; echo "$v"; }
bump() { local v; v=$(number "$1") || exit 1; echo "${v%.*}.$((${v##*.} + 1))"; }

# where try keeps its test key and its work: private to this user (never in /tmp, where another user could own it first)
TRY_KEYS="${NIGHTWATCH_TRY_KEY_DIR:-$HOME/.sentrixa/try}"

# text of a diff or a commit, safe to show: escape codes, carriage returns and text-direction characters made visible, so
# nothing can hide itself from the reader
visible() { LC_ALL=C sed -e 's/\x1b/^[/g' -e 's/\r/^M/g' -e 's/\x08/^H/g' -e 's/\xe2\x80[\xaa-\xae]/<BIDI>/g' -e 's/\xe2\x81[\xa6-\xa9]/<BIDI>/g'; }

# the changes from $1 to $2 in the paths after them
show_diff() {
  local from="$1" to="$2"; shift 2
  echo ""; echo "  ${B}Changes${R}"
  git --no-pager diff --no-color --text --no-ext-diff --no-textconv "$from" "$to" -- "$@" | visible \
    | sed -e "s/^+.*/$GRN&$R/" -e "s/^-.*/$RED&$R/" -e 's/^/    /'
  echo ""; git --no-pager diff --stat --no-color --text --no-ext-diff "$from" "$to" -- "$@" | visible | sed 's/^/   /'
}

# before the real key signs: everything that changed since the last release it signed, with who committed it, then the version
# typed by hand. A commit someone else pushed to GitHub is in the next release otherwise, and runs as root on every server.
review() {
  local VERSION="$1" KEY="$2" T c rel best="" base="" line a P=(. ':(exclude)docs' ':(exclude)README.md' ':(exclude)releases.json' ':(exclude)SHA256SUMS')
  T=$(mktemp -d)
  openssl pkey -in "$KEY" -pubout > "$T/pub.pem" 2>/dev/null || { rm -rf "$T"; die "can't read the signing key"; }
  # the newest release signed by this very key (not by the release-key.pem of the repo), at the first commit that has it: a
  # later commit that only touches releases.json does not move the start of what is shown
  for c in $(git log --topo-order --full-history --reverse --format=%H HEAD -- releases.json); do
    mkdir "$T/$c"; git archive "$c" -- "${OUT[@]}" 2>/dev/null | tar -x -C "$T/$c" 2>/dev/null || continue
    rel=$(node "$TOOL/scripts/releases.js" verify --dir "$T/$c" --key "$T/pub.pem" 2>/dev/null) || continue
    rel="${rel%% *}"
    if [ -z "$best" ] || [ "$(node "$TOOL/scripts/releases.js" cmp "$rel" "$best")" = 1 ]; then best="$rel"; base="$c"; fi
  done
  rm -rf "$T"
  title "Read this before you sign $VERSION"
  if [ -n "$base" ]; then hint "what changed since $best, the last release signed with this key ($(git rev-parse --short "$base"))"
  else warn "no release signed with this key yet: everything is shown"; base=$(git hash-object -t tree /dev/null); fi
  echo ""; echo "  ${B}Commits${R}"
  if [ "$(git cat-file -t "$base" 2>/dev/null)" = commit ]; then a="$base..HEAD"; else a=HEAD; fi
  git log --format='%h' "$a" -- "${P[@]}" | while read -r c; do
    line=$(git show -s --date=short --format='%h  %ad  %an <%ae>  %s' "$c" | visible)
    if git merge-base --is-ancestor "$c" origin/main 2>/dev/null; then echo "    $line  ${YEL}(on GitHub already: is it yours?)${R}"; else echo "    $line"; fi
  done
  show_diff "$base" HEAD "${P[@]}"
  echo ""; warn "These files run as root on every server. Sign only if you know every change above."
  { : < /dev/tty; } 2>/dev/null || die "not signed: run it yourself in a terminal (it asks you to type the version)"
  printf '  Type %s to sign it, anything else to stop: ' "${B}$VERSION${R}" > /dev/tty
  read -r a < /dev/tty || a=""
  [ "$a" = "$VERSION" ] || die "not signed, nothing changed"
  REVIEWED=yes
}
REVIEWED=""

# the trusted copy, from what is committed: made once by hand, then by publish, from what was read and confirmed
install_tool() {
  local f N="$TRUSTED.new"
  mkdir -p "$HOME/.sentrixa"; chmod 700 "$HOME/.sentrixa"; mkdir -p "$N/scripts"; chmod 700 "$N"
  for f in "${TOOL_FILES[@]}"; do git show "HEAD:$f" > "$N/$f"; done
  pwd > "$N/repo"; chmod 755 "$N/scripts/release.sh"
  mkdir -p "$TRUSTED/scripts"; chmod 700 "$TRUSTED"
  for f in "${TOOL_FILES[@]}" repo; do mv -f "$N/$f" "$TRUSTED/$f"; done
  rmdir "$N/scripts" "$N"
}
cmd_tool() {
  [ ! -e "$TRUSTED" ] || die "$TRUSTED is there already: sentrixa-publish keeps it up to date"
  [ -z "$(git status --porcelain)" ] || die "commit your changes first (the copy is made of what is committed)"
  install_tool; ok "the trusted copy: $TRUSTED ($(git rev-parse --short HEAD))"
  local L="${SENTRIXA_BIN:-/usr/local/bin}/sentrixa-publish"
  if [ -e "$L" ] || [ -L "$L" ]; then warn "$L is there already: left as it is"
  elif ln -s "$TRUSTED/scripts/release.sh" "$L" 2>/dev/null; then ok "publish with: sentrixa-publish"
  else hint "publish with: $TRUSTED/scripts/release.sh publish"; fi
}

cmd_sign() {
  local VERSION="${NIGHTWATCH_VERSION_NEXT:-}" APP
  # signing with anything else than try's test key: from the trusted copy only
  local KEY="${SENTRIXA_KEY:-$HOME/.sentrixa/release.key}" TEST=""
  [ "$(readlink -f "$KEY")" != "$(readlink -f "$TRY_KEYS/release.key")" ] || TEST=yes
  [ -n "$TEST" ] || trusted || die "sign with the trusted copy: sentrixa-publish (once before: scripts/release.sh tool)"
  if [ -n "$VERSION" ]; then [[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "NIGHTWATCH_VERSION_NEXT: X.Y.Z"; else VERSION=$(bump VERSION) || exit 1; fi
  [ "$(node "$TOOL/scripts/releases.js" cmp "$VERSION" "$(number VERSION)")" = 1 ] || die "$VERSION is not newer than $(number VERSION)"
  [ -z "$(git status --porcelain)" ] || die "commit your changes first (what is signed is what is committed)"
  [ -f "${SENTRIXA_KEY:-$HOME/.sentrixa/release.key}" ] || die "no signing key: scripts/release.sh key (once)"

  title "Sign the files ($VERSION)"
  # an install with these files takes the app's newest version: it must have what the nightwatch command runs in it, account.js
  # (the password: nightwatch password, the first start)
  APP=$(app_latest "$REPO") || die "could not read the app's versions on $REPO"
  has_login() { local c rc=0; c=$(docker create "$REPO:$APP") || return 1
    docker cp "$c:/app/server/src/account.js" - >/dev/null || rc=1; docker rm "$c" >/dev/null 2>&1 || true; return $rc; }
  step "these files work with the newest dashboard, $APP (found on the registry)" has_login \
    || die "$REPO:$APP does not have the password command (account.js) these files need: release a newer app first"

  # the test key of try signs nothing that installs elsewhere accept; any other key: read and confirmed by hand
  [ -n "$TEST" ] || review "$VERSION" "$KEY"

  # from here on the root files change: put them back as committed if anything fails
  trap 'echo "  ✗ stopped: the files are put back as they were committed" >&2; git checkout -q HEAD -- "${OUT[@]}" 2>/dev/null || true' ERR
  # another image or get address (try): filled in
  sed -i -e "s|$IMAGE_DEFAULT|$REPO|g" -e "s|$GET_DEFAULT|$GET|g" install.sh nightwatch docker-compose.yml
  node "$TOOL/scripts/releases.js" embed-key nightwatch      # the key the command checks the files with: release-key.pem
  echo "$VERSION" > VERSION
  sed -i "s|^RELEASE=\"[^\"]*\"|RELEASE=\"$VERSION\"|" install.sh nightwatch     # said in the files too
  [ "$(grep -c "^RELEASE=\"$VERSION\"" install.sh nightwatch | grep -c ':1$')" = 2 ] || { echo "no RELEASE line in install.sh or nightwatch" >&2; false; }
  chmod 755 install.sh nightwatch; chmod 644 docker-compose.yml VERSION
  sha256sum docker-compose.yml nightwatch install.sh VERSION > SHA256SUMS
  node "$TOOL/scripts/releases.js" sign --dir . --version "$VERSION" --app "$APP" --image "$REPO" >/dev/null
  node "$TOOL/scripts/releases.js" verify --dir . >/dev/null
  # a public repo: your name, never your own e-mail
  git add -- "${OUT[@]}"
  git -c user.name="$(git config user.name || echo NightWatch)" -c user.email=noreply@sentrixa.fr commit -q -m "Release $VERSION" -- "${OUT[@]}"
  trap - ERR
  ok "signed and committed: $VERSION"
}

cmd_publish() {
  local EMAIL=noreply@sentrixa.fr VERSION IMAGE APP EMBEDDED PUB BAD   # TMP: global, for the EXIT trap
  if ! trusted; then
    [ -x "$TRUSTED/scripts/release.sh" ] || die "once before: scripts/release.sh tool. Then publish with: sentrixa-publish"
    exec "$TRUSTED/scripts/release.sh" publish; fi
  title "Publish"
  [ "$(git rev-parse --abbrev-ref HEAD)" = main ] || die "not on main"
  [ -z "$(git status --porcelain)" ] || die "commit your changes first (what is published is what is committed)"
  # 1. it can be pushed, and carries no one's own e-mail (the repo is public)
  step "fetched origin" git fetch -q origin main || die "could not fetch origin (signed in to GitHub? gh auth status)"
  if ! git merge-base --is-ancestor origin/main HEAD; then
    # read from GitHub, not pulled: nothing of it has run or is in the files here
    warn "GitHub has commits that are not here:"
    git log --date=short --format='%h  %ad  %an <%ae>  %s' HEAD..origin/main | visible | sed 's/^/    /'
    show_diff "$(git merge-base HEAD origin/main)" origin/main .
    die "nothing pushed. All yours? Then git pull, and publish again. If not: do NOT pull, and change your GitHub password"
  fi
  cmp -s <(tr -d '\r' < release-key.pem) <(tr -d '\r' < "$TOOL/release-key.pem") || die "nothing pushed: release-key.pem is not the key you publish with"
  BAD=$(git log --format='%h %ae %ce' origin/main..HEAD | awk -v e="$EMAIL" '$2!=e || $3!=e')
  [ -z "$BAD" ] || die "nothing pushed: commits not by $EMAIL (this repo is public): $(echo $BAD)"
  # 2. the files changed since they were signed: signed again
  if node "$TOOL/scripts/releases.js" verify --dir . >/dev/null 2>&1; then
    ok "the files are as signed"
    # the scripts changed alone: read too, they become the trusted copy
    local f; for f in scripts/release.sh scripts/releases.js; do
      cmp -s "$f" "$TOOL/$f" || { review "$(number VERSION)" "${SENTRIXA_KEY:-$HOME/.sentrixa/release.key}"; break; }; done
  else cmd_sign; fi
  # 3. get.sentrixa.fr's checks, on what is committed
  TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
  git archive HEAD | tar -x -C "$TMP"
  read -r VERSION IMAGE APP < <(node "$TOOL/scripts/releases.js" verify --dir "$TMP" --key "$TOOL/release-key.pem") || die "nothing pushed: what is committed is not signed"
  EMBEDDED=$(node "$TOOL/scripts/releases.js" embedded-key "$TMP/nightwatch" 2>/dev/null) || die "nothing pushed: nightwatch carries no release key"
  [ "$EMBEDDED" = "$(tr -d '\r' < "$TOOL/release-key.pem" | sed '/^$/d')" ] || die "nothing pushed: nightwatch carries another key than release-key.pem"
  [ "$IMAGE" = "$REPO" ] || die "nothing pushed: signed for the image $IMAGE, not $REPO"
  grep -qF "\${NIGHTWATCH_GET_URL:-$GET}" "$TMP/install.sh" || die "nothing pushed: install.sh does not download from $GET"
  if git show origin/main:releases.json 2>/dev/null > "$TMP/.published.json" && PUB=$(node -e "
      const p=require(process.argv[3]).verify(require(process.argv[1]), require('fs').readFileSync(process.argv[2],'utf8'));
      process.stdout.write(p.release+' '+p.latest)" "$TMP/.published.json" "$TOOL/release-key.pem" "$TOOL/scripts/releases.js" 2>/dev/null); then
    [ "$(node "$TOOL/scripts/releases.js" cmp "$VERSION" "${PUB% *}")" -ge 0 ] && [ "$(node "$TOOL/scripts/releases.js" cmp "$APP" "${PUB#* }")" -ge 0 ] \
      || die "nothing pushed: $VERSION (app $APP) is older than what is published (${PUB% *}, app ${PUB#* })"
  fi
  ok "$GET's checks pass: $VERSION"
  # what was read and confirmed is the trusted copy from now on
  [ -z "$REVIEWED" ] || install_tool
  if [ -z "$(git log --oneline origin/main..HEAD)" ]; then ok "nothing to push: published already"; exit 0; fi
  step "pushed main" git push -q origin main || die "the push failed (signed in to GitHub? gh auth status): run it again"
  echo ""
  box "$GRN" "${B}Published: $VERSION${R}" "" "  Next, on the server of $GET: git pull in its folder." "  Check  ${B}curl -fsS $GET/VERSION${R}"
}

cmd_try() {
  local SRC="$PWD" W="${NIGHTWATCH_TRY_DIR:-$TRY_KEYS/work}" br
  # the test key and the last number: kept on this machine (not the real key), so a test install always trusts the next try
  # and never sees older files
  local K="$TRY_KEYS"
  export NIGHTWATCH_GET_URL=http://127.0.0.1:8099 SENTRIXA_KEY="$K/release.key"
  G() { git -c user.name="Local try" -c user.email=noreply@sentrixa.fr "$@"; }
  # our server, not another process that got its number since
  serving() { [ -f "$W/http.pid" ] && tr '\0' ' ' < "/proc/$(cat "$W/http.pid")/cmdline" 2>/dev/null | grep -qF -- "--directory $W/get"; }
  port_free() { python3 -c 'import socket; s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(("127.0.0.1", 8099))' 2>/dev/null; }
  case "${1:-}" in
    stop)
      serving && kill "$(cat "$W/http.pid")" || true
      rm -rf "$W"
      title "Local try: stopped"
      if [ -d /opt/nightwatch-test ]; then hint "The test install is still there: sudo nwatch-test remove"; fi ;;
    "")
      for c in docker git node python3 curl; do command -v $c >/dev/null || die "$c is needed"; done
      title "Local try"
      serving || port_free || die "port 8099 is taken by another program: nothing started. Which one: sudo ss -ltnp 'sport = :8099' (an older try: its folder was /tmp/nightwatch-try)"
      # private: only this user reads or changes what is signed and served from here (you run it as root)
      mkdir -p "$K" "$W"
      [ -O "$W" ] && [ ! -L "$W" ] || die "$W is not yours: nothing started"
      chmod 700 "$K" "$W"
      # a clone, with the test key; the clone stays from one try to the next (its signed history)
      br=$(git rev-parse --abbrev-ref HEAD)
      if [ ! -d "$W/repo" ]; then
        mkdir -p "$W/get"; git clone -q "$SRC" "$W/repo"
        if [ -f "$K/release.key" ] && [ -f "$K/release-key.pem" ]; then cp "$K/release-key.pem" "$W/repo/release-key.pem"
        else (cd "$W/repo" && SENTRIXA_KEY_DIR="$K" node scripts/releases.js keygen >/dev/null) && cp "$W/repo/release-key.pem" "$K/release-key.pem"; fi
      else
        G -C "$W/repo" fetch -q origin "$br"
        git -C "$W/repo" ls-tree -r --name-only FETCH_HEAD | grep -vxE 'releases.json|release-key.pem|VERSION|SHA256SUMS' \
          | (cd "$W/repo" && xargs git checkout -q FETCH_HEAD --)
      fi
      # and the edits not committed yet: tested first, committed after
      local f n=0
      while IFS= read -r -d '' f; do
        case "$f" in releases.json|release-key.pem|VERSION|SHA256SUMS) continue ;; esac
        [ -f "$f" ] || continue
        mkdir -p "$W/repo/$(dirname "$f")"; cp -p "$f" "$W/repo/$f"; n=$((n + 1))
      done < <({ git diff --name-only -z HEAD; git ls-files -o --exclude-standard -z; })
      git -C "$W/repo" add -A; G -C "$W/repo" commit -q -m "Local try: $(git rev-parse --short HEAD)" || true
      ok "the files as they are here ($(git rev-parse --short HEAD)$([ "$n" = 0 ] || echo ", and $n file(s) not committed yet"))"
      # signed as publish does (the app's newest version found on ghcr.io there), then served as get.sentrixa.fr would
      local V LAST; V=$(bump "$W/repo/VERSION"); LAST=$(cat "$K/last-version" 2>/dev/null || true)
      if [ -n "$LAST" ] && [ "$(node "$TOOL/scripts/releases.js" cmp "$V" "$LAST")" != 1 ]; then echo "$LAST" > "$W/.last"; V=$(bump "$W/.last"); fi
      (cd "$W/repo" && NIGHTWATCH_NEW_HISTORY=quiet NIGHTWATCH_VERSION_NEXT="$V" scripts/release.sh sign) | grep -v '▸' | grep . || die "not signed (see above)"
      echo "$V" > "$K/last-version"
      for f in "${OUT[@]}"; do install -m 644 "$W/repo/$f" "$W/get/$f"; done
      # a new random text in the folder only we can read: the server that answers it is ours, not one that took the port first
      local PROOF; PROOF=$(openssl rand -hex 24); echo "$PROOF" > "$W/get/proof"
      if ! serving; then
        nohup python3 -m http.server 8099 --bind 127.0.0.1 --directory "$W/get" > "$W/http.log" 2>&1 < /dev/null & echo $! > "$W/http.pid"
        for _ in $(seq 20); do [ "$(curl -fs -m 5 http://127.0.0.1:8099/proof)" != "$PROOF" ] || break; sleep 0.3; done
      fi
      { serving && [ "$(curl -fs -m 5 http://127.0.0.1:8099/proof)" = "$PROOF" ] && [ "$(curl -fs -m 5 http://127.0.0.1:8099/VERSION)" = "$V" ]; } \
        || die "what answers on 127.0.0.1:8099 is not this try: install nothing from it (see $W/http.log)"
      ok "served at $NIGHTWATCH_GET_URL, on this machine only (until try stop)"
      echo ""
      if [ -f /opt/nightwatch-test/.env ]; then
        box "$GRN" "${B}Ready: update the test install${R}" "" "  ${B}sudo nwatch-test update${R}"
      else
        box "$GRN" "${B}Ready: install it as an owner would${R}" "" \
          "  ${B}curl -fsSL $NIGHTWATCH_GET_URL/install.sh | sudo NIGHTWATCH_DIR=/opt/nightwatch-test sh${R}" "" \
          "  Then  sudo nwatch-test status | update | help" \
          "  End   sudo nwatch-test remove, then scripts/release.sh try stop"
      fi ;;
    *) die "scripts/release.sh try | try stop" ;;
  esac
}

# sentrixa-publish: publish
[ "$(basename "$0")" != sentrixa-publish ] || [ $# -gt 0 ] || set -- publish
case "${1:-}" in
  tool)    cmd_tool ;;
  sign)    cmd_sign ;;
  publish) cmd_publish ;;
  try)     shift; cmd_try "$@" ;;
  key)     node "$TOOL/scripts/releases.js" keygen ;;
  *) sed -n '2,/^set -euo/p' "$0" | sed '$d' | sed 's/^# \{0,1\}//'; exit 1 ;;
esac
