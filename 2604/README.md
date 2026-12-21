# 2604/ — Ubuntu 26.04 autoinstall seed

The seed for rebuilding fleet nodes on **Ubuntu 26.04.1 LTS** (`ubuntu-26.04.1-live-server-amd64.iso`).
`slurm-submit` (10.10.10.65) was the pilot (2026-12-16). Every fleet node has been rebuilt from this seed since
then; the last one finished 2026-12-19. The plan and the per-host rebuild records are in homelab-docs
(Ubuntu 26.04 Upgrade and its rebuild pages).

**This is the repo's only seed.** The 22.04 seed that used to sit at the repo root was retired on 2026-12-21
(owner's decision) and is archived on branch `archive/2204-seed`. Old 22.04 media point their GRUB at `main/`,
where it no longer exists, so don't boot them. The comparison table below is kept as the record of what changed.

**Status (2026-12-19): in use.** All five fleet nodes in the MAC table were installed from this seed between
2026-12-16 and 2026-12-19, from one install stick holding `ubuntu-autoinstall-2604-931601d.iso` (seed pinned to
`931601d`, the #1 merge). The [test items](#test-items-closed-2026-12-19) are closed except BIOS boot.

**That ISO predates #2** (`6d6f762`, `127.0.1.1` → the real hostname on the unknown-MAC path). Known-MAC hosts
aren't affected: their `127.0.1.1` line is right. A host that isn't in the MAC table, installed from the current
stick, keeps `127.0.1.1 sillyserver`. Build a new ISO from a SHA that contains #2 before installing such a host.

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

## What differs from the retired 22.04 seed, and why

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
3. On a host with `xorriso`. It isn't installed on the workstation. The `931601d` ISO was built on 2026-12-08 in a
   throwaway `ubuntu:26.04` pod on cofer-cluster (owner-approved, pod deleted afterwards):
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

## Test items (closed 2026-12-19)

Evidence comes from the Proxmox VM test (2026-12-08) and from a read-only check of the five installed hosts on
2026-12-19. The per-host detail is in homelab-docs.

| Item | Result |
|---|---|
| `build-iso.sh` against the real 26.04.1 ISO | **Passed** (2026-12-08). The stock first entry and the `set timeout=` line were found, and the patch landed once. The `931601d` ISO (2,927,230,976 B, sha256 `ca6837e7f050d8d3d988e87598aa2608b4d36b7aa7fa861c99aeae9c6a2e913a`) keeps the stock boot records: BIOS El Torito, the EFI image, and a protective MBR + GPT. |
| The replayed ISO boots under UEFI | **Passed**. It booted in the OVMF VM and on all five hosts, which are UEFI-only. Four of them run with **Secure Boot enabled**; the fifth has it off in firmware. |
| The replayed ISO boots under BIOS | **Still open.** The boot records are present, but no BIOS machine has booted the ISO, and the fleet has none. |
| subiquity honours `sizing-policy: all` | **Passed**. The root LV takes the whole VG with 0 free: 28.9 G in the VM, 235.42 G on each of the five hosts. |
| The netplan filename the installer writes | It's **`00-installer-config.yaml`**, the same name as on 22.04. `ip_config.sh` staged it on the VM and on all five hosts, so `/etc/netplan/` holds only `01-static.yaml`. |
| agetty `\S{PRETTY_NAME}` / `\4` | **Passed**. Both escapes are in `/etc/issue` on all five hosts. `agetty --show-issue` on a tty renders `Ubuntu 26.04.1 LTS <host> tty1` and `IP - <address>`. That was checked over `ssh -tt`, not at the physical console. |
| MAC lookup on the real NIC; hostname surviving reboots | **Passed**. All five logged `interface=eno1` and `known MAC -> <host> <ip>` in `/root/ip_config.log`. After 4–5 boots each, the static hostname and `127.0.1.1` are still right. cloud-init is off (subiquity's marker file, plus `preserve_hostname: true`). After first boot, ansible_config's `hostname.yml` manages both. |
| A full run in a UEFI VM before slurm-submit | **Passed 2026-12-08** in a Proxmox OVMF VM without Secure Boot keys enrolled. The unknown MAC took the `.66` fallback, and the install ran unattended in ~19 min. On the fleet hardware it takes ≈9–12 min. |

## Validation done (2026-12-08)

- `jsonschema` (Draft 7) of the `autoinstall:` mapping against `autoinstall-schema.json` from
  canonical/subiquity tag `26.04.1`: 0 errors.
- `check-embedded.sh`: the embedded copy is byte-identical.
- `bash -n` and `shellcheck` 0.11.0 on all three scripts: clean.
- `build-iso.sh` with a fake ISO and an `xorriso` shim: it rejects a non-SHA ref, a wrong ISO sha256, an unpushed
  SHA (HTTP 404), an already-patched grub.cfg and a missing ` ---`, and patches a stock-shaped grub.cfg once.
