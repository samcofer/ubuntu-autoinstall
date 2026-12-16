# 2604/ — Ubuntu 26.04 autoinstall seed

The seed for rebuilding fleet nodes on **Ubuntu 26.04.1 LTS** (`ubuntu-26.04.1-live-server-amd64.iso`).
The first host is `slurm-submit` (10.10.10.65), the pilot for the 26.04 rebuild. The plan is in homelab-docs
(Ubuntu 26.04 Upgrade, the slurm-submit rebuild section).

**The root of this repo is the 22.04 seed. It is frozen** so that ISOs already burned, and the 22.04 rollback
path, keep doing exactly what they did (their GRUB points at `main/`, the repo root). Don't edit the root files
for 26.04 work; edit `2604/`.

**Status (2026-12-08): untested.** The seed validates against the subiquity `26.04.1` autoinstall schema, and
the scripts pass `bash -n` and shellcheck. Nothing has been built or installed from it yet (see Open test items).

## Files

| File | What it is |
|---|---|
| `user-data` | The 26.04 autoinstall (`#cloud-config` → `autoinstall:` v1) |
| `meta-data` | Empty (0 bytes), like the root one |
| `ip_config.sh` | First-boot network identity. **Embedded** in `user-data` (`write_files` → `/root/ip_config.sh`); this copy is the reviewable source |
| `check-embedded.sh` | Fails unless the embedded copy is byte-identical to `ip_config.sh`. Run it after every edit |
| `build-iso.sh` | Builds the ISO, pinned to one commit SHA |
| `USB-STICK.md` | Writing an install stick from Windows, what a live boot leaves on a stick, and the stick re-imaged on 2026-12-16 |
| `write-usb-windows.ps1` | Elevated PowerShell 7: raw-write an ISO to one verified USB disk (optional full backup first), read-back sha256 check |
| `examples/emmc-wifi-laptop.user-data` | Reference only, never fetched: host-neutral autoinstall for an eMMC, Wi-Fi-only laptop, from a saved interactive install |

## What differs from the 22.04 seed, and why

| Change | 22.04 (root) | 26.04 (`2604/`) | Why |
|---|---|---|---|
| Datasource pinning | GRUB `s=…/main/`; first boot `curl`s `ip_config.sh` + `python.sh` from `main` | GRUB `s=…/<commit-sha>/2604/` (set by `build-iso.sh`), **no runtime `curl`**: the IP script is embedded | S-14 (supply chain): an ISO built from commit X installs exactly X. A later merge to `main` can't change it |
| IP / hostname | ping-pick the first free address in `.61–.69`; hostname stays `ubuntu-host-<hex>` until Ansible renames it | **MAC table** → fixed hostname + IP (`.61–.65`). Unknown MACs ping-pick only in `.66–.69` | Deterministic. A rebuilt `slurm-submit` comes back as `slurm-submit`/`.65` even if another node happens to be down |
| Netplan | rewrites `00-installer-config.yaml` by name | writes `/etc/netplan/01-static.yaml` (0600, `match: macaddress`), stages any file holding `.71` into `/root/netplan-installer.*` | 24.04+ installers may name the file differently. `netplan generate` failure restores the installer file and keeps `.71`, so the host stays reachable |
| cloud-init after first boot | default | `/etc/cloud/cloud.cfg.d/99-homelab-identity.cfg`: `network: {config: disabled}`, `preserve_hostname: true` | Keeps cloud-init from re-rendering network config or resetting the hostname on later boots |
| Storage | default LVM layout + `lvextend -l +100%FREE` / `resize2fs` late-commands | `storage: layout: {name: lvm, sizing-policy: all}` | `sizing-policy: all` is documented in the subiquity `26.04.1` autoinstall reference ("Allocate all remaining VG space to the root LV") |
| `python.sh` (`/opt/python` + ansible venv) | yes, from the Posit CDN | **dropped** | ansible-core 2.20 drives `/usr/bin/python3` (3.14) directly. Posit publishes no `ubuntu-2604` Python (403, 2026-12-08), and Workbench Python is the `ansible_config` `common` role's job. This also removes the here-doc bug |
| `/etc/issue` | hardcoded "Ubuntu 22.04 LTS" + the install-time `.71` | agetty escapes `\S{PRETTY_NAME} \n \l` / `IP - \4`, expanded at each login prompt | Always shows the real OS, hostname and current IP |
| GRUB cmdline | appends a second `GRUB_CMDLINE_LINUX=` | edits the existing line in place (`sed`), appends only if absent | Fixes the duplicate-line bug |
| Boot media | hand-extracted El Torito images, BIOS only | `xorriso … -boot_image any replay` keeps Canonical's BIOS **and** EFI boot setup | The whole fleet boots UEFI (verified 2026-12-04). The README's "verify El Torito image names" step is no longer needed |

Unchanged on purpose: identity (`samcofer`, the S-13 hash, which is owner-accepted), `ssh` (`allow-pw`, keys),
`packages: [gh]`, `updates: security`, the `ubuntu-host-<hex>` late-command, console rotation and font, history
timestamps, `apt upgrade` + reboot, the `ansible` user (NOPASSWD sudo, the `samcofer@Sam-WorkLaptop` key), the
install-time static `10.10.10.71/24` with DNS `.62/.63`, and the `shutdown -h now` late-command (so the USB stick
can be pulled).

