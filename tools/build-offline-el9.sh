#!/bin/bash
# Builds the offline Federation Hub bundle for Rocky / Alma / RHEL 9. Run it on
# Rocky 9 (a VM or a container is fine; the packages must be signed by Rocky),
# with internet:
#
#   dnf install -y git-core createrepo_c skopeo dnf-plugins-core
#   VERSION=2.5.24 ./tools/build-offline-el9.sh
#
# Output in $BUILD_DIR (default ./build): federation-hub-offline_<ver>_el9_<arch>.tar
# and its .sha256. The licensed Federation Hub release is NEVER put in it.
#
# Settings (environment): VERSION (required); UPDATER_REPO and UPDATER_REF as
# for build-offline.sh; FEDHUB_ZIP, optional: the tak.gov Docker release this
# bundle is for. Only the base image names are read from it, so the bundle has
# the ones that release needs; without it BASE_IMAGES is used.
set -euo pipefail

: "${VERSION:?Set VERSION to the Raven release, e.g. VERSION=2.5.24 ./tools/build-offline-el9.sh}"
case "$VERSION" in *[!A-Za-z0-9.+~-]*) echo "error: VERSION may only hold letters, digits and . + ~ -" >&2; exit 1 ;; esac
UPDATER_REPO="${UPDATER_REPO:-https://github.com/C4-Raven/c4raven-updater.git}"
UPDATER_REF="${UPDATER_REF:-}"
BASE_IMAGES="${BASE_IMAGES:-eclipse-temurin:17-jammy mongo:6.0}"
die() { echo "error: $*" >&2; exit 1; }
for t in git rpmkeys dnf createrepo_c skopeo sha256sum tar; do command -v "$t" >/dev/null || die "missing build tool: $t"; done
grep -q 'PLATFORM_ID="platform:el9"' /etc/os-release || die "run this on Rocky / Alma / RHEL 9"

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
mkdir -p "${BUILD_DIR:=$HERE/build}"
BUILD_DIR="$(cd "$BUILD_DIR" && pwd)"
ARCH=$(uname -m)
NAME="federation-hub-offline_${VERSION}_el9_$ARCH"
WORK="$BUILD_DIR/el9-work"; B="$WORK/$NAME"
rm -rf "$WORK"; mkdir -p "$B"/{repo,images,updater}

echo "==> c4raven-updater"
git clone --quiet "$UPDATER_REPO" "$WORK/src"
[ -z "$UPDATER_REF" ] || git -C "$WORK/src" checkout --quiet "$UPDATER_REF"
[ -f "$WORK/src/lib/fedhub_engine.sh" ] || die "this c4raven-updater has no Podman support (lib/fedhub_engine.sh)"
git -C "$WORK/src" archive HEAD | tar -x -C "$B/updater"

# Everything podman and unzip need, worked out for an empty system that has
# SELinux: some packages (container-selinux, passt-selinux) are only asked for
# there, and a build container has none. dnf on the target takes what is missing.
echo "==> packages"
PKGS=(podman unzip selinux-policy-targeted)
dnf install -y -q --installroot="$WORK/root" --releasever=9 --setopt=install_weak_deps=False --setopt=tsflags=nodocs \
  --downloadonly --downloaddir="$B/repo" "${PKGS[@]}"
bash "$HERE/tools/verify-rpms.sh" "$B/repo" "$HERE/tools/keys" || die "the packages were not used."
createrepo_c -q "$B/repo"
# The bundle must be enough on its own.
dnf install -y -q --installroot="$WORK/root2" --releasever=9 --setopt=install_weak_deps=False --nogpgcheck --downloadonly \
  --disablerepo='*' --repofrompath="bundle,file://$B/repo" --enablerepo=bundle "${PKGS[@]}" >/dev/null \
  || die "the packages in the bundle can't be installed without the internet"

echo "==> container images"
if [ -n "${FEDHUB_ZIP:-}" ]; then
  BASE_IMAGES=$(python3 -I - "$FEDHUB_ZIP" <<'PY'
import re, sys, zipfile
z = zipfile.ZipFile(sys.argv[1])
for n in z.namelist():
    if re.search(r"docker/Dockerfile\.fedhub(-db)?$", n):
        print(*re.findall(r"(?im)^FROM\s+(?:--\S+\s+)*(\S+)", z.read(n).decode()))
PY
)
  [ -n "$BASE_IMAGES" ] || die "found no base images in $FEDHUB_ZIP"
fi
# mongo:4.4 is for CPUs without AVX. Full names, as install-fedhub.sh looks
# for them (fh_image_file in lib/fedhub_engine.sh).
for i in $BASE_IMAGES mongo:4.4; do
  case "$i" in */*) ;; *) i="docker.io/library/$i" ;; esac
  f="$B/images/$(tr '/:' '__' <<< "$i").tar"
  [ -f "$f" ] && continue
  src=$i
  # Pulled by digest (KEEP IN STEP with FEDHUB_MONGO44_DIGEST in the updater), saved under the tag.
  [ "$i" != docker.io/library/mongo:4.4 ] || src=docker.io/library/mongo@sha256:4be76f674fc4b27859816811b8baa3c51830eb1dbf4ca81a51e26b79edd662ef
  skopeo copy -q "docker://$src" "docker-archive:$f.part:$i"
  gzip -c "$f.part" > "$f"; rm "$f.part"   # podman and docker load read gzip
  echo "  $i"
done

for f in install-el9.sh README-el9.txt; do
  sed -e "s/@VERSION@/$VERSION/g" -e "s/@ARCH@/$ARCH/g" "$HERE/offline/$f" > "$B/$f"
done
chmod 755 "$B/install-el9.sh"
{
  echo "federation-hub-offline $VERSION for EL9 ($ARCH), built $(date -u +%Y-%m-%dT%H:%MZ)"
  echo "c4raven-updater: $(git -C "$WORK/src" log -1 --format='%h %s')"
  echo "Federation Hub release: NOT included (licensed; download from tak.gov)"
  echo; echo "Images:"; (cd "$B/images" && ls | sed 's/^/  /')
  echo; echo "Packages:"; (cd "$B/repo" && ls ./*.rpm | sed 's#^\./#  #')
} > "$B/MANIFEST"
(cd "$B" && find . -type f ! -name SHA256SUMS -printf '%P\n' | sort | xargs -d '\n' sha256sum > SHA256SUMS)
tar -C "$WORK" --owner=0 --group=0 --numeric-owner --mode=go-w -cf "$BUILD_DIR/$NAME.tar" "$NAME"
(cd "$BUILD_DIR" && sha256sum "$NAME.tar" > "$NAME.tar.sha256")
rm -rf "$WORK"
echo "==> $BUILD_DIR/$NAME.tar ($(du -h "$BUILD_DIR/$NAME.tar" | cut -f1))"
