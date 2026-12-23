# Federation Hub details

The [README](../README.md) has the short version. This page has the rest:
how Federation Hub is built, where everything goes, troubleshooting,
security notes, known Federation Hub issues, removing the hub, building the
offline bundles, and the original manual scripts.

CROW is the free, open-source TAK server by C4 Raven. Commands, file names, services and
some screens still say `raven` or **Raven**: that is the same software.

The installer itself is c4raven-updater's `install-fedhub.sh`. Its own
guide covers every question, option and setting:
[c4raven-updater: Federation Hub](https://github.com/C4-Raven/c4raven-updater/blob/master/docs/details.md#federation-hub).

## Contents

- [How Federation Hub is built](#how-federation-hub-is-built)
- [Files and paths](#files-and-paths)
- [Java and MongoDB](#java-and-mongodb)
- [The service](#the-service)
- [Checking it is up](#checking-it-is-up)
- [Troubleshooting](#troubleshooting)
- [Security notes](#security-notes)
- [Known issues in Federation Hub](#known-issues-in-federation-hub)
- [Removing the hub](#removing-the-hub)
- [Building the offline bundles](#building-the-offline-bundles)
- [The original manual scripts](#the-original-manual-scripts)

## How Federation Hub is built

Federation Hub runs four Java processes, coordinated over an in-process
Apache Ignite cluster (not a network service):

| Process | Role |
| --- | --- |
| **Broker** | Speaks the federation protocol to other hubs over TLS: port `9101` (v1) and `9102` (v2). CROW's `fedhub_bridge` connects here too, on 9102. |
| **Policy manager** | Owns the federation policy: which CAs are trusted, which outgoing connections exist, and what may flow between them. |
| **Plugin manager** | Tracks plugins that extend what the hub does with federated data. |
| **UI** | The hub's own admin console and REST API on port `9100`, with client-certificate (mTLS) login. CROW's Federation Hub page talks to this API with its own admin certificate, so you don't need one in your browser. |

Policies, CA groups and plugins live in MongoDB. The YAML files under
`/opt/tak/federation-hub/configs/` hold connection settings and secrets,
not the policy itself.

## Files and paths

| What | Where |
| --- | --- |
| The hub (`.deb` / `.rpm`) | `/opt/tak/federation-hub/`, run as the `tak` user |
| The hub (Docker `.zip`) | one folder per release under `/opt/fedhub-docker/<ver>/`; containers `fedhub-<ver>` and `fedhub-db-<ver>` |
| Configuration | `/opt/tak/federation-hub/configs/` (inside the container for the Docker `.zip`) |
| CA and certificates | `/opt/tak/federation-hub/certs/files/`: `ca.pem`, the server certificate for your address, `fedhub-admin.p12`, `raven-federate.*` |
| Certificate passwords | `/opt/tak/federation-hub/certs/.fedhub-cert-passwords` (`PASS=` is the `.p12` import password) |
| Database | `/var/lib/mongodb` (MongoDB 8), `/var/lib/fedhub-docker-mongodb` (Docker `.zip`), `/var/lib/fedhub-mongodb44` (CPU without AVX) |
| CROW's side | the `RAVEN_FEDHUB_*` settings in `config.yml`, certificates in CROW's data folder under `fedhub/`, `fedhub_bridge.service` |
| Answers remembered | `.install-answers` in CROW's home folder (`/crw/raven` or `/opt/raven`) |
| Offline set-up scripts | `/usr/local/lib/c4raven-fedhub-offline/updater/` |

## Java and MongoDB

**Java.** The installer reads which Java the hub's jars were built for:
Federation Hub 5.8 needs **Java 17**, 5.9 needs **Java 25**. It installs
that Java if it is missing and makes it the default `java`, because the
hub's scripts run plain `java`. The offline bundles carry both.

**MongoDB.** A new hub gets **MongoDB 8**, from MongoDB's own repository
(its signing key is checked against a fixed fingerprint) or from the
offline bundle. The hub's database user gets a generated password and
MongoDB is switched to require it.

- **CPU without AVX:** MongoDB 5 and newer can't run, so the hub's database
  is **MongoDB 4.4** in a Podman or Docker container instead. It only
  accepts connections from this server, with a password. If the hub
  already has a database from MongoDB 5 or newer, the installer stops and
  says what to do.
- **Linux 6.19 to 7.0.13** (Ubuntu 26.04's kernels): MongoDB 8 refuses to
  start. The installer adds a systemd drop-in,
  `/etc/systemd/system/mongod.service.d/raven-kernel-rseq.conf`, that lets
  it start.
- **Existing database, MongoDB removed:** the installer finds which
  MongoDB made it and installs that version, since MongoDB can't skip a
  major version.
- **SELinux** (Rocky): the database folder gets a permanent
  `mongod_var_lib_t` label.

## The service

**`.deb` and `.rpm`:** one systemd unit, `federation-hub.service`, starts
the four processes. If any one of them exits, the unit fails and systemd
restarts all four (`Restart=on-failure`). The `.rpm` writes its own unit
on every install and upgrade, one that never restarts the hub, so the
installer replaces it each time (the package's copy is kept as
`federation-hub.service.bak-<date>`).

An old unit that never restarts the hub (from the original manual scripts,
or an `.rpm` upgrade done by hand) shows as a note in `--check`. Fix it
with `./install-fedhub.sh --repair-unit`.

**Docker `.zip`:** the hub and its database run as two containers. The
installer uses Docker or Podman, whichever is there; with neither, it
installs Podman on Rocky and Docker on Ubuntu. Docker restarts the
containers itself; with Podman, `fedhub-containers.service` starts them at
boot.

The UI's built-in web server also wants port 8080, which a TAK Server or
other service on the same box may already use. The installer moves it to
`127.0.0.1:9105` so it never clashes (see
[Known issues](#known-issues-in-federation-hub)).

## Checking it is up

```bash
./install-fedhub.sh --check            # in ~/c4raven-updater (or /usr/local/lib/c4raven-updater)
sudo systemctl status federation-hub --no-pager
sudo ss -tlnp | grep -E ':(9100|9101|9102)\b'
```

`--check` changes nothing. Exit code 0 means installed and connected to
CROW, 3 not installed, 4 installed but CROW not connected (it says why).

The hub takes a while to start: on a small VM, up to a few minutes for all
four Java processes.

## Troubleshooting

| What you see | Why, and what to do |
| --- | --- |
| `federation-hub` shows `failed` and stays down after a crash | An old unit that never restarts the hub. Run `./install-fedhub.sh --repair-unit`, then `sudo systemctl start federation-hub`. |
| No port `9100` in `ss` | Check `journalctl -u federation-hub`. A port clash on 8080 is fixed by running `./install-fedhub.sh` again. |
| MongoDB connection refused in the hub's logs | `sudo systemctl status mongod`. On Ubuntu 26.04, run `./install-fedhub.sh` again: it adds the kernel setting MongoDB needs. |
| mongod dies at once on a VM | The CPU has no AVX. Run `./install-fedhub.sh` again: it moves to MongoDB 4.4 in a container. Or set the VM's processor type to "host". |
| CROW's Federation Hub page says the bridge is down | `./install-fedhub.sh --check` says what is missing. CROW's page also has a **Restart bridge** button. |
| A partner never shows as connected | Both sides must have uploaded each other's CA, only one side may dial, and the dialling side must reach the other's port 9102. CROW's **Check connection** lists each check and its fix. |
| A partner is connected but nothing arrives | No users are routed to it. Open **Federation Hub** > **Users routing** in CROW. |
| The browser says "not secure" on port 9100 | Expected: the hub's certificate comes from its own CA, not a public one. |
| Port 9100 asks for a certificate you don't have | Import `fedhub-admin.p12` (password: `PASS=` in `.fedhub-cert-passwords`), or download it from CROW's Federation Hub page. |

Still stuck? Ask in [Discord](https://discord.gg/CxwzMQChP3).

## Security notes

- The hub's CA (`C4Raven-FedHub-CA`) is **separate** from CROW's own CA,
  so trust given to a partner hub never extends to your devices'
  certificates.
- `fedhub-admin.p12` gives full admin rights to the hub. Treat it like a
  root password: copy it off the server over a secure channel and don't
  leave it in a shared folder.
- The generated passwords (MongoDB, keystores) are stored in plain text in
  `.fedhub-cert-passwords` and the hub's YAML files, readable by the `tak`
  user. That is how Federation Hub is designed, so treat access to that
  user as access to those passwords.
- Ports 9100-9102 are only opened for a new hub. If you close them later,
  later runs leave them closed and say so.

## Known issues in Federation Hub

- **Port 8080.** The UI's embedded web server doesn't release its default
  connector before adding its TLS one, so if anything else holds port 8080
  (for example a TAK Server's plain HTTP port), the whole UI fails to
  start. The installer moves that connector to `127.0.0.1:9105` in
  `federation-hub-ui.sh`.
- **Keycloak / OAuth login doesn't work.** Keycloak issues a valid token,
  but Federation Hub's own session check still rejects it. Client
  certificate login is the only way in, which is why CROW's Federation Hub
  page holds an admin certificate for you.
- **Federation Hub 5.9** refuses a partner certificate without the
  server-auth use, and installs its `config.cfg` read-only. The installer
  reissues CROW's certificates for 5.9 when needed (the old files are
  kept).

## Removing the hub

There is no automatic uninstall: removing the CA and database by mistake
would cut every partner off. To remove it by hand, back up
`/opt/tak/federation-hub/certs` first, then:

**`.deb` (Ubuntu) or `.rpm` (Rocky)**

```bash
sudo systemctl disable --now federation-hub
sudo apt remove takserver-fed-hub        # Ubuntu
sudo dnf remove takserver-fed-hub        # Rocky / Alma / RHEL 9
sudo rm -rf /opt/tak/federation-hub      # only once you have a backup
```

**Docker `.zip`** (use `podman` for `docker` where Podman runs it)

```bash
sudo systemctl disable --now fedhub-containers   # Podman only
sudo docker rm -f fedhub-<ver> fedhub-db-<ver>
```

The database (`/var/lib/fedhub-docker-mongodb`) and the release folders
under `/opt/fedhub-docker` are kept until you delete them.

MongoDB and its data are left alone in every case. Remove them separately
if nothing else needs them. CROW keeps its Federation Hub settings and
shows the hub as unreachable.

## Building the offline bundles

The bundles carry the same version as the CROW release they go with
(`federation-hub-offline_<ver>_<system>.tar`). Attach them to both this
repo's release and the CROW setup release.

**Ubuntu** (noble, questing and resolute, on a connected Ubuntu computer):

```bash
VERSION=2.5.29 ./tools/build-offline.sh
# optional: FEDHUB_DEB=/path/to/takserver-fed-hub_<ver>_all.deb proves the
# bundle can install it (it is never copied into the bundle)
```

**Rocky / Alma / RHEL 9** (on Rocky 9; a container is fine):

```bash
VERSION=2.5.29 ./tools/build-offline-el9.sh
# optional: FEDHUB_RPM= and FEDHUB_ZIP= prove the bundle fits those TAK.gov
# files; neither is copied in
```

`tools/verify-rpms.sh` checks that every RPM in a folder is signed by one
of the keys in `tools/keys/` (Rocky's and MongoDB's).

Each bundle holds a local package repository (`repo/`), container images
(`images/`), a snapshot of c4raven-updater (`updater/`), the installer,
a `MANIFEST` and `SHA256SUMS`, which the installer checks before it
installs anything. The bundle's own `README.txt` is
[offline/README.txt](../offline/README.txt) (Ubuntu) or
[offline/README-el9.txt](../offline/README-el9.txt) (Rocky).

## The original manual scripts

`01-base-install.sh` to `04-finish-and-start.sh` are the four scripts this
repo started with. **They are not maintained and are not how CROW
installs the hub.** They were written for one Ubuntu server: the `.deb`
path and the host name are fixed inside them, and they install MongoDB 7
and Java 17 only. They are kept as a record of the manual steps.

Use `install-fedhub.sh` (above) instead. It does the same steps for any
address, both systems, Federation Hub 5.8 and 5.9, and the Docker release,
and can be run again safely.
