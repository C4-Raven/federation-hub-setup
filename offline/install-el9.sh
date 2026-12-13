#!/bin/bash
# Federation Hub bundle @VERSION@ for Rocky / Alma / RHEL 9 (@ARCH@): offline installer.
#
#   sudo ./install-el9.sh [--artifact /path/to/the-TAK.gov-file] [--host NAME] [--yes]
#
# Adds TAK Federation Hub to a C4 Raven server with no internet, and connects
# Raven to it. This bundle is NOT Federation Hub: it only holds what the hub
# needs. Federation Hub itself is the TAK.gov Federation Hub file, which you
# download from tak.gov yourself:
#
#   takserver-fed-hub-<version>.noarch.rpm    (best: runs as a normal service)
#   or the Docker release .zip                (runs in Podman containers)
#
# Put that file in your ~/Downloads folder and it is found. If it is not
# there you are asked for it. --artifact gives its path instead.
# --host is the name or IP address other servers (and Raven) connect to.
#
# With the .rpm: MongoDB 8.0, mongosh and Java 17 come from ./repo. On a CPU
# without AVX the database is MongoDB 4.4 in Podman (Podman from ./repo, the
# image from ./images). With the .zip: Podman from ./repo, base images from
# ./images. The setup itself is c4raven-updater's install-fedhub.sh (./updater).
#
# Safe to re-run: every step only does what is missing. Run it with a newer
# TAK.gov Federation Hub file to upgrade the hub.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# install-fedhub.sh runs some steps as the raven user, who must be able to
# enter its folder; the bundle may sit in a private home directory.
UPDATER_DIR=/usr/local/lib/c4raven-fedhub-offline/updater
HUB_PKG=takserver-fed-hub

ARGS=("$@")
FILE="${RAVEN_FEDHUB_ARTIFACT:-${RAVEN_FEDHUB_DEB:-}}"
PASS=()
while [ "$#" -gt 0 ]; do
  case "$1" in
    --artifact|--deb) [ "$#" -ge 2 ] || { echo "$1 needs the path to the TAK.gov Federation Hub file" >&2; exit 1; }; FILE=$2; shift 2 ;;
    --artifact=*|--deb=*) FILE=${1#*=}; shift ;;
    --host) [ "$#" -ge 2 ] || { echo "--host needs a name or IP address" >&2; exit 1; }; PASS+=(--host "$2"); shift 2 ;;
    --host=*) PASS+=("$1"); shift ;;
    --yes|-y) PASS+=(--yes); shift ;;
    -h|--help) sed -n '2,/^set -euo/p' "$0" | sed '$d' | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "Unknown option: $1 (see --help)" >&2; exit 1 ;;
  esac
done

if [ "$(id -u)" != 0 ]; then echo "Run it with sudo: sudo $0 ${ARGS[*]-}" >&2; exit 1; fi
# shellcheck source=/dev/null
. /etc/os-release
case " ${ID:-} ${ID_LIKE:-} " in *" rhel "*) el=${VERSION_ID%%.*} ;; *) el="" ;; esac
if [ "$el" != 9 ] || [ "$(uname -m)" != "@ARCH@" ]; then
  echo "This Federation Hub bundle is for Rocky / Alma / RHEL 9 on @ARCH@." >&2
  echo "This server is ${PRETTY_NAME:-unknown} on $(uname -m). Get the bundle made for it" >&2
  echo "(Ubuntu: federation-hub-offline_<version>_<noble|questing|resolute>_amd64.tar)." >&2
  exit 1
fi
if [ ! -d /opt/raven ] && [ ! -d /crw/raven ] && [ -z "${RAVEN_HOME:-}" ]; then
  echo "C4 Raven is not installed here. Install the Raven server bundle first" >&2
  echo "(c4raven-server-offline_<version>_el9_@ARCH@.tar), then run this again. Nothing was changed." >&2
  exit 1
fi
case "$HERE" in
  *[[:space:]]*) echo "dnf can't read packages from a folder with a space in its name ($HERE)." >&2
                 echo "Move the bundle folder somewhere without spaces (for example /root) and run it again." >&2
                 exit 1 ;;
esac

# The person who ran sudo, for ~ and ~/Downloads.
USER_HOME=""
[ -n "${SUDO_USER:-}" ] && USER_HOME=$(getent passwd "$SUDO_USER" | cut -d: -f6 || true)
DOWNLOADS="${USER_HOME:-$HOME}/Downloads"

echo "Checking the bundle is complete..."
(cd "$HERE" && sha256sum --quiet -c SHA256SUMS)

