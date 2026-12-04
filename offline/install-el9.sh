#!/bin/bash
# Offline Federation Hub installer @VERSION@ for Rocky / Alma / RHEL 9 (@ARCH@).
#
#   sudo ./install-el9.sh [--artifact /path/to/the-federation-hub-docker-release.zip] [--host NAME] [--yes]
#
# Installs TAK Federation Hub next to an existing C4 Raven server and connects
# Raven to it, with no internet. The hub runs in Podman containers (or Docker,
# where that is already installed): Podman comes from ./repo and the
# containers' base images from ./images. Federation Hub itself is licensed and
# not in here: bring the Docker release (.zip) from tak.gov. Without --artifact
# it is looked for in your ~/Downloads, or asked for.
#
# Safe to re-run: every step only does what is missing.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# install-fedhub.sh runs some steps as the raven user, who must be able to
# enter its folder; the bundle may sit in a private home directory.
UPDATER_DIR=/usr/local/lib/c4raven-fedhub-offline/updater

case "${1:-}" in -h|--help) sed -n '2,/^set -euo/p' "$0" | sed '$d' | sed 's/^# \{0,1\}//'; exit 0 ;; esac
if [ "$(id -u)" != 0 ]; then echo "Run as root: sudo $0 $*" >&2; exit 1; fi
# shellcheck source=/dev/null
. /etc/os-release
case " ${ID:-} ${ID_LIKE:-} " in *" rhel "*) el=${VERSION_ID%%.*} ;; *) el="" ;; esac
if [ "$el" != 9 ] || [ "$(uname -m)" != "@ARCH@" ]; then
  echo "This bundle is for Rocky / Alma / RHEL 9 on @ARCH@; this is ${PRETTY_NAME:-unknown} on $(uname -m)." >&2
  exit 1
fi
if [ ! -d /opt/raven ] && [ ! -d /crw/raven ] && [ -z "${RAVEN_HOME:-}" ]; then
  echo "C4 Raven is not installed here. Install Raven first, then run this again. Nothing was changed." >&2
  exit 1
fi

echo "Checking the bundle is intact..."
(cd "$HERE" && sha256sum --quiet -c SHA256SUMS)

# A database from MongoDB 5+ on a CPU without AVX: stop before anything is
# installed (install-fedhub.sh checks the same).
if [ "${RAVEN_FEDHUB_NEW_DATABASE:-0}" != 1 ] && [ -e /var/lib/fedhub-docker-mongodb/WiredTiger ] && [ ! -e /var/lib/fedhub-mongodb44/db/WiredTiger ] \
   && [ "@ARCH@" = x86_64 ] && grep -qE '^flags[[:space:]]*:' /proc/cpuinfo && ! grep -qw avx /proc/cpuinfo; then
  echo "Federation Hub's database in /var/lib/fedhub-docker-mongodb was made by MongoDB 5 or newer," >&2
  echo "which needs a CPU with AVX, and this CPU has none. Set the VM's CPU type to" >&2
  echo "\"host\" (or any type that passes AVX through), start it again and re-run." >&2
  echo "Or leave that database where it is and start with a new, empty one:" >&2
  echo "  sudo RAVEN_FEDHUB_NEW_DATABASE=1 $0" >&2
  echo "Nothing was changed." >&2
  exit 1
fi

export RAVEN_OFFLINE_INSTALL=1 RAVEN_FEDHUB_IMAGES="$HERE/images"
# An existing hub keeps its engine (install-fedhub.sh sees to it), so Podman is
# only installed where there is no Docker.
PACKAGES=()
command -v podman >/dev/null || command -v docker >/dev/null || PACKAGES+=(podman)
command -v unzip >/dev/null || PACKAGES+=(unzip)
if [ "${#PACKAGES[@]}" -gt 0 ]; then
  echo "Installing ${PACKAGES[*]} from the bundle..."
  dnf install -y -q --disablerepo='*' --repofrompath="fedhub-offline,file://$HERE/repo" --enablerepo=fedhub-offline \
    --nogpgcheck --setopt=install_weak_deps=False "${PACKAGES[@]}"
fi

rm -rf "$UPDATER_DIR.new"
mkdir -p "$(dirname "$UPDATER_DIR")"
cp -r "$HERE/updater" "$UPDATER_DIR.new"
chmod -R u=rwX,go=rX "$UPDATER_DIR.new"
rm -rf "$UPDATER_DIR"
mv "$UPDATER_DIR.new" "$UPDATER_DIR"
cd "$UPDATER_DIR"
exec bash ./install-fedhub.sh "$@"
