#!/bin/bash
# Builds the offline Federation Hub bundles: everything Federation Hub needs
# on a C4 Raven server with no internet, except the licensed Federation Hub
# package itself (download takserver-fed-hub_<ver>_all.deb from tak.gov and
# carry it over next to the bundle).
#
#   VERSION=2.5.23 ./tools/build-offline.sh   # the Raven release it goes with
#
# Output, in $BUILD_DIR (default ./build):
#   federation-hub-offline_<ver>_<suite>_<arch>.tar   one per SUITES entry
#   SHA256SUMS                                        over all of them
#
# Each bundle holds:
#   repo/      MongoDB 8.0 (mongodb-org + mongosh), openjdk-17-jdk and their
#              whole dependency closure, as a local apt repository
#   updater/   a snapshot of c4raven-updater -- its install-fedhub.sh does the
#              certificates, MongoDB login, systemd unit, firewall, the
#              federation policy and the Raven wiring, exactly as online
#   images/    (amd64) MongoDB 4.4 as a container image, for CPUs without AVX,
#              which can't run MongoDB 8; repo/ has Podman to run it
#   install.sh installs from repo/ only, then runs install-fedhub.sh
#
# Settings (environment):
#   VERSION        bundle version (required): the Raven release version
#   SUITES         Ubuntu releases (default: noble questing resolute)
#   TARGET_ARCH    amd64 (default: this machine) or arm64
#   UPDATER_REPO   c4raven-updater git URL or local path (default: GitHub)
#   UPDATER_REF    branch, tag or commit (default: the remote's default branch)
#   FEDHUB_DEB     optional: a takserver-fed-hub .deb to prove the bundle can
#                  install it. Only used for that check -- it is licensed and
#                  is NEVER put in the bundle.
#   BUILD_DIR      output folder (default: ./build)
#
# Needs: git, curl, gpg, apt-get, apt-ftparchive, dpkg-deb, sha256sum, tar; for
# amd64 also skopeo.
# Runs as a normal user; nothing on the build machine's own apt/dpkg state
# is touched (apt works in a private root under $BUILD_DIR).
set -euo pipefail

: "${VERSION:?Set VERSION to the Raven release, e.g. VERSION=2.5.23 ./tools/build-offline.sh}"
case "$VERSION" in
  *[!A-Za-z0-9.+~-]*) echo "error: VERSION may only hold letters, digits and . + ~ -" >&2; exit 1 ;;
esac
SUITES="${SUITES:-noble questing resolute}"
TARGET_ARCH="${TARGET_ARCH:-$(dpkg --print-architecture)}"
UPDATER_REPO="${UPDATER_REPO:-https://github.com/C4-Raven/c4raven-updater.git}"
UPDATER_REF="${UPDATER_REF:-}"
FEDHUB_DEB="${FEDHUB_DEB:-}"

# MongoDB publishes 8.0 for Ubuntu noble (amd64 + arm64); it is the newest
# Ubuntu suite it builds for, and its packages install on the later releases.
# The key fingerprint is pinned: a different key aborts the build.
MONGO_VER=8.0
MONGO_SUITE="noble/mongodb-org/$MONGO_VER"
MONGO_KEY_URL="https://pgp.mongodb.com/server-$MONGO_VER.asc"
MONGO_KEY_FPR=4B0752C1BCA238C0B4EE14DC41DE058A4E7DCA05
# What install.sh installs before install-fedhub.sh runs. openjdk-17-jdk is
# what takserver-fed-hub 5.8 Depends on; 5.9 is built for Java 25.
PACKAGES="mongodb-org mongodb-mongosh openjdk-17-jdk openjdk-25-jdk"
# For x86 CPUs without AVX (offline/install.sh installs these instead of MongoDB).
MONGO44_IMAGE=docker.io/library/mongo:4.4
# Pulled by digest (KEEP IN STEP with FEDHUB_MONGO44_DIGEST in the updater), saved under the tag.
MONGO44_DIGEST=sha256:4be76f674fc4b27859816811b8baa3c51830eb1dbf4ca81a51e26b79edd662ef
[ "$TARGET_ARCH" != amd64 ] || PACKAGES="$PACKAGES podman crun netavark aardvark-dns"

case "$TARGET_ARCH" in
  amd64) UBUNTU_MIRROR="${UBUNTU_MIRROR:-http://archive.ubuntu.com/ubuntu/}"
         UBUNTU_SECURITY_MIRROR="${UBUNTU_SECURITY_MIRROR:-http://security.ubuntu.com/ubuntu/}" ;;
  arm64) UBUNTU_MIRROR="${UBUNTU_MIRROR:-http://ports.ubuntu.com/ubuntu-ports/}"
         UBUNTU_SECURITY_MIRROR="${UBUNTU_SECURITY_MIRROR:-http://ports.ubuntu.com/ubuntu-ports/}" ;;
  *) echo "error: TARGET_ARCH=$TARGET_ARCH is not supported (amd64, arm64): MongoDB builds for those only" >&2; exit 1 ;;
