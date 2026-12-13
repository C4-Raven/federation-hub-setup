# Federation Hub Setup

Scripts to stand up [TAK Server Federation Hub](https://tak.gov) end-to-end on
a fresh box: MongoDB, the Federation Hub package itself, a dedicated CA with
server/admin certs, and a running systemd service -- ready to manage from its
native admin console.

Federation Hub is TAK Server's dedicated service for linking separate TAK
deployments together, so units on one server can share position, chat, and
other CoT data with units on another. It runs as its own set of Java
processes (a policy manager, plugin manager, UI, and broker) coordinated over
an embedded Apache Ignite cluster, backed by MongoDB for storage, and
presents its own admin console distinct from the main TAK Server web UI.

<table>
<tr>
<td><img src="docs/screenshots/policy-manager.jpg" alt="Policy Manager"></td>
<td><img src="docs/screenshots/ca-manager.jpg" alt="CA Manager"></td>
</tr>
<tr>
<td align="center"><sub>Policy Manager -- drag-and-drop federation rules</sub></td>
<td align="center"><sub>CA Manager -- trusted certificate authorities</sub></td>
</tr>
</table>

<p align="center">
  <img src="docs/screenshots/metrics-dashboard.jpg" alt="Metrics Dashboard" width="700">
  <br>
  <sub>Live broker metrics</sub>
</p>

> [!TIP]
> **Installing on a C4 Raven server with no internet?** Go to
> [Offline install](#offline-install). You need two files: the
> `federation-hub-offline_*.tar` from this repo's
> [Releases](https://github.com/C4-Raven/federation-hub-setup/releases/latest),
> and Federation Hub itself (`takserver-fed-hub_<version>_all.deb`) from
> TAK.gov. The `.tar` is not Federation Hub.

## Contents

- [Architecture](#architecture)
- [Prerequisites](#prerequisites)
- [Install](#install)
- [Offline install](#offline-install)
- [Verifying the install](#verifying-the-install)
- [After install](#after-install)
- [Federating with a partner](#federating-with-a-partner)
- [Troubleshooting](#troubleshooting)
- [Security notes](#security-notes)
- [Known issues in this Federation Hub release](#known-issues-in-this-federation-hub-release)
- [Uninstalling](#uninstalling)

## Architecture

The `.deb` package installs four separate Java processes under one systemd
unit, all coordinated over a local Apache Ignite cluster (not a network
service -- it's an in-process coordination layer between the four):

| Process | Role |
| --- | --- |
| **Broker** | Speaks the actual federation protocol to remote hubs over TLS -- ports `9101` (v1) and `9102` (v2). This is the only process that talks to the outside world for federated CoT traffic. |
| **Policy manager** | Owns the federation policy graph -- which CAs are trusted, which outgoing connections exist, and the data-sharing rules between them. |
| **Plugin manager** | Tracks registered plugins for extending what Federation Hub can do with federated data. |
| **UI** | Serves the admin console and its REST API on port `9100`, gated by mTLS client-cert login (or, in theory, Keycloak/OAuth -- see [Known issues](#known-issues-in-this-federation-hub-release)). |

Persistent state (policies, CA groups, registered plugins) lives in MongoDB,
not in a config file -- the YAML files under
`/opt/tak/federation-hub/configs/` hold connection settings and secrets, not
the policy data itself.

## Prerequisites

- A Debian/Ubuntu box with `sudo` access and a real terminal (not run through
  an automation tool that lacks a TTY -- see the note below).
- The Federation Hub `.deb` package downloaded separately (TAK.gov account
  required) and placed somewhere `01-base-install.sh` can find it.
- A DNS name for the host already resolving correctly, since the generated
  server certificate is issued for that specific hostname.
- Ports `9100`-`9102` reachable from wherever you'll administer the hub from
  and wherever partner federations will connect from.
- If the box already runs a TAK Server install, be aware it
  likely already holds port `8080` for its own insecure HTTP listener -- see
  [Known issues](#known-issues-in-this-federation-hub-release).

## Install

Run these **in order**, in a real terminal -- `sudo` needs an actual TTY,
which won't be available if you're piping this through an automation tool:

```bash
cd federation-hub-setup
bash 01-base-install.sh      # MongoDB 7.0 + openjdk-17-jdk + the .deb
bash 02-mongo-auth.sh        # locks down MongoDB with a generated password
bash 03-generate-certs.sh    # dedicated Federation Hub CA + server + admin certs
bash 04-finish-and-start.sh  # wires certs into config, registers systemd, starts it
```

| Script | What it does |
| --- | --- |
| `01-base-install.sh` | Installs MongoDB 7.0 and `openjdk-17-jdk`, then installs the Federation Hub `.deb`. |
| `02-mongo-auth.sh` | Generates a random password, creates a Mongo user for Federation Hub, and switches MongoDB from no-auth to auth-required. |
| `03-generate-certs.sh` | Builds a **dedicated** Federation Hub CA (kept separate from any TAK Server / EUD CA already on the box), then issues a server cert for the hub's hostname and an admin client cert (`fedhub-admin.p12`) for logging into the console. |
| `04-finish-and-start.sh` | Wires the generated keystore/truststore paths and passwords into Federation Hub's config files, registers the systemd service, and starts it. |

Each script prints what it did and what's next. If a step fails partway
through, don't just re-run it blind -- some of these (cert generation, the
Mongo user) aren't cleanly re-runnable from scratch. Fix the underlying issue
first.

## Offline install

Use this on a C4 Raven server with no internet. Install Raven first (the
`c4raven-server-offline` bundle), then add Federation Hub.

### You need two files

The `.tar` from this repo is **not** Federation Hub. It holds everything the
hub needs (MongoDB, Java, the setup scripts). Federation Hub itself is
licensed, so you download it from TAK.gov yourself.

| File | Where to get it | What it is |
| --- | --- | --- |
| `federation-hub-offline_<ver>_<release>_amd64.tar` (Ubuntu) or `federation-hub-offline_<ver>_el9_x86_64.tar` (Rocky / Alma / RHEL 9) | [Releases](https://github.com/C4-Raven/federation-hub-setup/releases/latest) on this repo | The installer: what the hub needs (Ubuntu: MongoDB 8.0, mongosh, Java 17; Rocky: Podman and container images) plus the setup scripts |
| **Ubuntu:** `takserver-fed-hub_<version>_all.deb`<br>**Rocky / Alma / RHEL 9:** the Federation Hub **Docker** release `.zip` | Your [TAK.gov](https://tak.gov) account (you need to sign in) | Federation Hub itself |

Pick the `.tar` that matches the server, not the machine you download on:

| Server | `<release>` in the file name |
| --- | --- |
| Ubuntu 24.04 | `noble` |
| Ubuntu 25.10 | `questing` |
| Ubuntu 26.04 | `resolute` |
| Rocky / Alma / RHEL 9 | `el9` |

Not sure? Run this on the server:

```bash
. /etc/os-release; echo "$ID $VERSION_ID $VERSION_CODENAME"
```

The bundle's version matches the Raven release it goes with: take the one
with the same version as your Raven server.

### 1. On a machine with internet

Download both files, plus `SHA256SUMS` from the same release, and copy all
three to a USB stick (or whatever you use to move files onto the offline
network). Optionally check the `.tar` before you copy it:

```bash
sha256sum -c --ignore-missing SHA256SUMS
```

### 2. On the offline Raven server

Copy the files into your `~/Downloads` folder. The installer looks there for
the TAK.gov file, so you don't have to type its path. Change `/media/usb`
to wherever your USB stick is mounted (`lsblk` shows it):

```bash
mkdir -p ~/Downloads
cp /media/usb/federation-hub-offline_*.tar /media/usb/SHA256SUMS ~/Downloads/
cp /media/usb/takserver-fed-hub_*_all.deb ~/Downloads/      # Ubuntu
# Rocky / Alma / RHEL 9 instead:  cp /media/usb/*fed*hub*docker*.zip ~/Downloads/
cd ~/Downloads
```

### 3. Install

**Ubuntu** (24.04, 25.10, 26.04):

```bash
cd ~/Downloads
tar -xf federation-hub-offline_*_amd64.tar
cd federation-hub-offline_*_amd64/
sudo ./install.sh
```

**Rocky / Alma / RHEL 9:**

```bash
cd ~/Downloads
tar -xf federation-hub-offline_*_el9_x86_64.tar
cd federation-hub-offline_*_el9_x86_64/
sudo ./install-el9.sh
```

If you have more than one bundle in `~/Downloads`, type the full file name
instead of the `*`.

The installer:

1. checks the bundle (`SHA256SUMS`) and that the CPU can run MongoDB;
2. finds the TAK.gov file in `~/Downloads`. If it isn't there, it asks you
   to put it there and press Enter, or to type its path;
3. asks for the hub's **host**: the name or IP address that Raven and other
   servers will connect to. The hub's certificate is issued for exactly that.
   **On a network with no DNS, type the server's IP address**;
4. installs what the hub needs and Federation Hub, makes the hub's certificates,
   opens ports 9100-9102 and connects Raven to the hub.

When it finishes it prints the admin console address (`https://<host>:9100`)
and where the `fedhub-admin.p12` login certificate and its password are.
Raven's admins can also download that certificate from Raven itself.

The TAK.gov file is somewhere else? Give its path:

```bash
sudo ./install.sh --artifact /path/to/takserver-fed-hub_<version>_all.deb     # Ubuntu
sudo ./install-el9.sh --artifact /path/to/the-federation-hub-docker.zip      # Rocky
```

### Check it, re-run it, upgrade it

```bash
sudo RAVEN_OFFLINE_INSTALL=1 /usr/local/lib/c4raven-fedhub-offline/updater/install-fedhub.sh --check
```

- **It stopped?** Fix what it says and run the same command
  (`sudo ./install.sh`, or `sudo ./install-el9.sh` on Rocky) again. It only does what is still missing.
- **Upgrade Federation Hub:** put the newer TAK.gov file in `~/Downloads` and
  run the installer again.

### Good to know

- **No AVX** (a VM whose processor type isn't "host" in Proxmox, for example):
  current MongoDB can't run there. The bundle then uses the MongoDB 4.4 it
  carries, in a Podman container. 4.4 no longer gets security fixes; it only
  accepts connections from that machine, with a password.
- **Ubuntu 26.04** (Linux 6.19 to 7.0.13 kernels): MongoDB 8 refuses to start
  on these kernels. The installer adds a mongod setting that lets it start.
- **Rocky offline uses the Docker `.zip`**, run with Podman (or Docker where
  that is already installed): its container images are in the bundle. With
  internet, Rocky can also use TAK.gov's Federation Hub `.rpm` (see
  [c4raven-updater](https://github.com/C4-Raven/c4raven-updater)'s
  `install-fedhub.sh`).

### Building the bundles

On a connected Ubuntu machine:

```bash
VERSION=2.5.26 ./tools/build-offline.sh   # use the Raven release's version
# optional: FEDHUB_DEB=/path/to/takserver-fed-hub_X_all.deb proves the bundle
# can install it (it is never copied into the bundle)
```

The EL9 bundle is built on Rocky 9 (a container is fine):
`VERSION=2.5.26 ./tools/build-offline-el9.sh`.

## Verifying the install

After step 4, confirm all three ports actually came up:

```bash
sudo systemctl status federation-hub --no-pager
sudo ss -tlnp | grep -E ':(9100|9101|9102)\b'
```

You should see the broker log lines for both federation protocol versions
starting, and the UI logging that Jetty started with an SSL connector on
`9100`. If `9100` never appears, check `journalctl -u federation-hub` for a
port conflict (see [Troubleshooting](#troubleshooting)).

## After install

- Native admin console: `https://<your-host>:9100` (requires the generated
  `fedhub-admin.p12` client certificate for mTLS login -- see step 3's output
  for where that and its password land).
- Federation broker ports: `9101` (v1) and `9102` (v2).
- Generated secrets (Mongo password, keystore/truststore passwords) live in
  `/opt/tak/federation-hub/certs/.fedhub-cert-passwords` and inside the
  written config files -- back these up somewhere safe, they aren't
  reproducible without regenerating certs from scratch.

See [`C4-Raven/c4raven-ui`](https://github.com/C4-Raven/c4raven-ui)'s
[Federation Hub tab](https://github.com/C4-Raven/c4raven-ui/tree/master/docs/federation-hub)
for a Raven-styled admin UI that talks to the same instance without needing
that client certificate for everyday use.

## Federating with a partner

Federation trust is mutual and CA-based -- there's no single "add a
federation partner" button, it's a two-sided cert exchange plus, optionally,
an outbound connection:

1. **Exchange CAs.** From CA Manager (or the Raven UI's CA Groups tab),
   export this hub's own CA and send it to the partner; have them send you
   theirs. Each side uploads the other's CA under *Add New Certificate
   Authority* / *Add CA*.
2. **Decide connection direction.** If the partner is going to dial in to
   you, nothing further is needed on your side once their CA is trusted --
   they configure the outgoing connection pointed at your broker's `9101` or
   `9102`. If you're dialing out to them instead, add an **Outgoing**
   connection in Policy Manager (or Raven's Federations tab) with their
   broker's host and port.
3. **Draw the policy.** In Policy Manager, drag a line between the CA
   group/outgoing connection nodes to create a data-sharing rule. Rules can
   allow all groups through, or restrict to specific TAK groups by name.
4. **Watch it connect.** Active Connections (Policy Manager's Matrix view, or
   Metrics Dashboard) will show the peer once the TLS handshake and policy
   match up on both ends.

## Troubleshooting

| Symptom | Likely cause |
| --- | --- |
| `federation-hub` shows `failed` and never comes back after a crash or `kill` | Installed with an older `04-finish-and-start.sh`, whose unit had no `Restart=`. Upgrade the unit with [c4raven-updater](https://github.com/C4-Raven/c4raven-updater)'s `./install-fedhub.sh --repair-unit` (or re-create it from the current `04-finish-and-start.sh`), then `sudo systemctl start federation-hub`. |
| `federation-hub` service fails to start, no port `9100` in `ss` output | Something else already holds the port the UI's leftover default connector wants -- see [Known issues](#known-issues-in-this-federation-hub-release). |
| MongoDB connection refused in the broker/UI logs | `02-mongo-auth.sh` didn't complete, or MongoDB was restarted with a different config afterward -- check `sudo systemctl status mongod`. |
| Browser shows "not secure" on the admin console | Expected -- the server cert is signed by this hub's own dedicated CA, not a public one, so no browser will trust it by default. Import `fedhub-admin.p12` as a client cert; that's what actually gates login, separately from the server cert's trust. |
| Admin console asks for a client certificate you don't have | You need `fedhub-admin.p12` (from step 3) imported into your browser or OS certificate store, plus its password from `.fedhub-cert-passwords`. |
| A partner's connection never shows as active | Confirm both sides actually uploaded each other's CA (not just generated their own), and that the outgoing side's host/port match the broker's real listening address. |

## Security notes

- The Federation Hub CA is deliberately **separate** from any CA already used
  for TAK Server / EUD client certs on the same box, so a compromise of one
  doesn't automatically extend trust to the other.
- `fedhub-admin.p12` is a full client identity with admin rights to the
  console -- treat it like a root credential. Copy it off the server over a
  secure channel, not left sitting in a shared Downloads folder.
- Generated passwords (Mongo, keystore, truststore) are stored in plaintext
  in `.fedhub-cert-passwords` and the Federation Hub config YAML files,
  readable by whichever local user Federation Hub runs as. This is how the
  package itself is designed to work -- there's no external secrets manager
  integration -- so treat filesystem access to that user as equivalent to
  having those credentials.

## Known issues in this Federation Hub release

Found while building the above:

- The UI service's embedded web server doesn't fully release its default
  Spring Boot connector before adding its own TLS one, so if anything else on
  the box already holds port 8080 (common -- e.g. an existing TAK Server
  install's insecure HTTP listener), the whole UI service fails to start.
  Worked around here by pointing `server.port`/`server.address` at an
  internal, loopback-only port via JVM system properties in
  `federation-hub-ui.sh`, rather than changing anything else on the box.
- The bundled Keycloak/OAuth login option is broken: the login flow completes
  and Keycloak issues a token with the correct claims, but Federation Hub's
  own session validation still rejects it afterward. mTLS with the generated
  admin client cert is the only working login path in this release.

## Uninstalling

There's no automated teardown script here (the install is destructive enough
-- a fresh CA, a Mongo user, a systemd service -- that a blind uninstall
script would be riskier than doing it deliberately). To remove by hand:

```bash
sudo systemctl disable --now federation-hub
sudo apt remove takserver-fed-hub
# back up first if you want to keep them:
sudo rm -rf /opt/tak/federation-hub
```

MongoDB and its data are left untouched, since other things on the box may
depend on it -- remove that separately if it's no longer needed.