# --- what is here already ------------------------------------------------------
# (rpm -q prints "package ... is not installed" on stdout when it isn't.)
installed_rpm() { local v; v=$(rpm -q --qf '%{VERSION}-%{RELEASE}' "$HUB_PKG" 2>/dev/null) && printf '%s' "$v"; return 0; }
HAVE_RPM=$(installed_rpm)
# A hub from the Docker .zip (install-fedhub.sh unpacks each release in /opt/fedhub-docker/<ver>).
HAVE_DOCKER=0
if [ -z "$HAVE_RPM" ] && compgen -G "/opt/fedhub-docker/*/docker/Dockerfile.fedhub" >/dev/null; then HAVE_DOCKER=1; fi

no_avx() { [ "@ARCH@" = x86_64 ] && grep -qE '^flags[[:space:]]*:' /proc/cpuinfo 2>/dev/null && ! grep -qw avx /proc/cpuinfo; }
mongod_running() { systemctl is-active --quiet mongod 2>/dev/null; }

# --- the TAK.gov Federation Hub file -------------------------------------------
# kind FILE -> rpm, zip, deb or nothing.
kind() {
  case "$(basename "$1" | tr '[:upper:]' '[:lower:]')" in
    *.rpm) [ "$(rpm -qp --qf '%{NAME}' "$1" 2>/dev/null || true)" = "$HUB_PKG" ] && echo rpm ;;
    *.zip) python3 -I - "$1" >/dev/null 2>&1 <<'PY' && echo zip
import sys, zipfile
names = zipfile.ZipFile(sys.argv[1]).namelist()
sys.exit(0 if any(n.endswith("tak/version.txt") for n in names) and any(n.endswith("docker/Dockerfile.fedhub") for n in names) else 1)
PY
           ;;
    *.deb) echo deb ;;
  esac
  return 0
}
rpm_version() { rpm -qp --qf '%{VERSION}-%{RELEASE}' "$1" 2>/dev/null || true; }
# newest: of "version<TAB>path" lines, the path with the highest version.
newest() { sort -t "$(printf '\t')" -k1,1V | tail -n 1 | cut -f2-; }

# find_file -- the best TAK.gov Federation Hub file in $DOWNLOADS (three levels
# deep): the newest .rpm, else the newest Docker .zip. A hub that already runs
# from the .zip keeps using the .zip (the two can't run side by side).
find_file() {
  local f rpms="" zips=""
  [ -d "$DOWNLOADS" ] || return 0
  while IFS= read -r f; do
    case "$(kind "$f")" in
      rpm) rpms+="$(rpm_version "$f")"$'\t'"$f"$'\n' ;;
      zip) zips+="$(basename "$f")"$'\t'"$f"$'\n' ;;
    esac
  done < <(find "$DOWNLOADS" -maxdepth 3 -type f \( -iname '*fed*hub*.rpm' -o -iname '*fed*hub*.zip' \) 2>/dev/null)
  if [ "$HAVE_DOCKER" = 1 ]; then
    [ -n "$zips" ] && printf '%s' "$zips" | newest
  elif [ -n "$rpms" ]; then printf '%s' "$rpms" | newest
  elif [ -n "$zips" ]; then printf '%s' "$zips" | newest
  fi
  return 0
}
deb_hint() {
  local d
  d=$(find "$DOWNLOADS" -maxdepth 3 -type f -iname '*fed*hub*.deb' 2>/dev/null | head -n 1 || true)
  [ -z "$d" ] || echo "  $d is for Ubuntu. On Rocky, bring the .rpm (or the Docker .zip) from tak.gov."
}

# As typed or dragged into a terminal: trim, drop one pair of quotes, expand ~.
clean_path() {
  local p=$1
  p="${p#"${p%%[![:space:]]*}"}"; p="${p%"${p##*[![:space:]]}"}"
  case "$p" in \'*\') p=${p:1:${#p}-2} ;; \"*\") p=${p:1:${#p}-2} ;; esac
  case "$p" in "~"|"~/"*) p="${USER_HOME:-$HOME}${p:1}" ;; esac
  printf '%s\n' "$p"
}

TTY=/dev/tty
(: < "$TTY") 2>/dev/null || TTY=""

