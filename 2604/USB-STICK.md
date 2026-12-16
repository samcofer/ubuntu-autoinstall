# 26.04 install sticks: write, inspect, and the stick replaced on 2026-12-16

The 26.04 install runs from a USB stick at the rack ([README](README.md#install-flow-owner-decision-2026-12-08-usb-stick-at-the-rack)).
This page covers writing the ISO to a stick from a Windows workstation, what a live boot leaves on a stick,
and a host-neutral record of what the stick held before it was re-imaged on 2026-12-16.

## Write the ISO from Windows

[`write-usb-windows.ps1`](write-usb-windows.ps1) raw-writes an ISO to one USB disk, like `dd`. Run it from an
**elevated** PowerShell 7. It:

- refuses unless the disk number, serial, byte size and `BusType` USB all match and the disk is neither the boot
  nor the system disk (get them non-elevated with `Get-Disk`);
- with `-BackupImage`, copies the whole stick first and stops before any write if the copy is short;
- runs `Clear-Disk -RemoveData -RemoveOEM` (drops both GPT copies), writes the ISO in 4 MiB chunks, then reads back
  the ISO's length and compares sha256 with `-IsoSha256`.

Traps hit on 2026-12-16 (all handled in the script):

- `[Math]::Min($buf.Length, $int64)` resolves to the **Int32** overload and throws (`Cannot convert value
  "30765219840" to type "System.Int32"`) on a stick larger than 2 GiB. Cast both arguments to `[int64]`.
- `Set-Disk -IsOffline $true` fails on removable media ("Removable media cannot be set to offline"). It isn't
  needed: after `Clear-Disk` the stick has no volumes for Windows to hold.
- After the write Windows may offer to format the stick (it sees the EFI partition). Cancel.
- From WSL, stage the ISO on `C:` first: an elevated process can't be relied on to read `\\wsl.localhost`.

Result on 2026-12-16: `ubuntu-autoinstall-2604-931601d.iso` (2,927,230,976 B, sha256
`ca6837e7f050d8d3d988e87598aa2608b4d36b7aa7fa861c99aeae9c6a2e913a`) written in 143 s to a 32 GB USB 3.2 stick, read-back
sha256 equal. The 30.8 GB backup of the old contents took 297 s.

## What a live boot leaves on a stick

- **casper adds a `writable` partition.** On the first live boot it creates an ext4 partition labelled `writable`
  in the space after the ISO (GPT type Linux filesystem, partition 4) and rewrites the hybrid partition table. After
  that, the stick's first ISO-length bytes no longer hash to the ISO's sha256. Compare with `cmp` instead: on the
  2026-12-16 stick only **sectors 0–2** (the protective MBR, the GPT header and the first entries, 60 bytes) differed
  from the published ISO.
- **subiquity keeps its logs there**, in `install-logs-<date>.<n>/`: `crash/` (apport reports) and `log/`, including
  `log/installer/autoinstall-user-data`, the config that reproduces that install, plus curtin's and subiquity's logs
  and the live session's journal. `<date>` is the live system's clock. On hardware with a bad RTC and no network
  time it can be years off (2017 on this stick; the file mtimes said 2026-07-27).
- **Read it without mounting.** Copy partition 4 out with `dd` (offsets from the GPT), list and extract it with
  `debugfs -R 'rdump /install-logs-… <dir>' <image>`, and read the ISO side with `pycdlib`. Nothing on the stick is
  executed. The saved user-data holds the user's password hash, so treat the logs as secret.

## The stick replaced on 2026-12-16

- **ISO:** the stock `ubuntu-26.04.1-live-server-amd64.iso`, *Ubuntu-Server 26.04.1 LTS "Resolute Raccoon" - Release
  amd64 (20260826)*, 2,927,861,760 B, published sha256 `cc8a95cde20f6ced61a322420de00f10cc3c90ced545daa46cb9c1a117f1d927`.
  Byte-identical to it except sectors 0–2 (above). Its GRUB menu is stock (no `autoinstall`, no `ds=nocloud`, no
  `nocloud/` seed), so it was a manual-install stick, not one built from this repo.
- **Its `writable` partition** (25.9 GiB, 624 MiB used, mounted twice) held two interactive installs of one Wi-Fi-only
  laptop with eMMC storage, both on 2026-07-27:
  1. **Failed.** Eight apport reports *"applying network crashed with CalledProcessError"*, then the guided-storage
     screen crashed: `TypeError: 'NoneType' object is not iterable` in `subiquity/models/filesystem.py`
     `_actions_from_config` (subiquity snap revision 7403), so the installer never reached the install step.
  2. **Succeeded.** The live session installed `wpasupplicant` (Wi-Fi), then curtin installed the system.
- **Reusable config:** the second install's saved `autoinstall-user-data`, with identifying values replaced by
  placeholders, is [`examples/emmc-wifi-laptop.user-data`](examples/emmc-wifi-laptop.user-data):
  - storage: GPT on `/dev/mmcblk0`, a 1.05 GiB FAT32 ESP and the rest ext4 `/`, no LVM and no swap (the eMMC serial
    is dropped);
  - OpenSSH with password login and no imported keys; `linux-generic`; security updates only; no codecs or extra
    drivers; `en_US.UTF-8`, US keyboard;
  - network: subiquity saved `wifis: {}` because it leaves the Wi-Fi PSK out, so the example adds a placeholder
    `wifis:` block with DHCP. Fill it in at build time and never commit the PSK.
- The raw backup of the old stick and the files extracted from it were deleted after this page and the private
  homelab docs were written (owner's decision, 2026-12-16).
