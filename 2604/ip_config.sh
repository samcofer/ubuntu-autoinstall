#!/bin/bash
# 2604 first-boot network identity. Embedded verbatim in 2604/user-data (write_files ->
# /root/ip_config.sh) and run once from runcmd; this standalone copy must stay byte-identical
# (check: 2604/check-embedded.sh).
#
# Known MAC -> fixed hostname + IP (homelab-docs Hardware Inventory, 2026-12-08). Unknown MAC ->
# first free address in .66-.69 only (never the fleet's .61-.65), hostname stays ubuntu-host-<hex>.
# Any failure leaves the install-time 10.10.10.71 netplan in place, so the host stays reachable.
set -u
LOG=/root/ip_config.log
exec >>"$LOG" 2>&1
echo "== ip_config $(date -Is)"

INSTALL_IP=10.10.10.71
PREFIX=24
GATEWAY=10.10.10.1
DNS1=10.10.10.62
DNS2=10.10.10.63
SEARCH=cofer.me
NETPLAN=/etc/netplan/01-static.yaml
FALLBACK_POOL="66 67 68 69"

declare -A HOSTS=(
  [e8:6a:64:3e:8e:cf]="control-node 10.10.10.61"
  [e8:6a:64:32:c1:e6]="k8s-control 10.10.10.62"
  [e8:6a:64:4f:f3:a2]="k8s-worker1 10.10.10.63"
  [e8:6a:64:4f:ef:6d]="k8s-worker2 10.10.10.64"
  [e8:6a:64:31:4f:17]="slurm-submit 10.10.10.65"
)

# The interface holding the install-time address; fallback: first en* with carrier.
IFACE=$(ip -o -4 addr show | awk -v ip="$INSTALL_IP" '$4 ~ "^" ip "/" {print $2; exit}')
if [ -z "$IFACE" ]; then
  for d in /sys/class/net/en*; do
    [ -e "$d" ] || continue
    if [ "$(cat "$d/carrier" 2>/dev/null)" = 1 ]; then IFACE=${d##*/}; break; fi
  done
fi
if [ -z "$IFACE" ]; then
  echo "FATAL: no interface holds $INSTALL_IP and no en* has carrier; leaving netplan alone"
  exit 1
fi
MAC=$(tr 'A-F' 'a-f' < "/sys/class/net/$IFACE/address")
echo "interface=$IFACE mac=$MAC"

NAME=""
MYIP=""
if [ -n "${HOSTS[$MAC]:-}" ]; then
  read -r NAME MYIP <<< "${HOSTS[$MAC]}"
  echo "known MAC -> $NAME $MYIP"
  if ping -c 1 -W 1 "$MYIP" >/dev/null 2>&1; then
    echo "FATAL: $MYIP already answers ping (address conflict); keeping $INSTALL_IP"
    exit 1
  fi
else
  for i in $FALLBACK_POOL; do
    ip="10.10.10.$i"
    if ! ping -c 1 -W 1 "$ip" >/dev/null 2>&1; then MYIP=$ip; break; fi
  done
  if [ -z "$MYIP" ]; then
    echo "FATAL: unknown MAC and no free address in 10.10.10.{${FALLBACK_POOL// /,}}; keeping $INSTALL_IP"
    exit 1
  fi
  echo "unknown MAC -> fallback $MYIP (hostname unchanged: $(hostname))"
fi

# Stage the installer's netplan file(s) out of the way, write ours, validate; roll back on failure.
STAGE=$(mktemp -d /root/netplan-installer.XXXX)
for f in /etc/netplan/*.yaml; do
  [ -e "$f" ] || continue
  [ "$f" = "$NETPLAN" ] && continue
  if grep -qF "$INSTALL_IP" "$f"; then mv "$f" "$STAGE/"; echo "staged $f"; fi
done

umask 077
cat > "$NETPLAN" <<EOF
network:
  version: 2
  ethernets:
    lan:
      match:
        macaddress: "$MAC"
      addresses:
        - $MYIP/$PREFIX
      routes:
        - to: default
          via: $GATEWAY
      nameservers:
        addresses: [$DNS1, $DNS2]
        search: [$SEARCH]
EOF
chmod 600 "$NETPLAN"

if ! netplan generate; then
  echo "FATAL: netplan generate failed; restoring the installer config"
  rm -f "$NETPLAN"
  mv "$STAGE"/* /etc/netplan/ 2>/dev/null
  exit 1
fi

# Keep cloud-init from re-rendering network config or resetting the hostname on later boots.
cat > /etc/cloud/cloud.cfg.d/99-homelab-identity.cfg <<'EOF'
network: {config: disabled}
preserve_hostname: true
EOF

if [ -n "$NAME" ]; then
  hostnamectl set-hostname "$NAME"
fi
CUR=$(hostname)
# 127.0.1.1 carries the installer identity name (sillyserver); point it at the real hostname for every
# host. Before 2026-12-08 only known MACs got this, so fallback hosts kept "127.0.1.1 sillyserver".
sed -i "s/^127\.0\.1\.1[[:space:]].*/127.0.1.1 $CUR/" /etc/hosts
# Same line format as ansible_config playbooks/hostname.yml, so that play stays idempotent.
sed -i "/^${MYIP//./\\.}[[:space:]]/d" /etc/hosts
echo "$MYIP $CUR $CUR.$SEARCH" >> /etc/hosts

netplan apply
echo "done: $CUR $MYIP/$PREFIX on $IFACE"
