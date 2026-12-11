# AutoSlice for Proxmox LXC

AutoSlice 1.5.54 packaged to run in a Debian 13 LXC container, without Docker (two systemd services).
Original application by Quiandro Segier (design: YoyoDesign), adapted by Romio23.

## Install

Run on the Proxmox VE host:

```bash
apt-get install -y git      # only if git is missing
git clone --depth 1 -b lxc-1.5.54 https://github.com/romio23/autoslice autoslice-lxc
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

- An upload can only be opened by the user who uploaded it, or by an admin. Community downloads
  require a login; community photos are public.
- After 5 wrong passwords or verification codes an account is blocked for 15 minutes. The counter is
  per account, so someone else can block yours. To lift it: `systemctl restart autoslice-backend`.

## Reverse proxy

Point it at `http://<container-ip>:3000`; the backend only listens on localhost. Allow uploads up to
200 MB and a 10 minute timeout.

## Changes compared to 1.5.54

- Removed built-in admin accounts and automatic admin rights by e-mail address.
- Uploads and G-code validation require a login; uploads are private per user.
- Limited login and verification attempts.
- "Registration open" is enforced and off by default.
- Fixed: uploads over 10 MB, login by username, changing a user's role, unsafe upload file names.
- Uploads older than 7 days are removed.
- Removed the Windows, Android and Electron parts and the login notice.
