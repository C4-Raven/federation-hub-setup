#!/bin/bash
# Builds the offline Federation Hub bundle for Rocky / Alma / RHEL 9. Run it on
# Rocky 9 (a VM or a container is fine; the packages must be signed by Rocky),
# with internet:
#
#   dnf install -y git-core createrepo_c skopeo dnf-plugins-core gnupg2
#   VERSION=2.5.24 ./tools/build-offline-el9.sh
#
# Output in $BUILD_DIR (default ./build): federation-hub-offline_<ver>_el9_<arch>.tar
# and its .sha256. The licensed Federation Hub release is NEVER put in it.
#
# The bundle serves both forms of the TAK.gov Federation Hub file:
#   the .rpm  MongoDB 8.0, mongosh and Java 17 from repo/ (MongoDB 4.4 from
#             images/, run by Podman, on CPUs without AVX)
#   the .zip  the Docker release, run by Podman, base images from images/
#
# Settings (environment): VERSION (required); UPDATER_REPO and UPDATER_REF as
# for build-offline.sh; FEDHUB_ZIP, optional: the tak.gov Docker release this
# bundle is for. Only the base image names are read from it, so the bundle has
# the ones that release needs; without it BASE_IMAGES is used. FEDHUB_RPM,
# optional: a takserver-fed-hub .rpm to prove the bundle can install it (it is
# never copied into the bundle).
set -euo pipefail

: "${VERSION:?Set VERSION to the Raven release, e.g. VERSION=2.5.24 ./tools/build-offline-el9.sh}"
case "$VERSION" in *[!A-Za-z0-9.+~-]*) echo "error: VERSION may only hold letters, digits and . + ~ -" >&2; exit 1 ;; esac
UPDATER_REPO="${UPDATER_REPO:-https://github.com/C4-Raven/c4raven-updater.git}"
UPDATER_REF="${UPDATER_REF:-}"
BASE_IMAGES="${BASE_IMAGES:-eclipse-temurin:17-jammy mongo:6.0}"
die() { echo "error: $*" >&2; exit 1; }
for t in git rpmkeys rpm gpg dnf createrepo_c skopeo sha256sum tar; do command -v "$t" >/dev/null || die "missing build tool: $t"; done
grep -q 'PLATFORM_ID="platform:el9"' /etc/os-release || die "run this on Rocky / Alma / RHEL 9"
FEDHUB_RPM="${FEDHUB_RPM:-}"
if [ -n "$FEDHUB_RPM" ]; then
  [ "$(rpm -qp --qf '%{NAME}' "$FEDHUB_RPM" 2>/dev/null)" = takserver-fed-hub ] || die "FEDHUB_RPM=$FEDHUB_RPM is not the takserver-fed-hub package"
  FEDHUB_RPM=$(readlink -f "$FEDHUB_RPM")
fi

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
[ -f "$WORK/src/lib/fedhub_rpm.sh" ] || die "this c4raven-updater can't install the Federation Hub .rpm (no lib/fedhub_rpm.sh)"
git -C "$WORK/src" archive HEAD | tar -x -C "$B/updater"

# MongoDB's yum repository for EL9. Its key is in tools/keys, pinned: the
# file must hold exactly this one key (KEEP IN STEP with fh_mongo_key_fpr in
# the updater's lib/fedhub_deb.sh).
MONGO_VER=8.0
MONGO_KEY_FPR=4B0752C1BCA238C0B4EE14DC41DE058A4E7DCA05
MONGO_URL="https://repo.mongodb.org/yum/redhat/9/mongodb-org/$MONGO_VER/$ARCH/"
got=$(gpg --show-keys --with-colons "$HERE/tools/keys/RPM-GPG-KEY-mongodb-server-$MONGO_VER" 2>/dev/null | awk -F: '$1 == "pub" { p = 1; next } $1 == "fpr" && p { print $10; p = 0 }' | paste -sd' ')
[ "$got" = "$MONGO_KEY_FPR" ] || die "tools/keys/RPM-GPG-KEY-mongodb-server-$MONGO_VER holds '$got', not exactly the pinned $MONGO_KEY_FPR"

# Everything the hub needs, worked out for an empty system that has SELinux:
# some packages (container-selinux, passt-selinux) are only asked for there,
# and a build container has none. dnf on the target takes what is missing.
#   .zip: podman, unzip
#   .rpm: mongodb-org, mongosh, Java 17 for 5.8 and 25 for 5.9 (headless, and the JDK: the
#         .deb Depends on openjdk-17-jdk, so the .rpm may ask for the JDK);
#         semanage and matchpathcon for the database folder's SELinux label;
#         podman for MongoDB 4.4 on CPUs without AVX
# aardvark-dns (container names) is only a weak dependency of podman.
echo "==> packages"
PKGS=(podman aardvark-dns unzip selinux-policy-targeted
      mongodb-org mongodb-mongosh java-17-openjdk-headless java-17-openjdk-devel
      java-25-openjdk-headless java-25-openjdk-devel
      policycoreutils-python-utils libselinux-utils)
dnf install -y -q --installroot="$WORK/root" --releasever=9 --setopt=install_weak_deps=False --setopt=tsflags=nodocs \
  --repofrompath="mongodb-org-$MONGO_VER,$MONGO_URL" --setopt="mongodb-org-$MONGO_VER.gpgcheck=0" \
  --downloadonly --downloaddir="$B/repo" "${PKGS[@]}"
# Checked here instead: every package signed by Rocky or MongoDB.
bash "$HERE/tools/verify-rpms.sh" "$B/repo" "$HERE/tools/keys" || die "the packages were not used."
createrepo_c -q "$B/repo"
# The bundle must be enough on its own (and for the TAK.gov .rpm, if given).
dnf install -y -q --installroot="$WORK/root2" --releasever=9 --setopt=install_weak_deps=False --nogpgcheck --downloadonly \
  --downloaddir="$WORK/root2-dl" --disablerepo='*' --repofrompath="bundle,file://$B/repo" --enablerepo=bundle \
  "${PKGS[@]}" ${FEDHUB_RPM:+"$FEDHUB_RPM"} >/dev/null \
  || die "the packages in the bundle can't be installed without the internet"
rm -rf "$WORK/root" "$WORK/root2" "$WORK/root2-dl"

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
