<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/logo.png">
    <source media="(prefers-color-scheme: light)" srcset="docs/logo-black.png">
    <img src="docs/logo.png" alt="CROW Network by C4 Raven" width="480">
  </picture>
</p>

# Federation Hub for CROW, the free, open-source TAK server

**TAK Federation Hub** links separate TAK servers, so people on one server see
the positions, chat and map data of people on another. This repo adds it to
**CROW, the free, open-source, self-hosted TAK server by C4 Raven** for ATAK,
iTAK, WinTAK and TAKX, with or without internet, on **Ubuntu** or
**Rocky / Alma / RHEL 9**. No CROW server yet?
[Install one](https://github.com/C4-Raven/c4raven-server-setup#install), or read
[how TAK server federation works](https://c4-raven.github.io/tak-server-federation.html).

The commands, file names, services and some screens still say `raven` or
**Raven**. That is the same software: CROW.

<p align="center">
  <a href="https://c4-raven.github.io"><img src="https://img.shields.io/badge/docs-c4--raven.github.io-1f2937?style=flat-square" alt="Docs"></a>
  <a href="https://discord.gg/CxwzMQChP3"><img src="https://img.shields.io/badge/Discord-join%20the%20chat-5865F2?style=flat-square&logo=discord&logoColor=white" alt="Discord"></a>
  <img src="https://img.shields.io/badge/Ubuntu-24.04%20%7C%2025.10%20%7C%2026.04-E95420?style=flat-square&logo=ubuntu&logoColor=white" alt="Ubuntu 24.04 | 25.10 | 26.04">
  <img src="https://img.shields.io/badge/Rocky%20Linux-9-10B981?style=flat-square&logo=rockylinux&logoColor=white" alt="Rocky Linux 9">
  <img src="https://img.shields.io/badge/Federation%20Hub-5.8%20%7C%205.9-0b5394?style=flat-square" alt="Federation Hub 5.8 | 5.9">
  <img src="https://img.shields.io/badge/install-online%20%7C%20offline-2ea44f?style=flat-square" alt="Install: online or offline">
  <a href="https://github.com/C4-Raven/federation-hub-setup/releases/latest"><img src="https://img.shields.io/github/v/release/C4-Raven/federation-hub-setup?style=flat-square&label=release" alt="Latest release"></a>
  <a href="https://github.com/C4-Raven/federation-hub-setup/releases"><img src="https://img.shields.io/github/downloads/C4-Raven/federation-hub-setup/total?style=flat-square&label=downloads" alt="Downloads"></a>
</p>

<p align="center">
  <a href="#get-federation-hub-from-takgov"><strong>Get it</strong></a> ·
  <a href="#install-with-internet"><strong>Install</strong></a> ·
  <a href="#install-with-no-internet"><strong>Offline</strong></a> ·
  <a href="#after-the-install"><strong>After the install</strong></a> ·
  <a href="docs/details.md"><strong>Details</strong></a> ·
  <a href="https://c4-raven.github.io"><strong>Docs site</strong></a> ·
  <a href="https://discord.gg/CxwzMQChP3"><strong>Discord</strong></a>
</p>

<p align="center">
  <img src="docs/images/connection-map.jpg" alt="CROW's Federation Hub connection map: this CROW server linked to another CROW server and two TAK Servers" width="400">
  <img src="docs/images/connect-a-server.png" alt="CROW's Connect a server guide, step 1: choose Raven or TAK Server" width="400">
</p>

<p align="center">
  <sub>CROW's Federation Hub page: the connection map · Connect a server</sub>
</p>

---

You download Federation Hub from TAK.gov. CROW's installer then sets up
everything around it: MongoDB, the right Java, the hub's own certificate
authority and certificates, its service, the firewall, and CROW's
connection to it. After that you manage it from CROW's web console.

> [!NOTE]
> **This repo does not contain Federation Hub.** Federation Hub is licensed
> software from [TAK.gov](https://tak.gov), so you download it yourself.
> This repo holds the **offline bundles** (everything the hub needs, for a
> server with no internet) and the guides. The set-up itself is
> [c4raven-updater](https://github.com/C4-Raven/c4raven-updater)'s
> `install-fedhub.sh`, which CROW's installer runs for you.

## How it fits together

```mermaid
flowchart LR
  phones["ATAK · iTAK · WinTAK"] --> raven["CROW"]
  raven -- "fedhub_bridge<br/>(port 9102)" --> hub["Federation Hub<br/>on the same server"]
  hub <-- "9101 / 9102" --> p1["Partner CROW server<br/>(its own hub)"]
  hub <-- "9101 / 9102" --> p2["TAK Server<br/>(its own Federation Hub)"]
  admin["Admin's browser"] -. "9100 (optional)" .-> hub
```

- CROW and the hub run on the **same server**. CROW connects to its hub
  through `fedhub_bridge`.
- Each partner runs its own hub. Hubs trust each other by swapping their
  CA files, then one side connects to the other on port 9102 (9101 for
  older partners).
- You manage partners and sharing from **CROW's Federation Hub page**.
  The hub's own admin console on port 9100 is there if you need it.

## What you need

| | |
| --- | --- |
| **CROW** | A CROW server, already installed or being installed (CROW 2.5.29 is current). CROW on top of a TAK.gov TAK Server uses that server's own federation instead. |
| **System** | Ubuntu 24.04, 25.10 or 26.04 (amd64), or Rocky / Alma / RHEL 9 (x86_64). |
| **Federation Hub** | 5.8 or 5.9, from your [TAK.gov](https://tak.gov) account. |
| **Ports** | 9100-9102/tcp. The installer opens them in ufw or firewalld when either is on. |
| **An address** | The name or IP address partners will use to reach this server. The hub's certificate is made for exactly that. |

## Get Federation Hub from TAK.gov

Sign in to [TAK.gov](https://tak.gov) and download one of these. Put it in
**`~/Downloads`** of the user who runs the installer (a subfolder is fine).

| TAK.gov file | Use it on | Notes |
| --- | --- | --- |
| `takserver-fed-hub_<ver>_all.deb` | Ubuntu | Best on Ubuntu. Runs as a normal service. |
| `takserver-fed-hub-<ver>.noarch.rpm` | Rocky / Alma / RHEL 9 | Best on Rocky. Runs as a normal service. |
| Federation Hub Docker release (`.zip`) | Ubuntu or Rocky | Runs in Docker or Podman containers. With internet only on Ubuntu. |
| `takserver-fed-hub_<ver>_all.zip` | Ubuntu | TAK.gov's zip around the `.deb`. The online installer takes it as it is. For an offline install, unzip it and use the `.deb` inside. |

Federation Hub **5.8 and 5.9** both work. 5.8 runs on Java 17 and 5.9 on
Java 25: the installer reads which one the hub was built for, installs it
and makes it the default `java`.

> [!TIP]
> **On Rocky, take the `.rpm`**, not the `_all` file. The `_all.zip` only
> holds the Ubuntu `.deb`, which Rocky can't install.

## Install with internet

**Easiest: before you install CROW.** Put the TAK.gov file in
`~/Downloads`, then
[install CROW](https://github.com/C4-Raven/c4raven-server-setup#install).
The installer finds the file and sets Federation Hub up as its last step
(on Rocky it asks first).

**CROW already installed?** Put the file in `~/Downloads` and run, as
your normal sudo user (not `root`, not `raven`):

| CROW installed with | Run |
| --- | --- |
| `install.sh` or the `.deb` (Ubuntu) | `cd ~/c4raven-updater && git pull --ff-only && ./install-fedhub.sh` |
| The Rocky / RHEL 9 downloads | `bash /usr/local/lib/c4raven-updater/install-fedhub.sh` |

The file is somewhere else? Add `--artifact /path/to/the/file`.

It asks at most three questions, the main one being the hub's **address**:
the name or IP address partners will connect to. With no DNS name, use the
server's IP address and make sure it doesn't change. Every question and
what to answer:
[c4raven-updater's Federation Hub guide](https://github.com/C4-Raven/c4raven-updater/blob/master/docs/details.md#federation-hub).

## Install with no internet

You need three files, all for the same system and the same CROW version:

| Name in these steps | File | Where to get it |
| --- | --- | --- |
| **the CROW server bundle** | `c4raven-server-offline_<ver>_<system>.tar` | [c4raven-server-setup Releases](https://github.com/C4-Raven/c4raven-server-setup/releases/latest) |
| **the Federation Hub bundle** | `federation-hub-offline_<ver>_<system>.tar` | [Releases](https://github.com/C4-Raven/federation-hub-setup/releases/latest) on this repo |
| **the TAK.gov Federation Hub file** | Ubuntu: `takserver-fed-hub_<ver>_all.deb`<br>Rocky: `takserver-fed-hub-<ver>.noarch.rpm` (best) or the Docker `.zip` | [TAK.gov](https://tak.gov) |

**The Federation Hub bundle is not Federation Hub.** It holds what the hub
needs: MongoDB 8, mongosh, Java 17 and 25, MongoDB 4.4 and Podman for
CPUs without AVX (and for the Docker `.zip` on Rocky), and the set-up
scripts. The hub itself is the
TAK.gov file.

Pick the bundles made for the **server**. `<system>` in the file name says
which:

| `<system>` | Server |
| --- | --- |
| `noble_amd64` | Ubuntu 24.04 |
| `questing_amd64` | Ubuntu 25.10 |
| `resolute_amd64` | Ubuntu 26.04 |
| `el9_x86_64` | Rocky / Alma / RHEL 9 |

Not sure? Run `. /etc/os-release; echo "$PRETTY_NAME"` on the server.

### Steps

1. **On a computer with internet**, download the three files and copy them
   to a USB stick. On Ubuntu, if TAK.gov gave you
   `takserver-fed-hub_<ver>_all.zip`, unzip it and keep the `.deb`.
2. **On the server**, copy them into `~/Downloads` (change `/media/usb` to
   where your stick is; `lsblk` shows it):

   ```bash
   mkdir -p ~/Downloads
   cp /media/usb/c4raven-server-offline_*.tar /media/usb/federation-hub-offline_*.tar ~/Downloads/
   cp /media/usb/takserver-fed-hub* ~/Downloads/
   ```

3. **Install CROW** with the CROW server bundle
   ([how](https://github.com/C4-Raven/c4raven-server-setup#no-internet-on-the-server)).
   It finds the Federation Hub bundle in `~/Downloads`, asks whether to
   install Federation Hub, and does the next step for you.

CROW already installed? Run the Federation Hub bundle yourself:

**Ubuntu**

```bash
cd ~/Downloads && tar -xf federation-hub-offline_*_amd64.tar
cd federation-hub-offline_*_amd64/ && sudo ./install.sh
```

**Rocky / Alma / RHEL 9**

```bash
cd ~/Downloads && tar -xf federation-hub-offline_*_el9_x86_64.tar
cd federation-hub-offline_*_el9_x86_64/ && sudo ./install-el9.sh
```

Keep only one Federation Hub bundle in `~/Downloads`: with two, the `*`
matches both. The TAK.gov file is somewhere else? Add
`--artifact /path/to/the/file`.

It checks the bundle, finds the TAK.gov file (or tells you which one is
missing and waits), asks for the hub's address, installs everything from
the bundle with no internet, opens ports 9100-9102 and connects CROW.

## What the installer sets up

Every step checks first and only does what is missing, so it is always
safe to run again.

| Part | What you get |
| --- | --- |
| **Federation Hub** | From the `.deb` or `.rpm`: the `federation-hub` systemd service, which restarts the hub if it dies. From the Docker `.zip`: two containers (`fedhub-<ver>` and `fedhub-db-<ver>`), started at boot. |
| **MongoDB** | MongoDB 8, with a password. On a CPU without AVX, MongoDB 4.4 in a container that only this server can reach. |
| **Java** | Java 17 for Federation Hub 5.8, Java 25 for 5.9, made the default `java`. |
| **Certificates** | The hub's own CA (`C4Raven-FedHub-CA`), kept apart from CROW's CA. A server certificate for your address, an admin login certificate (`fedhub-admin.p12`) and the certificate CROW connects with. |
| **Policy** | The hub's own CA added to the active federation policy, so CROW's connection is accepted. |
| **Firewall** | 9100-9102/tcp opened in ufw or firewalld, if either is on. |
| **CROW** | CROW's Federation Hub settings, a copy of the certificates and the `fedhub_bridge` service. |

Paths, the service unit, Docker and Podman, and more:
[details](docs/details.md).

## After the install

1. **Open CROW's Federation Hub page** and click **Connect a server**. A
   five-step guide swaps CA files with the other admin, agrees who
   connects to whom, and sets up the hub policy. It works for another
   CROW server or for a TAK Server that runs TAK Federation Hub.
2. **Route users.** Since CROW 2.5.27 nothing is shared until you do: on
   the **Users routing** tab, tick local users and click **Add selected**
   on a partner's card. Only those users send to that partner and receive
   what it sends.

   <p align="center"><img src="docs/images/users-routing.jpg" alt="CROW's Users routing tab: local users on the left, one card per partner server" width="640"></p>

3. **Native admin console (optional):** `https://<address>:9100`, logged
   in with `fedhub-admin.p12`. CROW's admins can download it, with its
   password, from CROW's Federation Hub page after a 2FA check.

Guides:
[Connecting CROW servers](https://github.com/C4-Raven/c4raven-server-setup/blob/master/docs/federation.md) ·
[Connect CROW to a TAK Server](https://github.com/C4-Raven/c4raven-server-setup/blob/master/docs/federation-tak-server.md) ·
[User guide](https://c4-raven.github.io/guide/)

## Check, upgrade, repair

Online (`~/c4raven-updater`, or `/usr/local/lib/c4raven-updater` on the
Rocky downloads):

```bash
./install-fedhub.sh --check                    # is it installed and connected? Changes nothing.
./install-fedhub.sh --artifact /path/to/newer  # upgrade to a newer TAK.gov file
./install-fedhub.sh --repair-unit              # an old federation-hub.service that never restarts
```

Offline:

```bash
sudo RAVEN_OFFLINE_INSTALL=1 /usr/local/lib/c4raven-fedhub-offline/updater/install-fedhub.sh --check
```

To upgrade offline, put the newer TAK.gov file in `~/Downloads` and run
the bundle's `install.sh` (or `install-el9.sh`) again. Stopped partway?
Fix what it says and run the same command again.

CROW's own updates (`update.sh`, `c4raven-update`) check the hub too, and
reconnect CROW to it when needed.

## Good to know

- **CPU without AVX** (for example a Proxmox VM whose processor type is not
  "host"): MongoDB 5 and newer can't run there, so the hub's database is
  MongoDB 4.4 in a container. 4.4 no longer gets security fixes, so it only
  accepts connections from this server, with a password.
- **Ubuntu 26.04** (Linux 6.19 to 7.0.13): MongoDB 8 refuses to start on
  these kernels. The installer adds a MongoDB setting that lets it start.
- **A `.deb` on Rocky** or an `.rpm` on Ubuntu won't install. Bring the
  file for your system.
- **The Docker `.zip` with no internet** works on Rocky (Podman) only. On
  Ubuntu, bring the `.deb`.
- **A hub already running from the Docker `.zip`** keeps using the `.zip`.
  Bring the newer `.zip` to upgrade it.

## More

[docs/details.md](docs/details.md) has the rest: how the hub is built, the
files and paths, troubleshooting, security notes, known Federation Hub
issues, removing the hub, building the offline bundles, and the original
manual scripts in this repo.

<table>
<tr>
<td><img src="docs/screenshots/policy-manager.jpg" alt="Federation Hub's own Policy Manager"></td>
<td><img src="docs/screenshots/ca-manager.jpg" alt="Federation Hub's own CA Manager"></td>
</tr>
<tr>
<td align="center"><sub>Federation Hub's own console: Policy Manager</sub></td>
<td align="center"><sub>Federation Hub's own console: CA Manager</sub></td>
</tr>
</table>

## Community and support

- **Docs and user guide**: [c4-raven.github.io](https://c4-raven.github.io)
- **CROW installer**: [c4raven-server-setup](https://github.com/C4-Raven/c4raven-server-setup)
- **Updater and repair scripts**: [c4raven-updater](https://github.com/C4-Raven/c4raven-updater)
- **Discord**: questions, help and release news: [discord.gg/CxwzMQChP3](https://discord.gg/CxwzMQChP3)
- **Website**: [c4raven.net](https://c4raven.net)
- **Email**: [support@c4raven.net](mailto:support@c4raven.net)
- **Security issues**: please email rather than posting in Discord, so a fix
  can ship before the details are public

## Licensing

Federation Hub is licensed by [TAK.gov](https://tak.gov) and is never
included here: each server's admin downloads it with their own TAK.gov
account. The offline bundles hold MongoDB, OpenJDK, Podman and their
dependencies, unchanged from their publishers, under those projects'
licences.

## About CROW

Raven began as a fork of [OpenTAKServer](https://github.com/brian7704/OpenTAKServer)
and [OpenTAKServer-UI](https://github.com/brian7704/OpenTAKServer-UI)
by Brian Wallen and contributors (GPL-3.0), and we thank them for the
foundation. Since August 2026, C4 Raven has rewritten and extended almost all
of the code, and added its own Federation Hub support, security features,
onboarding and a redesigned web interface. The Federation Hub integration is
C4 Raven's own work, not part of OpenTAKServer.
