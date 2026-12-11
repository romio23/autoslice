#!/usr/bin/env bash
# Run on the Proxmox VE host: creates a Debian 13 LXC and installs AutoSlice in it.
# With CTID of an existing AutoSlice container it updates that container instead.
#
# Optional variables: CTID HOSTNAME_CT STORAGE TEMPLATE_STORAGE BRIDGE VLAN
#                     IP (dhcp or CIDR) GATEWAY CORES MEMORY DISK ADMIN_EMAIL YES=1
set -euo pipefail

SRC="$(cd "$(dirname "$0")" && pwd)"
HOSTNAME_CT="${HOSTNAME_CT:-autoslice}"
TEMPLATE_STORAGE="${TEMPLATE_STORAGE:-local}"
BRIDGE="${BRIDGE:-vmbr0}"
VLAN="${VLAN:-}"
IP="${IP:-dhcp}"
GATEWAY="${GATEWAY:-}"
CORES="${CORES:-2}"
MEMORY="${MEMORY:-2048}"
DISK="${DISK:-8}"
ADMIN_EMAIL="${ADMIN_EMAIL:-admin@example.com}"

die() { echo "ERROR: $*" >&2; exit 1; }

[ "$(id -u)" -eq 0 ] || die "Run as root."
command -v pct >/dev/null || die "pct not found: run this on a Proxmox VE host."
[ -f "$SRC/install.sh" ] || die "install.sh not found next to this script."

CTID="${CTID:-$(pvesh get /cluster/nextid)}"
UPDATE=0

if pct status "$CTID" >/dev/null 2>&1; then
  pct config "$CTID" | grep -qx "hostname: $HOSTNAME_CT" \
    || die "Container $CTID exists and is not named '$HOSTNAME_CT'. Nothing changed."
  UPDATE=1
fi

if [ -z "${STORAGE:-}" ] && [ "$UPDATE" -eq 0 ]; then
  STORAGES="$(pvesm status --content rootdir | awk 'NR>1 && $3=="active" {print $1}')"
  if echo "$STORAGES" | grep -qx local-lvm; then STORAGE=local-lvm
  else STORAGE="$(echo "$STORAGES" | head -n1)"; fi
  [ -n "$STORAGE" ] || die "No storage for containers found; set STORAGE=..."
fi

if [ "$UPDATE" -eq 1 ]; then
  echo "Update AutoSlice in container $CTID."
else
  echo "Create container $CTID ($HOSTNAME_CT): storage $STORAGE, ${DISK} GB, $CORES cores, ${MEMORY} MB,"
  echo "bridge $BRIDGE${VLAN:+, VLAN $VLAN}, IP $IP."
fi
if [ "${YES:-0}" != 1 ]; then
  read -r -p "Continue? [y/N] " answer
  [[ "$answer" =~ ^[yYjJ]$ ]] || die "Cancelled."
fi

if [ "$UPDATE" -eq 0 ]; then
  echo "==> Template"
  pveam update >/dev/null
  TEMPLATE="$(pveam available --section system | awk '{print $2}' | grep '^debian-13-standard' | sort -V | tail -n1)"
  [ -n "$TEMPLATE" ] || die "No Debian 13 template available."
  pveam list "$TEMPLATE_STORAGE" | grep -qF "$TEMPLATE" || pveam download "$TEMPLATE_STORAGE" "$TEMPLATE"

  NET="name=eth0,bridge=$BRIDGE,ip=$IP"
  [ -n "$VLAN" ] && NET="$NET,tag=$VLAN"
  [ -n "$GATEWAY" ] && NET="$NET,gw=$GATEWAY"

  echo "==> Creating container $CTID"
  pct create "$CTID" "$TEMPLATE_STORAGE:vztmpl/$TEMPLATE" --hostname "$HOSTNAME_CT" \
    --cores "$CORES" --memory "$MEMORY" --swap 512 --rootfs "$STORAGE:$DISK" \
    --net0 "$NET" --unprivileged 1 --features nesting=1 --onboot 1
fi

pct status "$CTID" | grep -q running || pct start "$CTID"

echo "==> Waiting for network"
online=0
for _ in $(seq 1 30); do
  if pct exec "$CTID" -- getent hosts deb.debian.org >/dev/null 2>&1; then online=1; break; fi
  sleep 2
done
[ "$online" -eq 1 ] || die "Container $CTID has no network/DNS. Fix that and rerun with CTID=$CTID."

echo "==> Copying files"
TMP="$(mktemp --suffix=.tar.gz)"
trap 'rm -f "$TMP"' EXIT
tar -czf "$TMP" -C "$SRC" backend frontend install.sh
pct push "$CTID" "$TMP" /root/autoslice.tar.gz
pct exec "$CTID" -- bash -c 'rm -rf /root/autoslice-src && mkdir /root/autoslice-src && tar -xzf /root/autoslice.tar.gz -C /root/autoslice-src && rm /root/autoslice.tar.gz'

echo "==> Installing inside the container"
pct exec "$CTID" -- env ADMIN_EMAIL="$ADMIN_EMAIL" bash /root/autoslice-src/install.sh \
  || die "Installation failed. Fix the cause and rerun with CTID=$CTID."

echo
echo "Container ID: $CTID  (update later with: CTID=$CTID bash proxmox-install.sh)"
