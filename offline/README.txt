Federation Hub bundle @VERSION@ for Ubuntu @SUITE@ (@ARCH@)
===========================================================

THIS BUNDLE IS NOT FEDERATION HUB. It only installs what the hub needs, and
then sets the hub up and connects C4 Raven to it, with no internet.

You need three files:
  1. the Raven server bundle      c4raven-server-offline_<ver>_@SUITE@_@ARCH@.tar
                                  (install this first)
  2. the Federation Hub bundle    federation-hub-offline_@VERSION@_@SUITE@_@ARCH@.tar
                                  (this one)
  3. the TAK.gov Federation Hub file, from tak.gov (you sign in):
       takserver-fed-hub_<ver>_all.deb      (Federation Hub 5.8 or 5.9)
     TAK.gov may give it zipped (takserver-fed-hub_<ver>_all.zip): unzip it
     and bring the .deb. Not the Docker .zip: it needs the internet to build.

Steps:
  1. Install Raven with the Raven server bundle.
  2. On a computer with internet, download the Federation Hub bundle and the
     TAK.gov Federation Hub file. Copy both to a USB stick.
  3. On the server, copy both into ~/Downloads.
  4. Run:

       cd ~/Downloads && tar -xf federation-hub-offline_*_@SUITE@_@ARCH@.tar
       cd federation-hub-offline_*_@SUITE@_@ARCH@/ && sudo ./install.sh

Tip: copy both files into ~/Downloads before step 1. The Raven server
bundle's installer then finds the Federation Hub bundle and runs step 4 for you.

The installer finds the TAK.gov Federation Hub file in ~/Downloads. If it is
missing, it tells you so and waits: copy it there and press Enter, or type its
path. You can also give the path up front:

  sudo ./install.sh --artifact /path/to/takserver-fed-hub_<ver>_all.deb

It asks for the hub's address: the name or IP address Raven and other servers
will use. The hub's certificate is made for exactly that, so with no DNS, type
the server's IP address.

At the end it shows the admin page (https://<address>:9100) and where the
fedhub-admin.p12 login certificate and its password are. Raven's admins can
also download that certificate from Raven.

Federation Hub 5.8 runs on Java 17 and 5.9 on Java 25. Both are in this
bundle; the installer picks the one your Federation Hub was built for.

What is in here:
  repo/        MongoDB 8.0, mongosh, Java 17 and 25, Podman (amd64) and what
               they need
  images/      MongoDB 4.4, for CPUs without AVX (amd64)
  updater/     c4raven-updater (its install-fedhub.sh does the set-up)
  install.sh   installs from this folder only, then sets up the hub
  MANIFEST     exact package versions inside
  SHA256SUMS   checksums, checked before anything is installed

Check the hub later:
  sudo RAVEN_OFFLINE_INSTALL=1 /usr/local/lib/c4raven-fedhub-offline/updater/install-fedhub.sh --check

Upgrade: put the newer TAK.gov Federation Hub file in ~/Downloads and run
install.sh again. Running it again is always safe.

Virtual machines: current MongoDB needs a CPU with AVX. Without it (in
Proxmox: a processor type other than "host") the installer uses MongoDB 4.4
in a Podman container instead. 4.4 no longer gets security fixes, so it only
accepts connections from this server, with a password.
Ports 9100-9102 are opened in ufw if ufw is on.

Ubuntu 26.04 (and any Linux 6.19-7.0.13 kernel): MongoDB 8 refuses to start
on these kernels. The installer adds a MongoDB setting that lets it start
(/etc/systemd/system/mongod.service.d/raven-kernel-rseq.conf).

After the install: open Raven's Federation Hub page and click "Connect a
server". Nothing is shared until you route users to a partner on the
"Users routing" tab.

Guides: https://c4-raven.github.io and
https://github.com/C4-Raven/federation-hub-setup
Help:   https://discord.gg/CxwzMQChP3