if [ -z "$FILE" ]; then
  FILE=$(find_file)
  if [ -n "$FILE" ]; then
    echo "Found the TAK.gov Federation Hub file: $FILE"
  elif [ -n "$HAVE_RPM" ] || [ "$HAVE_DOCKER" = 1 ]; then
    echo "No new TAK.gov Federation Hub file in $DOWNLOADS: checking and finishing the hub that is already installed."
  elif [ -n "$TTY" ]; then
    echo
    echo "The TAK.gov Federation Hub file is missing. It is not in this bundle."
    echo "Download it from tak.gov on a computer with internet:"
    echo "  takserver-fed-hub-<version>.noarch.rpm  (best), or the Federation Hub Docker .zip"
    echo "Copy it to $DOWNLOADS, then press Enter."
    echo "Or type (or drag in) the path to the file and press Enter. Type 'skip' to stop."
    deb_hint
    exec 3< "$TTY"
    while :; do
      read -r -u 3 -p "TAK.gov Federation Hub file [Enter = look in $DOWNLOADS again]: " ans || ans=skip
      ans=$(clean_path "$ans")
      case "$ans" in
        skip|q|quit) echo "Stopped. Nothing was changed."; exit 2 ;;
        "")
          FILE=$(find_file)
          [ -n "$FILE" ] && { echo "Found: $FILE"; break; }
          echo "  Still no .rpm or Docker .zip from tak.gov in $DOWNLOADS."
          deb_hint ;;
        *)
          if [ ! -f "$ans" ]; then echo "  There is no file at $ans"
          else
            case "$(kind "$ans")" in
              rpm|zip) FILE=$ans; break ;;
              deb) echo "  That .deb is for Ubuntu. On Rocky, bring the .rpm (or the Docker .zip) from tak.gov." ;;
              *) echo "  $ans is not the TAK.gov Federation Hub .rpm or Docker .zip." ;;
            esac
          fi ;;
      esac
    done
    exec 3<&-
  else
    echo "The TAK.gov Federation Hub file is missing, and there is no terminal to ask for it." >&2
    echo "Copy takserver-fed-hub-<version>.noarch.rpm (or the Docker .zip) from tak.gov to $DOWNLOADS" >&2
    echo "and run this again, or run: sudo $0 --artifact /path/to/the/file" >&2
    deb_hint >&2
    exit 2
  fi
fi

KIND=""
if [ -n "$FILE" ]; then
  FILE=$(clean_path "$FILE")
  [ -f "$FILE" ] || { echo "There is no file at $FILE" >&2; exit 1; }
  FILE=$(readlink -f "$FILE")
  KIND=$(kind "$FILE")
  case "$KIND" in
    rpm|zip) ;;
    deb) echo "$FILE is the Ubuntu package. On Rocky / Alma / RHEL, bring the .rpm (or the Docker .zip) from tak.gov." >&2; exit 1 ;;
    *) echo "$FILE is not the TAK.gov Federation Hub .rpm or Docker .zip." >&2; exit 1 ;;
  esac
  if [ "$KIND" = rpm ] && [ "$HAVE_DOCKER" = 1 ]; then
    echo "Federation Hub already runs here from the Docker .zip, and the .rpm can't run next to it" >&2
    echo "(both use ports 9100-9102). Bring the newer Docker .zip instead. Nothing was changed." >&2
    exit 1
  fi
fi
# What install-fedhub.sh will do (an existing hub keeps its form).
FORM=$KIND
[ -n "$FORM" ] || { [ -n "$HAVE_RPM" ] && FORM=rpm; } || FORM=zip

# --- a database this CPU can't open: stop before anything is installed ---------
# (install-fedhub.sh checks the same.) MongoDB 5+ needs AVX on x86.
if [ "${RAVEN_FEDHUB_NEW_DATABASE:-0}" != 1 ] && [ ! -e /var/lib/fedhub-mongodb44/db/WiredTiger ] && no_avx; then
  db=""
  if [ "$FORM" = zip ] && [ -e /var/lib/fedhub-docker-mongodb/WiredTiger ]; then db=/var/lib/fedhub-docker-mongodb
  elif [ "$FORM" = rpm ] && [ -e /var/lib/mongodb/WiredTiger ] && ! mongod_running; then db=/var/lib/mongodb
  fi
  if [ -n "$db" ]; then
    echo "Federation Hub's database in $db was made by MongoDB 5 or newer," >&2
    echo "which needs a CPU with AVX, and this CPU has none. Set the VM's CPU type to" >&2
    echo "\"host\" (or any type that passes AVX through), start it again and re-run." >&2
    echo "Or leave that database where it is and start with a new, empty one:" >&2
    echo "  sudo RAVEN_FEDHUB_NEW_DATABASE=1 $0 ${ARGS[*]-}" >&2
    echo "Nothing was changed." >&2
    exit 1
  fi
fi

# --- packages from ./repo only ------------------------------------------------
PACKAGES=()
add_podman() {
  if command -v podman >/dev/null; then
    # Container names on podman networks (install-fedhub.sh would ask the internet for it).
    [ -x /usr/libexec/podman/aardvark-dns ] || PACKAGES+=(aardvark-dns)
  elif ! command -v docker >/dev/null; then
    PACKAGES+=(podman aardvark-dns)
  fi
}
if [ "$FORM" = zip ]; then
  add_podman
  command -v unzip >/dev/null || PACKAGES+=(unzip)
