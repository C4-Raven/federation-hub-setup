#!/bin/bash
# Federation Hub bundle @VERSION@ for Ubuntu @SUITE@ (@ARCH@): offline installer.
#
#   sudo ./install.sh [--artifact /path/to/takserver-fed-hub_<ver>_all.deb] [--host NAME] [--yes]
#
# Adds TAK Federation Hub to a C4 Raven server with no internet, and connects
# Raven to it. This bundle is NOT Federation Hub: it only holds what the hub
# needs (MongoDB, mongosh and Java in ./repo, the set-up in ./updater).
# Federation Hub itself is the TAK.gov Federation Hub file,
# takserver-fed-hub_<ver>_all.deb, which you download from tak.gov yourself.
#
# Put that file in your ~/Downloads folder and it is found. If it is not
# there you are asked for it. --artifact gives its path instead.
# --host is the name or IP address other servers (and Raven) connect to
# (asked if not given and not remembered from an earlier run).
#
# Safe to re-run: every step only does what is missing. Run it with a newer
# TAK.gov Federation Hub file to upgrade the hub.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$HERE/repo"
# install-fedhub.sh must run from a folder the raven user can enter (it runs
# some steps as raven); the bundle may sit in a private home directory.
UPDATER_DIR=/usr/local/lib/c4raven-fedhub-offline/updater
PACKAGES=(mongodb-org mongodb-mongosh openjdk-17-jdk openjdk-25-jre-headless)

ARGS=("$@")
ARTIFACT="${RAVEN_FEDHUB_ARTIFACT:-${RAVEN_FEDHUB_DEB:-}}"
PASS=()
while [ "$#" -gt 0 ]; do
  case "$1" in
    --artifact|--deb) [ "$#" -ge 2 ] || { echo "$1 needs a path" >&2; exit 1; }; ARTIFACT=$2; shift 2 ;;
    --artifact=*|--deb=*) ARTIFACT=${1#*=}; shift ;;
    --host) [ "$#" -ge 2 ] || { echo "--host needs a name" >&2; exit 1; }; PASS+=(--host "$2"); shift 2 ;;
    --host=*) PASS+=("$1"); shift ;;
    --yes|-y) PASS+=(--yes); shift ;;
    -h|--help) sed -n '2,/^set -euo/p' "$0" | sed '$d' | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "unknown argument: $1 (see --help)" >&2; exit 1 ;;
  esac
done

if [ "$(id -u)" != 0 ]; then
  echo "Run as root: sudo $0 ${ARGS[*]-}" >&2
  exit 1
fi
case "$HERE" in
  *[[:space:]]*) echo "apt cannot read a repository from a path with spaces ($HERE)." >&2
                 echo "Move the bundle folder somewhere without spaces (e.g. /root or /srv) and re-run." >&2
                 exit 1 ;;
esac
# The invoking user (sudo sets HOME to /root on Ubuntu), for ~ and ~/Downloads.
USER_HOME=""
[ -n "${SUDO_USER:-}" ] && USER_HOME=$(getent passwd "$SUDO_USER" | cut -d: -f6 || true)

# shellcheck source=/dev/null
. /etc/os-release
if [ "${VERSION_CODENAME:-}" != "@SUITE@" ]; then
  echo "This Federation Hub bundle is for Ubuntu @SUITE@. This server is ${PRETTY_NAME:-unknown}." >&2
  echo "Get the Federation Hub bundle made for it: federation-hub-offline_<version>_<system>.tar" >&2
  echo "(noble = Ubuntu 24.04, questing = 25.10, resolute = 26.04, el9 = Rocky/Alma/RHEL 9)." >&2
  exit 1
fi
HAVE_ARCH="$(dpkg --print-architecture)"
if [ "$HAVE_ARCH" != "@ARCH@" ]; then
  echo "This Federation Hub bundle is for @ARCH@. This server is $HAVE_ARCH." >&2
  exit 1
fi
if [ ! -d /run/systemd/system ] && [ "${RAVEN_SKIP_SYSTEMD_CHECK:-0}" != 1 ]; then
  echo "This installer needs systemd running as PID 1. Nothing was changed." >&2
  exit 1