### The MAC table

From the homelab-docs Hardware Inventory (2026-12-08). A new node needs a row in `ip_config.sh` (then re-embed
it and run `check-embedded.sh`), or it lands on the `.66–.69` fallback.

| MAC | Host | IP |
|---|---|---|
| `e8:6a:64:3e:8e:cf` | control-node | 10.10.10.61 |
| `e8:6a:64:32:c1:e6` | k8s-control | 10.10.10.62 |
| `e8:6a:64:4f:f3:a2` | k8s-worker1 | 10.10.10.63 |
| `e8:6a:64:4f:ef:6d` | k8s-worker2 | 10.10.10.64 |
| `e8:6a:64:31:4f:17` | slurm-submit | 10.10.10.65 |

If the table IP already answers ping (an address conflict), the script refuses and leaves the host on `.71`.

## Build the ISO

1. Merge the `2604/` change and push it. Take the **full 40-hex SHA** of a commit that contains the seed you want.
   `build-iso.sh` refuses branches, tags and short SHAs, and checks that `…/<sha>/2604/user-data` and `meta-data`
   return HTTP 200 (`SKIP_REMOTE_CHECK=1` to bypass).
2. Download `ubuntu-26.04.1-live-server-amd64.iso` from releases.ubuntu.com. The script verifies sha256
   `cc8a95cde20f6ced61a322420de00f10cc3c90ced545daa46cb9c1a117f1d927` (SHA256SUMS, 2026-12-08).
3. On a host with `xorriso` (not installed on the workstation; the plan is a throwaway pod on cofer-cluster, which
   is owner-gated):
   ```bash
   2604/build-iso.sh <sha> ubuntu-26.04.1-live-server-amd64.iso ubuntu-autoinstall-2604-<short-sha>.iso
   ```
   It patches only `/boot/grub/grub.cfg`: it adds `autoinstall ds=nocloud\;s=https://raw.githubusercontent.com/samcofer/ubuntu-autoinstall/<sha>/2604/`
   to the first `linux /casper/vmlinuz` entry and sets `set timeout=5`. It prints the diff and the output sha256.
   It fails if the stock `grub.cfg` already contains `autoinstall`/`ds=nocloud`, or if the patch didn't land
   exactly once.
4. Write it to a USB stick (`dd` / Rufus / balenaEtcher).

The ISO keeps Canonical's volume label. A remote `s=` seed doesn't use the label; only a local NoCloud seed keys
off one (`cidata`).

## Install flow (owner decision 2026-12-08: USB stick at the rack)

1. Plug in the stick. Boot it once: F12 at the Lenovo splash, or `efibootmgr --bootnext <USB entry>` from the
   running OS if the firmware lists the stick.
2. GRUB auto-selects the first entry after 5 s. The installer fetches the pinned seed over HTTPS (needs internet,
   DNS and GitHub), installs unattended on static `.71`, then **powers off**.
3. Pull the stick and power on.
4. First boot: `ip_config.sh` sets the hostname and IP from the MAC table (log in `/root/ip_config.log`), then
   history timestamps, console tweaks, `apt upgrade`, and a reboot.
5. The host is reachable as `ansible@<ip>` with NOPASSWD sudo. `ansible_config` takes over (accept the new host
   key first: `ssh-keygen -R <ip>`).

Writing the stick from Windows, what a live boot leaves on it, and the record of the stick re-imaged on 2026-12-16:
[USB-STICK.md](USB-STICK.md) (script: [`write-usb-windows.ps1`](write-usb-windows.ps1)).

## Open test items (unverified until a VM test / first build)

- `build-iso.sh` against the real 26.04.1 ISO: that the stock first entry is `linux /casper/vmlinuz … ---` and has
  a `set timeout=` line (both checked by the script, which fails loudly otherwise), and that the replayed ISO boots
  under BIOS and UEFI.
- subiquity 26.04 accepting `sizing-policy: all` at runtime. It's in the 26.04.1 reference doc, but the JSON
  schema types `storage` as a bare `object`, so schema validation doesn't cover it.
- The netplan filename the 26.04 installer writes. The script greps for `.71` instead of assuming a name.
- agetty `\S{PRETTY_NAME}` / `\4` rendering on the 26.04 console.
- `hostnamectl` + `preserve_hostname` surviving reboots. The MAC lookup on the real NIC (`eno1` on the M720q).
- A full run in a UEFI VM (Proxmox OVMF; an unknown MAC exercises the `.66–.69` fallback) before slurm-submit.

## Validation done (2026-12-08)

- `jsonschema` (Draft 7) of the `autoinstall:` mapping against `autoinstall-schema.json` from
  canonical/subiquity tag `26.04.1`: 0 errors.
- `check-embedded.sh`: the embedded copy is byte-identical.
- `bash -n` and `shellcheck` 0.11.0 on all three scripts: clean.
- `build-iso.sh` with a fake ISO and an `xorriso` shim: it rejects a non-SHA ref, a wrong ISO sha256, an unpushed
  SHA (HTTP 404), an already-patched grub.cfg and a missing ` ---`, and patches a stock-shaped grub.cfg once.
