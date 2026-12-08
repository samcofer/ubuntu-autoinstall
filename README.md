# ubuntu-autoinstall

Remaster the stock **Ubuntu 22.04 Live Server** ISO into an **unattended NoCloud autoinstall** ISO
that produces a bare-metal (or ESXi VM) host which is **Ansible-ready on first boot**: a fixed LAN IP,
an `ansible` sudo service account with an authorized SSH key, and a self-contained Python/Ansible venv.

The autoinstall pattern here is a personalized fork of Jim Angel's blog post + accompanying YouTube
walkthrough (both credited below). It produced the entire running homelab fleet
(`control-node`, `k8s-control`, `k8s-worker1/2`, `slurm-submit`).

- Video reference: https://www.youtube.com/watch?v=DtXZ6BMaKbA&t=18s
- Article reference: https://www.jimangel.io/posts/automate-ubuntu-22-04-lts-bare-metal/#solution-deep-dive
- GitHub: https://github.com/samcofer/ubuntu-autoinstall

> **Two seeds.** The repo root (`user-data`, `meta-data`, `grub.cfg`, `ip_config.sh`, `python.sh`, `esxi/`) is
> the **Ubuntu 22.04** seed. It is **frozen**: every ISO already burned points its GRUB at `main/`, and it's the
> 22.04 rollback path. **Ubuntu 26.04** work lives in [`2604/`](2604/README.md), which is pinned per ISO to a
> commit SHA and has no runtime `curl`. The rest of this README describes the 22.04 seed.

---

## What this does, end to end

```
Remastered ISO boots
      │  GRUB auto-selects "Try or Install Ubuntu Server" (5s timeout)
      │  kernel args: autoinstall quiet ds=nocloud;s=https://raw.githubusercontent.com/samcofer/ubuntu-autoinstall/main/
      ▼
subiquity fetches user-data + meta-data FROM RAW GITHUB (not the ISO)
      │  installs: samcofer user (hashed pw), OpenSSH (pw auth ON), gh, default LVM, security updates
      ▼
late-commands (installer env, target at /target)
      │  random hostname ubuntu-host-<hex>, /etc/issue banner, grow root LV to 100% VG + resize2fs
      │  shutdown -h now   (operator pulls install media)
      ▼
Operator powers on → installed-system first boot → nested cloud-init runcmd:
      │  1. ip_config.sh  – claim first free IP in 10.10.10.61–69, rewrite netplan
      │  2. python.sh     – install /opt/python/3.11.3, seed ansible venv
      │  3. history timestamps, console rotate/font, apt upgrade -y, reboot
      │  users: create `ansible` (group sudo, NOPASSWD, control-node's key)
      ▼
Host is reachable as ansible@<ip> with passwordless sudo  →  ANSIBLE TAKES OVER
      (ansible_config repo: hostname playbook renames host, then installs k3s/slurm/etc.)
```

The autoinstall's responsibility **ends at "ansible-ready."** Everything after that (final hostname,
role software, config) is owned by the `ansible_config` repo running from `control-node`.

---

## Repository layout

| File | Role |
|---|---|
| `grub.cfg` | Replacement GRUB menu for the remastered ISO; forces `autoinstall` and points at the **remote** NoCloud datasource over HTTPS |
| `user-data` | The bare-metal autoinstall config (`#cloud-config` → `autoinstall:`, schema `version: 1`) |
| `meta-data` | Empty (0 bytes). Required to exist for NoCloud; instance identity comes from the ISO volume label |
| `esxi/user-data` | ESXi / VMware VM variant of the autoinstall config (see caveats below) |
| `esxi/meta-data` | Empty (0 bytes) |
| `python.sh` | First-boot script: installs Posit-built Python 3.11.3 to `/opt/python`, bootstraps the `ansible` venv |
| `ip_config.sh` | First-boot script: probes 10.10.10.61–69, claims the first free IP, rewrites netplan |
| `README.md` | This file |

### The datasource is REMOTE — read this before editing anything

`grub.cfg` sets `ds=nocloud;s=https://raw.githubusercontent.com/samcofer/ubuntu-autoinstall/main/`.
cloud-init/subiquity fetch `user-data` and `meta-data` **from the `main` branch on raw GitHub at install
time**, not from the ISO. Consequences:

- **Editing `main` on GitHub changes what every future install does** — including installs from ISOs
  you burned months ago. There is no version pinning.
- The `user-data`/`meta-data` copied into the ISO by the remaster steps below are effectively a
  **fallback**; the live behavior is driven by GitHub `main`.