fi

# --- Raven must already be here --------------------------------------------
pkg_ok() { dpkg-query -W -f='${db:Status-Abbrev}' "$1" 2>/dev/null | grep -q '^ii'; }
if pkg_ok c4raven-tak && ! pkg_ok c4raven-server; then
  echo "This server runs Raven on top of TAK Server (c4raven-tak). There, federation is" >&2
  echo "TAK Server's own. This bundle is for a Raven server on its own. Nothing was changed." >&2
  exit 1
fi
RAVEN_ACCT_HOME=$(getent passwd "${RAVEN_USER:-raven}" 2>/dev/null | cut -d: -f6 || true)
if ! pkg_ok c4raven-server && [ ! -d /opt/raven ] && [ ! -d /crw/raven ] && [ -z "${RAVEN_HOME:-}" ] \
   && { [ -z "$RAVEN_ACCT_HOME" ] || [ "$RAVEN_ACCT_HOME" = / ] || [ ! -d "$RAVEN_ACCT_HOME" ]; }; then
  echo "C4 Raven is not installed here. Install the Raven server bundle first" >&2
  echo "(c4raven-server-offline_<version>_@SUITE@_@ARCH@.tar), then run this again." >&2
  echo "Nothing was changed." >&2
  exit 1
fi

echo "Checking the Federation Hub bundle is complete..."
(cd "$HERE" && sha256sum --quiet -c SHA256SUMS)

# A database from MongoDB 5+ on a CPU without AVX: stop before anything is
# installed (install-fedhub.sh checks the same).
if [ "${RAVEN_FEDHUB_NEW_DATABASE:-0}" != 1 ] && [ -e /var/lib/mongodb/WiredTiger ] && [ ! -e /var/lib/fedhub-mongodb44/db/WiredTiger ] \
   && [ "@ARCH@" = amd64 ] && grep -qE '^flags[[:space:]]*:' /proc/cpuinfo && ! grep -qw avx /proc/cpuinfo && ! systemctl is-active --quiet mongod; then
  echo "Federation Hub's database in /var/lib/mongodb was made by MongoDB 5 or newer," >&2
  echo "which needs a CPU with AVX, and this CPU has none. Set the VM's CPU type to" >&2
  echo "\"host\" (or any type that passes AVX through), start it again and re-run." >&2
  echo "Or leave that database where it is and start with a new, empty one:" >&2
  echo "  sudo RAVEN_FEDHUB_NEW_DATABASE=1 $0" >&2
  echo "Nothing was changed." >&2
  exit 1
fi