else
  # MongoDB 4.4 in Podman where MongoDB 8 can't run (no AVX), or where the hub
  # already uses it; else MongoDB 8.0. A MongoDB already here is left as it is
  # (install-fedhub.sh checks it fits the database).
  if [ -e /var/lib/fedhub-mongodb44/db/WiredTiger ] || { no_avx && ! mongod_running; }; then
    echo "The hub's database will be MongoDB 4.4 in a container (this CPU has no AVX, or the hub already uses it)."
    add_podman
  else
    command -v mongod >/dev/null || PACKAGES+=(mongodb-org)
  fi
  command -v mongosh >/dev/null || PACKAGES+=(mongodb-mongosh)
  # Java 17 runs 5.8, Java 25 runs 5.9: both, so install-fedhub.sh can pick
  # the one the hub's jars were built for without a download.
  ls -d /usr/lib/jvm/java-17-openjdk* >/dev/null 2>&1 || PACKAGES+=(java-17-openjdk-headless)
  ls -d /usr/lib/jvm/java-25-openjdk* >/dev/null 2>&1 || PACKAGES+=(java-25-openjdk-headless)
  command -v semanage >/dev/null || PACKAGES+=(policycoreutils-python-utils)
  command -v matchpathcon >/dev/null || PACKAGES+=(libselinux-utils)
  # The package itself, in the same step, so dnf takes what it asks for from
  # ./repo too. Not when this version or a newer one is installed
  # (install-fedhub.sh explains how to go back to an older one).
  if [ -n "$FILE" ]; then
    want=$(rpm_version "$FILE")
    if [ -z "$HAVE_RPM" ] || { [ "$want" != "$HAVE_RPM" ] && [ "$(printf '%s\n%s\n' "$want" "$HAVE_RPM" | sort -V | tail -n 1)" = "$want" ]; }; then
      PACKAGES+=("$FILE")
    fi
  fi
fi

# --- no internet from here on ---------------------------------------------------
# Anything that still tries fails at once on a closed local port instead of
# hanging. RAVEN_OFFLINE_GUARD=0 turns this off.
export RAVEN_OFFLINE_INSTALL=1 RAVEN_FEDHUB_IMAGES="$HERE/images"
if [ "${RAVEN_OFFLINE_GUARD:-1}" != 0 ]; then
  GUARD=http://127.0.0.1:9
  export http_proxy=$GUARD https_proxy=$GUARD HTTP_PROXY=$GUARD HTTPS_PROXY=$GUARD
  export ftp_proxy=$GUARD all_proxy=$GUARD ALL_PROXY=$GUARD
  export no_proxy=127.0.0.1,localhost,::1 NO_PROXY=127.0.0.1,localhost,::1
fi

if [ "${#PACKAGES[@]}" -gt 0 ]; then
  echo
  echo "Installing from the bundle: ${PACKAGES[*]##*/}"
  # TAK.gov's signing key is not on this server; the bundle's own packages
  # were checked when it was built, and the bundle by SHA256SUMS above.
  dnf install -y -q --disablerepo='*' --repofrompath="fedhub-offline,file://$HERE/repo" --enablerepo=fedhub-offline \
    --nogpgcheck --setopt=install_weak_deps=False "${PACKAGES[@]}" || {
    echo >&2
    echo "Installing the packages failed (see above). Fix the cause and run it again: sudo $0 ${ARGS[*]-}" >&2
    exit 1
  }
fi

# --- the setup itself: c4raven-updater's install-fedhub.sh -------------------
rm -rf "$UPDATER_DIR.new"
mkdir -p "$(dirname "$UPDATER_DIR")"
cp -r "$HERE/updater" "$UPDATER_DIR.new"
chown -R root:root "$UPDATER_DIR.new"
chmod -R u=rwX,go=rX "$UPDATER_DIR.new"
rm -rf "$UPDATER_DIR"
mv "$UPDATER_DIR.new" "$UPDATER_DIR"

echo
echo "Setting up Federation Hub and connecting Raven to it..."
SETUP=(bash ./install-fedhub.sh ${FILE:+--artifact "$FILE"} ${PASS[@]+"${PASS[@]}"})
RC=0
if [ -n "$TTY" ]; then
  (cd "$UPDATER_DIR" && "${SETUP[@]}") < "$TTY" || RC=$?
else
  (cd "$UPDATER_DIR" && "${SETUP[@]}" --yes) < /dev/null || RC=$?
fi

echo
case "$RC" in
  0) echo "Federation Hub is installed."
     echo "Check it any time with: sudo RAVEN_OFFLINE_INSTALL=1 $UPDATER_DIR/install-fedhub.sh --check" ;;
  2) echo "Federation Hub setup was skipped. Run it again to finish: sudo $0 ${ARGS[*]-}" ;;
  *) echo "Federation Hub setup did not finish (see above). Everything done so far is kept."
     echo "Fix the cause and run it again: sudo $0 ${ARGS[*]-}" ;;
esac
exit "$RC"