- **An install requires working internet + DNS + GitHub reachability at boot time.** A LAN-only or
  air-gapped rebuild will fail (both the datasource fetch and the two `curl | bash` first-boot scripts).

---

## What `user-data` configures (bare-metal)

- **identity**: user `samcofer` (uid 1000), SHA-512 crypt password hash (see Security Warning), realname Sam Cofer.
- **network** (installer-time netplan v2): interface key `eth` with `match: name: en*` (matches `eno1`/`ens*`/`enp*`),
  temporary static `10.10.10.71/24` (reassigned by `ip_config.sh`), nameservers `10.10.10.62`, `10.10.10.63`,
  default route via `10.10.10.1`.
- **ssh**: `install-server: true`, `allow-pw: true` (password auth enabled network-wide), one RSA authorized key
  (`samcofer@github/88401982`) on the `samcofer` identity account.
- **packages**: `gh` (GitHub CLI — pulled from universe, needs network). **updates**: `security`.
- **late-commands** (installer env): randomize hostname to `ubuntu-host-<6 hex>`, write `/etc/issue` banner
  (hardcoded "Ubuntu 22.04 LTS"), `lvextend -l +100%FREE` + `resize2fs` on `ubuntu--vg-ubuntu--lv` (works around
  subiquity's small default LV — there is no explicit `storage:` block), then `shutdown -h now`.
- **nested `user-data:` (installed-system first boot)**:
  - `timezone: America/Chicago`
  - `runcmd`: fetch+run `ip_config.sh` then `python.sh` from raw GitHub (logged to `/root/ip_config.log`,
    `/root/python.log`); write `/etc/profile.d/history_time.sh` (`HISTTIMEFORMAT`); rotate console + bump
    console font (for a physically mounted small screen); `apt update && apt upgrade -y && reboot`.
  - `users`: create `ansible` — `groups: sudo`, `lock-passwd: true` (key-only), authorized key
    `samcofer@Sam-WorkLaptop` (a **different** key from the identity key; this is the key the Ansible control
    node uses), and `sudo: ALL=(ALL) NOPASSWD:ALL`.

### `python.sh`

Installs a fixed, self-contained **Python 3.11.3** (Posit's build, so it matches the Posit interpreters) to
`/opt/python/3.11.3`, adds it to `PATH` via `/etc/profile.d/python.sh`, and appends a login-shell hook that —
**only for user `ansible`** — creates `~/.venv`, `pip install ansible`, and sources the venv from `~ansible/.bashrc`.

```
PYTHON_VERSION="3.11.3"
curl -O https://cdn.rstudio.com/python/ubuntu-2204/pkgs/python-3.11.3_1_amd64.deb
gdebi -n python-3.11.3_1_amd64.deb        # → /opt/python/3.11.3
```

### `ip_config.sh`

```
for i in {61..69}; do ip="10.10.10.$i"; ping -c1 -W1 $ip &>/dev/null || { export MYIP="$ip/24"; break; }; done
```

Claims the first address in **10.10.10.61–69** that does not answer ping, rewrites the installer netplan
`.71 → chosen IP` as `01-custom-config.yaml`, moves the original `00-installer-config.yaml` to `/root`, and
`netplan apply`. This is why the fleet is `.61–.65`. Nothing pins hostname↔IP — that is Ansible inventory's job.

---

## ESXi variant (`esxi/`)

Same schema as bare-metal, but it is **stale/drifted** — do not use without fixing it first:

| Aspect | bare-metal `user-data` | `esxi/user-data` |
|---|---|---|
| NIC | `eth` + `match: name: en*` | hardcoded `ens160` (vmxnet3), no match |
| DNS nameservers | `10.10.10.62`, `10.10.10.63` | **`10.10.10.23`** (old value, host is currently DOWN) |
| First-boot runcmd | ip_config.sh **+ python.sh** + history + console + apt upgrade + reboot | **only** ip_config.sh |
| `packages: [gh]` | present | absent |
| console rotation | present | absent (headless VM) |

A VM built from `esxi/user-data` today would **not** get `/opt/python` + the ansible venv and would point DNS
at a dead host. Treat it as legacy until updated.

---

## Prerequisites

- A host with **network + DNS + reachability to `raw.githubusercontent.com` and `cdn.rstudio.com` at boot time.**
- The stock **Ubuntu 22.04.x live-server amd64** ISO.
- `xorriso` on the workstation doing the remaster.
- A free IP in **10.10.10.61–69** and the `.62`/`.63` AdGuard resolvers reachable (for netplan DNS).
- LAN with default route `10.10.10.1`.

---

## Remaster procedure (xorriso)

For `ubuntu-22.04.3-live-server-amd64.iso`:

```bash
# 1. Extract ISO contents + El Torito boot images
mkdir source-files
xorriso -osirrox on -indev ubuntu-22.04.3-live-server-amd64.iso \
    -extract_boot_images source-files/bootpart \
    -extract / source-files

# 2. (fallback datasource) drop user-data + empty meta-data into a nocloud dir
cd source-files/
mkdir nocloud
cp ../../user-data .          # copies user-data into source-files root
touch nocloud/meta-data       # must exist (empty) for NoCloud

# 3. Replace the GRUB menu
cd boot/grub/
chmod 644 grub.cfg
cp ../../../grub.cfg .
cd ../../

# 4. Repack a hybrid BIOS-bootable ISO
xorriso -as mkisofs -r -V "ubuntu-autoinstall" -J \
    -boot-load-size 4 -boot-info-table -input-charset utf-8 \
    -eltorito-alt-boot \
    -b bootpart/eltorito_img1_bios.img -no-emul-boot \
    -o ../installer.iso .
```

Caveats:

- **`-V "ubuntu-autoinstall"` volume label is significant** — NoCloud keys off it and it matches the GRUB
  menu title. Keep it consistent.
- The old README's file list said `/boot/grub.cfg` and `/nocloud/{user-data,meta-data}`, but the grub path
  actually used is `boot/grub/grub.cfg`. Use the real path above.
- This recipe wires **BIOS El Torito only** (`eltorito_img1_bios.img`). **UEFI-only machines are not
  guaranteed to boot** — you'll need to add the EFI image (`eltorito_img2_uefi.img` /
  `-e ... -isohybrid-gpt-basdat`).
- Because the datasource is remote (see above), the baked-in `nocloud/user-data` is only a fallback.

---

## ⚠️ SECURITY WARNING

This repo is **public**, and the install path pulls executable scripts from raw GitHub with no integrity
checks. Do not treat any of the following as safe:

1. **Hashed password committed to a public repo.** `user-data` and `esxi/user-data` contain a SHA-512
   (`$6$…`) crypt hash for `samcofer`. It is crackable offline — treat the password as **compromised and
   rotate it**. The value itself lives in the repo; do not reuse that password anywhere.
2. **Password SSH auth enabled fleet-wide.** `ssh.allow-pw: true` + `install-server: true` means every host
   accepts password logins over the network.
3. **NOPASSWD sudo for a laptop key.** The `ansible` account has `ALL=(ALL) NOPASSWD:ALL` and authorizes the
   `samcofer@Sam-WorkLaptop` key. Compromise of that private key = passwordless root on the whole fleet. The
   private counterpart lives on `control-node` at `~/.ssh/ansible` — it is the crown jewel; guard it.
4. **Unpinned `curl | bash` from raw GitHub.** Both `grub.cfg` (datasource) and the first-boot `runcmd`
   (`ip_config.sh`, `python.sh`) fetch code from `main` with no checksum, tag, or signature. Whoever controls
   the repo controls **every future install and every first boot**. This is an active supply-chain exposure.

At minimum: rotate the password, disable `allow-pw`, pin the datasource + scripts to a tag or vendor them
into the ISO, and scope sudo.

---

## Known defects (fix during any 24.04/26.04 refresh)

- **`python.sh` here-doc expansion bug** — the venv-seed `cat <<EOT >>` uses an **unquoted** `EOT`, so
  `$(whoami)`/`~` expand at build time (as root) instead of per-login. Result: the `ansible` venv hook is
  unreliable (present on `control-node`, **absent on `k8s-control`**). Should be `<<'EOT'`.
- **Duplicate `GRUB_CMDLINE_LINUX`** — the console-rotate step *appends* a second `GRUB_CMDLINE_LINUX=` line
  to `/etc/default/grub` instead of editing the existing one (cosmetic; only the second wins).
- **Racy IP picker** — `ip_config.sh`'s ping-based claim can hand two simultaneously-booting hosts the same
  address, and depends on ICMP being answered. Prefer DHCP reservations or per-host cloud-init.
- **Stale ESXi DNS + missing python.sh** — see the ESXi table above.
- **Stale `/etc/issue`** — banner is a hardcoded "Ubuntu 22.04 LTS" with the temporary `.71` IP baked in at
  install time; it never reflects the final IP.

See `CLAUDE.md` in this repo for the full 26.04 change-list and agent orientation.
