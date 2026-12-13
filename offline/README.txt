Federation Hub @VERSION@ -- offline install bundle for Ubuntu @SUITE@ (@ARCH@)
===========================================================================

Adds TAK Federation Hub to a C4 Raven server that has no internet access,
and connects Raven to it. Install Raven first (the c4raven-server-offline
bundle); this bundle does the rest.

  repo/        MongoDB 8.0, mongosh, openjdk-17-jdk and everything they need
  images/      MongoDB 4.4, for CPUs without AVX (amd64)
  updater/     c4raven-updater (its install-fedhub.sh does the setup)
  install.sh   installs from repo/ only, then sets up the hub
  MANIFEST     exact package versions inside
  SHA256SUMS   checksums install.sh verifies before doing anything

THIS .tar IS NOT FEDERATION HUB. You need two files:
  1. this .tar (MongoDB, Java and the setup scripts), and
  2. takserver-fed-hub_<version>_all.deb from tak.gov (Federation Hub itself).

NOT included: Federation Hub itself. It is licensed. On a connected machine,
download takserver-fed-hub_<version>_all.deb from tak.gov and carry it over
with this .tar. (Use the .deb, not the Docker .zip: the Docker images need
the internet to build.)

Install:

  tar -xf federation-hub-offline_@VERSION@_@SUITE@_@ARCH@.tar
  cd federation-hub-offline_@VERSION@_@SUITE@_@ARCH@
  sudo ./install.sh

Put the .deb in your ~/Downloads folder and it is picked up. If it is not
there, install.sh asks you to put it there (then press Enter) or to type
the path to it. Or give the path up front:

  sudo ./install.sh --artifact /path/to/takserver-fed-hub_<version>_all.deb

You will be asked for the hub's host: the name or IP address other servers
(and Raven) will connect to. The hub's certificate is issued for exactly
that, so on an offline network with no DNS give the server's IP address.

When it finishes, it prints the admin console address (https://<host>:9100),
where the fedhub-admin.p12 login certificate is, and its password file.
Raven's admins can also download that certificate from Raven itself.

Check the hub and Raven's connection later with:

  sudo RAVEN_OFFLINE_INSTALL=1 /usr/local/lib/c4raven-fedhub-offline/updater/install-fedhub.sh --check

Upgrading Federation Hub: run install.sh again with the newer .deb.
Re-running is always safe; it only does what is missing.

Virtual machines: current MongoDB needs a CPU with AVX. Where there is none (in
Proxmox: a processor type other than "host"), the installer uses MongoDB 4.4 in
a Podman container instead. It works with the hub but no longer gets security
fixes; it only accepts connections from this machine, with a password.
Ports 9100-9102 are opened in ufw if ufw is on.

Ubuntu 26.04 (and any Linux 6.19-7.0.13 kernel): MongoDB 8 refuses to start
on these kernels. The installer adds a mongod setting that lets it start
(/etc/systemd/system/mongod.service.d/raven-kernel-rseq.conf).
