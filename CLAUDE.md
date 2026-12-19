# CLAUDE.md — ubuntu-autoinstall (agent orientation)

You are looking at the repo that remasters the stock **Ubuntu 22.04 Live Server** ISO into an
**unattended NoCloud autoinstall** ISO. Its single job: produce a host that is **Ansible-ready on first
boot** (fixed LAN IP, `ansible` sudo account with an authorized key, self-contained Python/Ansible venv).
It then hands off to the `ansible_config` repo. This is a fork of Jim Angel's autoinstall pattern.

Read `README.md` in this repo for the operator-facing procedure. This file is for you.

**Two seeds (2026-12-08).** The repo root is the **22.04** seed, and it is **frozen**: burned ISOs point at
`main/`, and it's the rollback path, so don't edit it for 26.04. **26.04** lives in `2604/` (see
`2604/README.md`). Its `build-iso.sh` pins the GRUB datasource to a 40-hex commit SHA. The first-boot IP script is
embedded in `2604/user-data` (keep it byte-identical to `2604/ip_config.sh`; run `2604/check-embedded.sh`), with a
MAC → hostname/IP table instead of ping-picking, no `python.sh`, `storage: sizing-policy: all`, and BIOS+EFI boot
via `xorriso -boot_image any replay`. The sections below describe the 22.04 seed unless they say otherwise.

## Relation to the other repos / the live homelab

- **This repo** builds the OS and gets to "ansible-ready." It does **not** set the final hostname or install
  any role software.
- **`ansible_config`** takes over. It runs from the workstation with `bin/ansible-driver` (since 2026-12-16; no node has a
  checkout). On a 22.04 install its `hostname` playbook renames `ubuntu-host-<hex>` → `control-node`/`k8s-control`/
  `k8s-worker1/2`/`slurm-submit`. The 26.04 seed sets the name from its MAC table, and `hostname.yml` keeps it. Then
  role playbooks install k3s / slurm / Posit / etc.
- **`homelab-k8s`** is the GitOps source for what eventually runs on the k3s nodes; unrelated to provisioning.
- The fleet ran 22.04.5 installs from the root seed until **2026-12-16 – 12-19**, when every node was rebuilt from the
  26.04 `2604/` seed (Ubuntu 26.04.1, kernel 7.0.0-48; evidence in `2604/README.md`, "Test items"). "Live-verified
  state" below is the 22.04 record, kept as history.

## File inventory

| File | What it is |
|---|---|
| `grub.cfg` | Remastered GRUB menu. First entry forces `autoinstall quiet` and sets the **remote** datasource |
| `user-data` | Bare-metal autoinstall (`#cloud-config` → `autoinstall:` v1). The real config |
| `meta-data` | Empty (0 bytes) — required by NoCloud, identity comes from ISO volume label |
| `esxi/user-data` | VMware variant — **stale**, see below |
| `esxi/meta-data` | Empty (0 bytes) |
| `python.sh` | First-boot: install `/opt/python/3.11.3`, seed `ansible` venv |
| `ip_config.sh` | First-boot: claim first free IP in 10.10.10.61–69, rewrite netplan |
| `2604/` | Ubuntu 26.04 seed: `user-data` (embeds `ip_config.sh`), `meta-data`, `ip_config.sh`, `check-embedded.sh`, `build-iso.sh`, `README.md`; `USB-STICK.md` + `write-usb-windows.ps1` (write/inspect install sticks); `examples/` (reference user-data, never fetched) |

## The one thing you must internalize: the datasource is REMOTE

`grub.cfg` uses `ds=nocloud;s=https://raw.githubusercontent.com/samcofer/ubuntu-autoinstall/main/`.
subiquity/cloud-init fetch `user-data` + `meta-data` **from the `main` branch on raw GitHub at install time**,
and the first-boot `runcmd` `curl`s `ip_config.sh` and `python.sh` from raw GitHub too.

Therefore: **editing `main` changes the behavior of every future install**, including installs from ISOs
already burned — there is no pinning. The `user-data`/`meta-data` baked into the ISO by the remaster are just
a fallback. Also: **installs need internet + DNS + GitHub reachability at boot** or they fail.

## The two real bugs

1. **`python.sh` here-doc expansion.** The venv-seed block uses an **unquoted** `cat <<EOT >>`, so `$(whoami)`
   and `~` expand at build time (running as root) instead of per-login. The emitted `/etc/profile.d/python.sh`
   bakes in `root`/`/root`, so the `ansible` venv auto-create is unreliable — it exists on `control-node`
   (created out-of-band) but is **absent on `k8s-control`**. Fix: `<<'EOT'` to defer expansion.