esac

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD_DIR="${BUILD_DIR:-$HERE/build}"
mkdir -p "$BUILD_DIR"
BUILD_DIR="$(cd "$BUILD_DIR" && pwd)"
case "$BUILD_DIR" in
  *[[:space:]]*) echo "error: BUILD_DIR may not contain spaces (apt cannot use it): $BUILD_DIR" >&2; exit 1 ;;
esac
WORK="$BUILD_DIR/offline-work"

log() { printf '\n==> %s\n' "$*"; }
die() { echo "error: $*" >&2; exit 1; }
for t in git curl gpg apt-get apt-ftparchive dpkg-deb sha256sum tar gzip $([ "$TARGET_ARCH" = amd64 ] && echo skopeo); do
  command -v "$t" >/dev/null 2>&1 || die "missing build tool: $t"
done
if [ -n "$FEDHUB_DEB" ]; then
  [ -f "$FEDHUB_DEB" ] || die "FEDHUB_DEB=$FEDHUB_DEB is not a file"
  [ "$(dpkg-deb -f "$FEDHUB_DEB" Package 2>/dev/null)" = takserver-fed-hub ] \
    || die "FEDHUB_DEB=$FEDHUB_DEB is not the takserver-fed-hub package"
  FEDHUB_DEB="$(readlink -f "$FEDHUB_DEB")"
fi

rm -rf "$WORK"
mkdir -p "$WORK"

# --- c4raven-updater snapshot ---------------------------------------------
log "c4raven-updater ($UPDATER_REPO${UPDATER_REF:+ @ $UPDATER_REF})"
git clone --quiet "$UPDATER_REPO" "$WORK/updater-src"
[ -z "$UPDATER_REF" ] || git -C "$WORK/updater-src" checkout --quiet "$UPDATER_REF"
UPDATER_SHA=$(git -C "$WORK/updater-src" rev-parse --short HEAD)
UPDATER_DESC=$(git -C "$WORK/updater-src" log -1 --format='%h %s')
[ -f "$WORK/updater-src/lib/fedhub_engine.sh" ] || die "$UPDATER_REPO has no lib/fedhub_engine.sh (older than 2.5.24?)"
mkdir -p "$WORK/updater"
# Tracked files only: no .git, no local leftovers.
git -C "$WORK/updater-src" archive HEAD | tar -x -C "$WORK/updater"
echo "  $UPDATER_DESC"

# --- MongoDB 4.4 image -------------------------------------------------------
if [ "$TARGET_ARCH" = amd64 ]; then
  log "MongoDB 4.4 image, for CPUs without AVX"
  mkdir -p "$WORK/images"
  f="$WORK/images/$(tr '/:' '__' <<< "$MONGO44_IMAGE").tar"
  skopeo --insecure-policy --override-arch amd64 copy -q "docker://${MONGO44_IMAGE%:*}@$MONGO44_DIGEST" "docker-archive:$f.part:$MONGO44_IMAGE"
  gzip -c "$f.part" > "$f"; rm "$f.part"
fi

# --- MongoDB signing key ----------------------------------------------------
log "MongoDB $MONGO_VER signing key"
curl -fsSL "$MONGO_KEY_URL" -o "$WORK/mongo.asc"
got=$(gpg --show-keys --with-colons "$WORK/mongo.asc" 2>/dev/null | awk -F: '$1 == "fpr" { print $10; exit }' || true)
[ "$got" = "$MONGO_KEY_FPR" ] || die "MongoDB key fingerprint is '$got', expected $MONGO_KEY_FPR"
gpg --dearmor --yes -o "$WORK/mongo.gpg" "$WORK/mongo.asc"
echo "  $got"

# Private apt invocation over root $1 (empty dpkg status, so the whole
# dependency closure is resolved as if nothing were installed; the target's
# apt then skips whatever it already has at that version or newer).
apt_in() {
  local r=$1; shift
  apt-get -q -o Dir="$r" -o Dir::State::status="$r/var/lib/dpkg/status" \
    -o Dir::Etc::SourceList=/dev/null -o Dir::Etc::SourceParts="$r/etc/apt/sources.list.d" \
    -o Dir::Etc::Parts="$r/etc/apt/apt.conf.d" -o Dir::Etc::Preferences="$r/etc/apt/preferences" \
    -o Dir::Etc::PreferencesParts="$r/etc/apt/preferences.d" \
    -o APT::Architecture="$TARGET_ARCH" -o APT::Architectures::="$TARGET_ARCH" \
    -o APT::Install-Recommends=false -o Debug::NoLocking=true "$@"
}
apt_root() {
  mkdir -p "$1"/etc/apt/{sources.list.d,apt.conf.d,preferences.d} \
           "$1"/var/lib/apt/lists/partial "$1"/var/cache/apt/archives/partial "$1"/var/lib/dpkg
  : > "$1/var/lib/dpkg/status"
}

