#!/bin/bash
# Makes a release of NightWatch in this repo, locally (nothing is pushed: scripts/publish.sh does that):
#   scripts/release.sh X.Y.Z --notes "What changed, for clients" [--notes "…"] [--security]
# 1. checks: a clean git tree (the release is what is committed in src/), a version newer than VERSION, the signing key
#    (~/.sentrixa/release.key, or SENTRIXA_KEY; node scripts/release-key.js made it, once), and that the image
#    ghcr.io/linexa-eu/nightwatch:X.Y.Z exists (the dashboard's release, in SentriXaBackend, builds and pushes it)
# 2. src/install.sh, src/nightwatch, src/docker-compose.yml copied to the repo root, the image and get address filled in, and
#    release-key.pem written into nightwatch (installs check releases.json with it, on the host)
# 3. VERSION and SHA256SUMS written, releases.json signed: every version with its notes, and each file's sha256
# 4. committed as "Release X.Y.Z" and tagged vX.Y.Z
# Settings (environment), for a rehearsal on this machine:
#   NIGHTWATCH_REGISTRY=localhost:5000/nightwatch   the image (default ghcr.io/linexa-eu/nightwatch)
#   NIGHTWATCH_GET_URL=http://172.17.0.1:8099       where installs download from (default https://get.sentrixa.fr)
#   NIGHTWATCH_ALLOW_DIRTY=1                        release with uncommitted changes (they are not part of the commit)
set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")/.."
ok()  { echo "  ✓ $*"; }
die() { echo "  ✗ $*" >&2; exit 1; }

IMAGE_DEFAULT=ghcr.io/linexa-eu/nightwatch
GET_DEFAULT=https://get.sentrixa.fr
OUT=(install.sh nightwatch docker-compose.yml VERSION SHA256SUMS releases.json)   # the release, at the repo root

VERSION="${1:-}"; shift || true
NOTES=(); SECURITY=""
while [ $# -gt 0 ]; do case "$1" in
  --notes) [ $# -ge 2 ] || die "--notes needs a text"; NOTES+=(--notes "$2"); shift 2 ;;
  --security) SECURITY=--security; shift ;;
  *) die "unknown option: $1" ;;
esac; done
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "usage: scripts/release.sh X.Y.Z --notes \"what changed\" [--security]"
[ ${#NOTES[@]} -gt 0 ] || die "say what changed: --notes \"…\" (shown to clients)"
REPO="${NIGHTWATCH_REGISTRY:-$IMAGE_DEFAULT}"; REPO="${REPO%/}"
GET="${NIGHTWATCH_GET_URL:-$GET_DEFAULT}"; GET="${GET%/}"
CURRENT=$(cat VERSION 2>/dev/null || echo 0.0.0)

[ "$(node scripts/releases.js cmp "$VERSION" "$CURRENT")" = 1 ] || die "$VERSION is not newer than $CURRENT"
[ -z "$(git status --porcelain)" ] || [ -n "${NIGHTWATCH_ALLOW_DIRTY:-}" ] || die "commit your changes first (the release is what is committed)"
[ -f "${SENTRIXA_KEY:-$HOME/.sentrixa/release.key}" ] || die "no signing key: node scripts/release-key.js (once)"
git rev-parse -q --verify "refs/tags/v$VERSION" >/dev/null && die "the tag v$VERSION exists already"

echo "Release $VERSION ($REPO:$VERSION, downloaded from $GET)"
# the image: pushed by the dashboard's release. A registry on this machine (a rehearsal) speaks http: --insecure
INSECURE=""; case "$REPO" in localhost[:/]*|127.0.0.1[:/]*) INSECURE=--insecure ;; esac
docker manifest inspect $INSECURE "$REPO:$VERSION" >/dev/null 2>&1 \
  || die "no image $REPO:$VERSION: release the dashboard first (SentriXaBackend), or check the name (docker manifest inspect $REPO:$VERSION)"
ok "image $REPO:$VERSION exists"
# what the nightwatch command runs in it: the one-time login (nightwatch password, the first start), from SentriXaBackend c5bd1c0
C=$(docker create "$REPO:$VERSION" 2>/dev/null) || die "could not pull $REPO:$VERSION to look inside it"
docker cp "$C:/app/server/src/account.js" - >/dev/null 2>&1 && HAS=1 || HAS=""
docker rm "$C" >/dev/null 2>&1 || true
[ -n "$HAS" ] || die "$REPO:$VERSION has no /app/server/src/account.js (the one-time login): a dashboard release from SentriXaBackend c5bd1c0 on is needed"
ok "it has the one-time login the command uses (/app/server/src/account.js)"

# from here on the root files change: put them back as committed if anything fails
trap 'echo "  ✗ stopped: the release files are put back as they were" >&2; git checkout -q HEAD -- "${OUT[@]}" 2>/dev/null || true' ERR

# what clients download: the image and the get address filled in
fill() { sed -e "s|$IMAGE_DEFAULT|$REPO|g" -e "s|$GET_DEFAULT|$GET|g" "src/$1" > "$1"; }
fill install.sh; fill nightwatch; fill docker-compose.yml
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
[ "$REPO" = "$IMAGE_DEFAULT" ] && [ "$GET" = "$GET_DEFAULT" ] || echo "  ! a rehearsal: $REPO, $GET. publish.sh pushes it only with the same settings"
echo ""
echo "  Last step: scripts/publish.sh (checks it, pushes main; $GET takes it within 5 minutes). Installs see it within a day."
