# AutoSlice for Proxmox LXC

AutoSlice 1.5.63 packaged to run in a Debian 13 LXC container, without Docker (two systemd services).
Original application by Quiandro Segier (design: YoyoDesign), adapted by Romio23.

## Install

Run on the Proxmox VE host:

```bash
apt-get install -y git      # only if git is missing
git clone --depth 1 -b lxc-1.5.63 https://github.com/romio23/autoslice autoslice-lxc
bash autoslice-lxc/proxmox-install.sh
```

The script asks for confirmation, creates the container (2 cores, 2 GB RAM, 8 GB disk), installs the
app and prints the address, the username (`admin`) and a random password (shown once).

Defaults can be overridden:

```bash
CTID=150 STORAGE=local-lvm BRIDGE=vmbr0 VLAN=20 IP=192.168.1.50/24 GATEWAY=192.168.1.1 \
  bash autoslice-lxc/proxmox-install.sh
```

In an existing Debian 13 container, run `bash install.sh` inside it instead.

## Update

Take a snapshot or backup first, then:

```bash
git -C autoslice-lxc pull
CTID=150 bash autoslice-lxc/proxmox-install.sh
```

Database, uploads and configuration are kept.

## Paths

| What | Path |
|---|---|
| Application | `/opt/autoslice` |
| Database and uploads (back these up) | `/var/lib/autoslice` |
| Configuration | `/etc/autoslice/env` |
| Logs | `journalctl -u autoslice-backend -u autoslice-frontend` |

After changing the configuration: `systemctl restart autoslice-backend`.

## Users

Registration is closed by default. Open it in the admin page, let the user register, verify the
account in the admin page and close it again. Without SMTP, verification codes and password reset
links are written to the backend log.

## Access and login attempts

- An upload can only be opened by the user who uploaded it. Community downloads require a login;
  community photos are public.
- After 5 wrong passwords or verification codes an account is blocked for 15 minutes. The counter is
  per account, so someone else can block yours. To lift it: `systemctl restart autoslice-backend`.

## Reverse proxy

Point it at `http://<container-ip>:3000`; the backend only listens on localhost. Allow uploads up to
200 MB and a 10 minute timeout.

## Changes compared to 1.5.63

- Added the Proxmox and LXC install scripts.
- Removed built-in admin accounts and automatic admin rights by e-mail address.
- Limited login and verification attempts.
- G-code validation and community downloads require a login.
- "Registration open" is enforced and off by default.
- Fixed: 3D viewer and support overlay did not send the login token, login by username,
  changing a user's role.
- Uploads are removed after 7 days (`JOB_RETENTION_HOURS` in the configuration; the daily
  cleanup timer in `install.sh` uses 7 days as well).
- Removed the login notice.

The Windows build (prebuilt binaries, Electron app and batch files) has been removed from this
branch, including the Windows download buttons on the landing page. The Android files from the original repository are left in place and are not used by the LXC
install.