bundle_suite() {
  local suite=$1
  local A="$WORK/apt-$suite" T="$WORK/check-$suite" B="$WORK/bundle-$suite"
  local name="federation-hub-offline_${VERSION}_${suite}_${TARGET_ARCH}"
  log "Ubuntu $suite ($TARGET_ARCH)"
  apt_root "$A"
  cp "$WORK/mongo.gpg" "$A/mongo.gpg"
  cat > "$A/etc/apt/sources.list.d/ubuntu.sources" <<EOF
Types: deb
URIs: $UBUNTU_MIRROR
Suites: $suite $suite-updates
Components: main universe
Architectures: $TARGET_ARCH
Signed-By: /usr/share/keyrings/ubuntu-archive-keyring.gpg

Types: deb
URIs: $UBUNTU_SECURITY_MIRROR
Suites: $suite-security
Components: main universe
Architectures: $TARGET_ARCH
Signed-By: /usr/share/keyrings/ubuntu-archive-keyring.gpg

Types: deb
URIs: https://repo.mongodb.org/apt/ubuntu
Suites: $MONGO_SUITE
Components: multiverse
Architectures: $TARGET_ARCH
Signed-By: $A/mongo.gpg
EOF
  apt_in "$A" update >/dev/null
  # shellcheck disable=SC2086
  apt_in "$A" install -y --download-only $PACKAGES >"$A/resolve.log" \
    || { tail -30 "$A/resolve.log" >&2; die "could not resolve $PACKAGES for $suite"; }

  rm -rf "$B"
  mkdir -p "$B/$name/repo"
  cp "$A"/var/cache/apt/archives/*.deb "$B/$name/repo/"
  (
    cd "$B/$name/repo"
    apt-ftparchive packages . > Packages
    gzip -9kn Packages
    apt-ftparchive -o APT::FTPArchive::Release::Suite=fedhub-offline release . > Release
  )

  # Prove the repository is self-sufficient: from an empty system with it as
  # the ONLY source, the packages (and, given FEDHUB_DEB, the hub) resolve.
  apt_root "$T"
  echo "deb [trusted=yes] file:$B/$name/repo ./" > "$T/etc/apt/sources.list.d/offline.list"
  apt_in "$T" update >/dev/null
  # shellcheck disable=SC2086
  apt_in "$T" install -s -y $PACKAGES ${FEDHUB_DEB:+"$FEDHUB_DEB"} >"$T/simulate.log" \
    || { tail -30 "$T/simulate.log" >&2; die "the $suite bundle is missing packages"; }

  cp -a "$WORK/updater" "$B/$name/updater"
  [ ! -d "$WORK/images" ] || cp -a "$WORK/images" "$B/$name/images"
  local f
  for f in install.sh README.txt; do
    sed -e "s/@SUITE@/$suite/g" -e "s/@VERSION@/$VERSION/g" -e "s/@ARCH@/$TARGET_ARCH/g" \
      "$HERE/offline/$f" > "$B/$name/$f"
  done
  chmod 755 "$B/$name/install.sh"
  {
    echo "federation-hub-offline $VERSION for Ubuntu $suite ($TARGET_ARCH), built $(date -u +%Y-%m-%dT%H:%MZ)"
    echo "c4raven-updater: $UPDATER_DESC"
    echo "Federation Hub package: NOT included (licensed; download from tak.gov)"
    echo
    echo "Packages in repo/:"
    for f in "$B/$name"/repo/*.deb; do
      dpkg-deb -f "$f" Package Version | paste -sd' '
    done | sort | sed 's/^/  /'
  } > "$B/$name/MANIFEST"
  (cd "$B/$name" && find . -type f ! -name SHA256SUMS -printf '%P\n' | sort | xargs -d '\n' sha256sum > SHA256SUMS)
  tar -C "$B" --owner=0 --group=0 --numeric-owner --mode=go-w -cf "$BUILD_DIR/$name.tar" "$name"
  echo "  $(ls "$B/$name/repo"/*.deb | wc -l) packages, $(du -h "$BUILD_DIR/$name.tar" | cut -f1)"
}

for suite in $SUITES; do bundle_suite "$suite"; done

(
  cd "$BUILD_DIR"
  files=()
  for suite in $SUITES; do files+=("federation-hub-offline_${VERSION}_${suite}_${TARGET_ARCH}.tar"); done
  sha256sum "${files[@]}" > SHA256SUMS
  sha256sum --quiet -c SHA256SUMS
)

log "Done"
for suite in $SUITES; do
  echo "  $BUILD_DIR/federation-hub-offline_${VERSION}_${suite}_${TARGET_ARCH}.tar"
done
echo "  $BUILD_DIR/SHA256SUMS"
echo "  c4raven-updater $UPDATER_SHA${FEDHUB_DEB:+; checked against $(basename "$FEDHUB_DEB")}"