2. **Duplicate `GRUB_CMDLINE_LINUX`.** The console-rotate runcmd *appends* a second `GRUB_CMDLINE_LINUX=` line
   to `/etc/default/grub` rather than editing the existing one. Live grub shows it twice; only the second
   takes effect. Cosmetic but sloppy.

## Other hazards / drift

- **`ip_config.sh` is racy.** Ping-based "first free IP in .61–.69" — two hosts booting at once can both grab
  `.61`, and it depends on ICMP being answered. Nothing pins hostname↔IP (Ansible inventory does that).
- **Stale ESXi variant.** `esxi/user-data` still has DNS `10.10.10.23` (that host is currently DOWN), a
  hardcoded `ens160` NIC, no `python.sh`, no `gh`. A VM built from it would have no Python/venv and dead DNS.
  Treat as legacy; sync it with the bare-metal file before use.
- **Stale `/etc/issue`.** Hardcoded "Ubuntu 22.04 LTS" with the temporary `.71` IP baked in at install time.
- **Root seed DNS never exercised.** HEAD (`9f89cad`, 2025-05-09) changed the 22.04 autoinstall DNS `.23 → .62/.63`,
  but every 22.04 node was installed before that commit, and all of them have since been rebuilt from `2604/`. So the
  root seed's `.62/.63` has still never run in a real install.

## Secrets (existence only — never print values)

- **SHA-512 password hash** for `samcofer` in `user-data` and `esxi/user-data` — committed to a PUBLIC repo,
  crackable offline, treat as compromised.
- Two RSA **public** keys: `samcofer@github/88401982` (identity user) and `samcofer@Sam-WorkLaptop` (the
  `ansible` NOPASSWD-sudo account). The **private** counterpart of the ansible key lives on `control-node` at
  `~/.ssh/ansible` — crown jewel. Public keys are non-secret but identify the operator.
- `python.sh` / `ip_config.sh` contain no secrets.
- Security posture is bad by design: hashed pw in public repo, `allow-pw: true`, NOPASSWD sudo, unpinned
  `curl | bash` from raw GitHub. See README's SECURITY WARNING.

## Ubuntu 26.04 (or 24.04) change-list

| Item | Where | 22.04 value | Change |
|---|---|---|---|
| Python `.deb` URL | `python.sh` | `cdn.rstudio.com/python/ubuntu-2204/.../python-3.11.3_1_amd64.deb` | Repoint to `ubuntu-2604` build + newer Python; verify Posit publishes it |
| `/etc/issue` banner | `user-data` late-cmd | hardcoded "Ubuntu 22.04 LTS" | Update string, or derive from `lsb_release` |
| `grub.cfg` menu | `grub.cfg` | 22.04 subiquity menu | Regenerate from the new ISO's `/boot/grub/grub.cfg`; casper paths persist, memtest/menu differ |
| ISO name / boot images | README xorriso | `ubuntu-22.04.3-live-server`, `eltorito_img1_bios.img` | New ISO name; verify El Torito image names; add UEFI boot image for UEFI targets |
| autoinstall schema | `user-data` | `version: 1` | Still accepted, but validate against the new subiquity; consider a real `storage:` block instead of the LVM-grow late-command hack |
| `gh` package | `user-data` packages | universe | Confirm availability; consider official gh apt repo |
| NIC name (esxi) | `esxi/user-data` | `ens160` | Re-verify predictable names under new VMware tools |
| kernel package | `user-data` | `linux-generic` | Fine; consider HWE for newer hardware |

While refreshing, also fix the two real bugs (here-doc `<<'EOT'`, duplicate `GRUB_CMDLINE_LINUX`), the racy IP
picker, and the stale ESXi variant.

## Conventions

- Plain GitHub markdown in this repo (no Obsidian wikilinks — the vault lives elsewhere).
- Don't print secret values. State that a secret exists and where it lives.
- Every fact should trace to the code or verified live state. The homelab uses `10.10.10.0/24`, default route
  `.1`, AdGuard DNS `.62/.63`, and the node fleet occupies `.61–.65`.

## Live-verified state (22.04 installs, before the 2026-12-16 – 12-19 rebuilds)

`ssh ansible@{control-node,k8s-control}`, Ubuntu 22.04.5 LTS:

- `control-node`: hostname renamed by Ansible (not `ubuntu-host-*`); `ansible` in group 27 (sudo);
  `samcofer` uid 1000; `/opt/python/3.11.3` present; `~ansible/.venv` present (ansible-core 2.15.5);
  netplan only `01-custom-config.yaml` (ip_config.sh ran, chose `.61`); `/etc/issue` still shows `.71` (stale);
  `GRUB_CMDLINE_LINUX` appears twice (append bug).
- `k8s-control`: same **except `~ansible/.venv` is ABSENT** — the python.sh venv hook did not fire
  (here-doc bug).
