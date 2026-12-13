Federation Hub @VERSION@ -- offline install bundle for Rocky / Alma / RHEL 9 (@ARCH@)
==================================================================================

Adds TAK Federation Hub to a C4 Raven server that has no internet access, and
connects Raven to it. Install Raven first; this bundle does the rest.

  repo/            Podman, unzip and everything they need
  images/          the public base images the hub's containers are made from
  updater/         c4raven-updater (its install-fedhub.sh does the setup)
  install-el9.sh   installs from this folder only, then sets up the hub
  MANIFEST         what is inside
  SHA256SUMS       checksums install-el9.sh verifies before doing anything

THIS .tar IS NOT FEDERATION HUB. You need two files:
  1. this .tar (Podman, container images and the setup scripts), and
  2. the Federation Hub Docker release (.zip) from tak.gov (Federation Hub itself).

NOT included: Federation Hub itself. It is licensed. On a connected machine,
download the Federation Hub DOCKER release (.zip) from tak.gov and carry it
over with this .tar. (The .deb is for Ubuntu and Debian.)

Install:

  tar -xf federation-hub-offline_@VERSION@_el9_@ARCH@.tar
  cd federation-hub-offline_@VERSION@_el9_@ARCH@
  sudo ./install-el9.sh

Put the .zip in your ~/Downloads folder and it is picked up, or give its path:

  sudo ./install-el9.sh --artifact /path/to/the.zip

You will be asked for the hub's host: the name or IP address other servers (and
Raven) connect to. With no DNS, give the server's IP address.

Virtual machines: any processor type Rocky 9 boots on will do. Without AVX the
hub's database is MongoDB 4.4, which no longer gets security fixes; it only
accepts connections from the hub's own container network, with a password.

Check it later:
  sudo /usr/local/lib/c4raven-fedhub-offline/updater/install-fedhub.sh --check
