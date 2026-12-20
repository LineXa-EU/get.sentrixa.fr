#!/bin/bash
# Publishes the release that scripts/release.sh committed: pushes main to origin, the public GitHub repo LineXa-EU/get.sentrixa.fr.
# get.sentrixa.fr's server pulls that repo every 5 minutes and publishes the release once it is proven ours (linexa-infra's
# linexa-signed-pull: signed by the key pinned there, every file as signed, not an older version). No access to that server
# is needed, and pushing is not enough: a release needs the signing key.
#   scripts/publish.sh
# First the same checks here, on what is committed (not the working tree): releases.json signed by release-key.pem, for
# nightwatch, every file it lists as signed; not older than origin/main; release-key.pem the one installed apps trust
# (SentriXaBackend shared/release-key.pem, or NIGHTWATCH_APP_KEY); the image and get address the real ones (or the same
# NIGHTWATCH_REGISTRY / NIGHTWATCH_GET_URL as the rehearsal's release.sh); every commit to push by noreply@sentrixa.fr.
# The rest of the repo (src/, scripts/, docs/, README.md) is pushed too: the server publishes only the files the signed
# releases.json lists.
set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")/.."
ok()  { echo "  ✓ $*"; }
die() { echo "  ✗ $*" >&2; exit 1; }
EMAIL=noreply@sentrixa.fr
REPO="${NIGHTWATCH_REGISTRY:-ghcr.io/linexa-eu/nightwatch}"; REPO="${REPO%/}"
GET="${NIGHTWATCH_GET_URL:-https://get.sentrixa.fr}"; GET="${GET%/}"

[ "$(git rev-parse --abbrev-ref HEAD)" = main ] || die "not on main"
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT

# 1. what is committed: the release as signed
git archive HEAD | tar -x -C "$TMP"
read -r VERSION IMAGE < <(node scripts/releases.js verify --dir "$TMP" --key "$TMP/release-key.pem") \
  || die "nothing pushed: the committed release is not signed by release-key.pem or a file does not match it (scripts/release.sh)"
ok "release $VERSION, signed, every file as signed"

# 2. the key installed apps check it with (a new key must change there too, or every install refuses the release)
APP_KEY="${NIGHTWATCH_APP_KEY:-$(pwd)/../SentriXaBackend/shared/release-key.pem}"
if [ -f "$APP_KEY" ]; then
  cmp -s <(tr -d '\r' < "$APP_KEY" | sed '/^$/d') <(sed '/^$/d' "$TMP/release-key.pem") \
    || die "nothing pushed: release-key.pem is not the key installed apps trust ($APP_KEY): they would refuse this release"
  ok "the key installed apps trust"
else echo "  ! $APP_KEY not found: not checked that installed apps trust release-key.pem"; fi

# 3. the real image and get address, unless this is a rehearsal with the same settings as its release
[ "$IMAGE" = "$REPO" ] || die "nothing pushed: the release's image is $IMAGE, not $REPO (a rehearsal? the same NIGHTWATCH_REGISTRY)"
grep -qF "\${NIGHTWATCH_GET_URL:-$GET}" "$TMP/install.sh" || die "nothing pushed: install.sh does not download from $GET (a rehearsal? the same NIGHTWATCH_GET_URL)"
ok "image $IMAGE:$VERSION, downloaded from $GET"

# 4. not older than what is published, and only commits that do not carry anyone's own e-mail (the repo is public)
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