# MongoDB 5+ needs AVX on x86 and dies at start without it. install-fedhub.sh
# then uses MongoDB 4.4 in a container, from ./images, so Podman is installed
# instead of MongoDB (unless a container engine is already here). A hub that
# already uses 4.4 keeps it on any CPU. (MongoDB 8's refusal of Linux
# 6.19-7.0.13 kernels, e.g. Ubuntu 26.04's, is handled by install-fedhub.sh.)
if [ -e /var/lib/fedhub-mongodb44/db/WiredTiger ] \
   || { [ "@ARCH@" = amd64 ] && grep -qE '^flags[[:space:]]*:' /proc/cpuinfo 2>/dev/null && ! grep -qw avx /proc/cpuinfo \
        && ! systemctl is-active --quiet mongod; }; then
  echo "The hub's database will be MongoDB 4.4 in a container (this CPU has no AVX, or the hub already uses it)."
  PACKAGES=(openjdk-17-jdk openjdk-25-jre-headless)
  # Snap's Docker can't be used: it can't mount the database folder.
  case "$(command -v podman || command -v docker || true)" in
    ""|/snap/*) PACKAGES+=(podman crun netavark aardvark-dns) ;;
  esac
fi
export RAVEN_FEDHUB_IMAGES="$HERE/images"

# --- the TAK.gov Federation Hub .deb ---------------------------------------
is_hub_deb() { [ "$(dpkg-deb -f "$1" Package 2>/dev/null || true)" = takserver-fed-hub ]; }

# As typed or dragged into a terminal: trim, drop one pair of quotes,
# expand ~ (the invoking user's home, not root's) and ~user.
clean_path() {
  local p=$1 u rest h
  p="${p#"${p%%[![:space:]]*}"}"; p="${p%"${p##*[![:space:]]}"}"
  case "$p" in \'*\') p=${p:1:${#p}-2} ;; \"*\") p=${p:1:${#p}-2} ;; esac
  case "$p" in
    "~"|"~/"*) p="${USER_HOME:-$HOME}${p:1}" ;;
    "~"*) u=${p:1}; u=${u%%/*}; rest=${p:$((${#u}+1))}
          h=$(getent passwd "$u" | cut -d: -f6 || true)
          [ -n "$h" ] && p="$h$rest" ;;
  esac
  printf '%s\n' "$p"
}

# The invoking user's Downloads folder (root's own when run as root without sudo).
DOWNLOADS="${USER_HOME:-$HOME}/Downloads"

# find_deb -- the newest takserver-fed-hub .deb in $DOWNLOADS (three levels deep).
find_deb() {
  local f best=""
  [ -d "$DOWNLOADS" ] || return 1
  while IFS= read -r f; do
    is_hub_deb "$f" || continue
    if [ -z "$best" ] || dpkg --compare-versions "$(dpkg-deb -f "$f" Version)" gt "$(dpkg-deb -f "$best" Version)"; then
      best=$f
    fi
  done < <(find "$DOWNLOADS" -maxdepth 3 -type f -name 'takserver-fed-hub*.deb' 2>/dev/null)
  [ -n "$best" ] && printf '%s\n' "$best"
}

TTY=/dev/tty
(: < "$TTY") 2>/dev/null || TTY=""

if [ -z "$ARTIFACT" ]; then
  ARTIFACT=$(find_deb || true)
  if [ -n "$ARTIFACT" ]; then
    echo "Found the TAK.gov Federation Hub file in $DOWNLOADS: $(basename "$ARTIFACT") ($(dpkg-deb -f "$ARTIFACT" Version))"
  elif [ -n "$TTY" ]; then
    echo
    echo "The TAK.gov Federation Hub file is missing. It is not in this bundle."
    echo "Download takserver-fed-hub_<version>_all.deb from tak.gov on a computer"
    echo "with internet. Copy it to $DOWNLOADS, then press Enter."
    echo "Or type (or drag in) the path to the file and press Enter. Type 'skip' to stop."
    exec 3< "$TTY"
    while :; do
      read -r -u 3 -p "TAK.gov Federation Hub file [Enter = look in $DOWNLOADS again]: " ans || ans=skip
      ans=$(clean_path "$ans")
      case "$ans" in
        skip|q|quit) echo "Stopped. Nothing was changed."; exit 2 ;;
        "")
          ARTIFACT=$(find_deb || true)
          if [ -n "$ARTIFACT" ]; then
            echo "Found: $ARTIFACT ($(dpkg-deb -f "$ARTIFACT" Version))"; break
          fi
          echo "  Still no takserver-fed-hub_<version>_all.deb in $DOWNLOADS." ;;
        *)
          if [ ! -f "$ans" ]; then
            echo "  There is no file at $ans"
          elif ! is_hub_deb "$ans"; then
            echo "  $ans is not the TAK.gov Federation Hub .deb (the Docker .zip does not work offline)."
          else
            ARTIFACT=$ans; break
          fi ;;
      esac
    done
    exec 3<&-
  else
    echo "The TAK.gov Federation Hub file is missing, and there is no terminal to ask for it." >&2
    echo "Copy takserver-fed-hub_<version>_all.deb from tak.gov to $DOWNLOADS and run this again," >&2
    echo "or run: sudo $0 --artifact /path/to/takserver-fed-hub_<version>_all.deb" >&2
    exit 2
  fi
fi
ARTIFACT=$(clean_path "$ARTIFACT")
[ -f "$ARTIFACT" ] || { echo "There is no file at $ARTIFACT" >&2; exit 1; }
ARTIFACT=$(readlink -f "$ARTIFACT")
case "$ARTIFACT" in
  *.zip) echo "$ARTIFACT is the Docker .zip, which needs the internet to build. Bring takserver-fed-hub_<version>_all.deb from tak.gov instead." >&2; exit 1 ;;
  *.rpm) echo "$ARTIFACT is the Rocky / RHEL file. On Ubuntu, bring takserver-fed-hub_<version>_all.deb from tak.gov." >&2; exit 1 ;;
esac
is_hub_deb "$ARTIFACT" || { echo "$ARTIFACT is not the TAK.gov Federation Hub .deb (takserver-fed-hub_<version>_all.deb)." >&2; exit 1; }

# --- network guard (as the Raven offline bundle) -----------------------------
# Nothing below should need the internet. Anything that still tries fails at
# once on a closed local port instead of hanging. RAVEN_OFFLINE_GUARD=0 turns
# this off.
export RAVEN_OFFLINE_INSTALL=1
if [ "${RAVEN_OFFLINE_GUARD:-1}" != 0 ]; then
  GUARD=http://127.0.0.1:9
  export http_proxy=$GUARD https_proxy=$GUARD HTTP_PROXY=$GUARD HTTPS_PROXY=$GUARD
  export ftp_proxy=$GUARD all_proxy=$GUARD ALL_PROXY=$GUARD
  export no_proxy=127.0.0.1,localhost,::1 NO_PROXY=127.0.0.1,localhost,::1
fi

# --- MongoDB, mongosh, Java and the hub package, from ./repo only -------------
LIST=$(mktemp /tmp/fedhub-offline.XXXXXX.list)
trap 'rm -f "$LIST"' EXIT
echo "deb [trusted=yes] file:$REPO ./" > "$LIST"
chmod 644 "$LIST"
APT=(apt-get
  -o DPkg::Lock::Timeout=600
  -o Dir::Etc::SourceList="$LIST"
  -o Dir::Etc::SourceParts=-
  -o APT::Get::List-Cleanup=false
  -o APT::Sandbox::User=root)

echo
echo "Installing ${PACKAGES[*]} and Federation Hub $(dpkg-deb -f "$ARTIFACT" Version) from the bundle..."
"${APT[@]}" update -q
DEBIAN_FRONTEND=noninteractive "${APT[@]}" install -y -q --no-install-recommends \
  "${PACKAGES[@]}" "$ARTIFACT" || {
  echo >&2
  echo "Installing the packages failed (see above). Fix the cause and run it again: sudo $0 ${ARGS[*]-}" >&2
  exit 1
}

# --- the setup itself: c4raven-updater's install-fedhub.sh -------------------
rm -rf "$UPDATER_DIR.new"
mkdir -p "$(dirname "$UPDATER_DIR")"
cp -a "$HERE/updater" "$UPDATER_DIR.new"
chown -R root:root "$UPDATER_DIR.new"
chmod -R u=rwX,go=rX "$UPDATER_DIR.new"
rm -rf "$UPDATER_DIR"
mv "$UPDATER_DIR.new" "$UPDATER_DIR"

echo
echo "Setting up Federation Hub and connecting Raven to it..."
RC=0
if [ -n "$TTY" ]; then
  (cd "$UPDATER_DIR" && bash ./install-fedhub.sh --artifact "$ARTIFACT" ${PASS[@]+"${PASS[@]}"}) < "$TTY" || RC=$?
else
  (cd "$UPDATER_DIR" && bash ./install-fedhub.sh --artifact "$ARTIFACT" --yes ${PASS[@]+"${PASS[@]}"}) < /dev/null || RC=$?
fi

echo
case "$RC" in
  0) echo "Federation Hub is installed."
     echo "Check it any time with: sudo RAVEN_OFFLINE_INSTALL=1 $UPDATER_DIR/install-fedhub.sh --check" ;;
  2) echo "Federation Hub setup was skipped. MongoDB, Java and Federation Hub are installed."
     echo "Run it again to finish: sudo $0 ${ARGS[*]-}" ;;
  *) echo "Federation Hub setup did not finish (see above). Everything done so far is kept."
     echo "Fix the cause and run it again: sudo $0 ${ARGS[*]-}" ;;
esac
exit "$RC"
