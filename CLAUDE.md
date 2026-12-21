# CLAUDE.md — ubuntu-autoinstall (agent orientation)

You are looking at the repo that remasters the stock **Ubuntu 26.04.1 Live Server** ISO into an
**unattended NoCloud autoinstall** ISO. Its single job: produce a host that is **Ansible-ready on first
boot** (fixed hostname and LAN IP from a MAC table, an `ansible` sudo account with an authorized key, the
distro `python3`). It then hands off to the `ansible_config` repo. This is a fork of Jim Angel's autoinstall
pattern.

Read `README.md` for the overview and `2604/README.md` for the procedure. This file is for you.

**One seed, in `2604/` (since 2026-12-21).** The 22.04 seed that used to sit at the repo root (`grub.cfg`,
`user-data`, `meta-data`, `ip_config.sh`, `python.sh`, `esxi/`) was retired by the owner on 2026-12-21 and
removed from `main`; it is archived unchanged on branch `archive/2204-seed` (commit `9dbee2b`). Don't restore
root-level seed files: an old 22.04 ISO's GRUB loads its datasource from raw GitHub `main/` at the repo root, so
a file put back there would run on any such install (homelab-docs Security Register S-14).

## Relation to the other repos / the live homelab

- **This repo** builds the OS and gets to "ansible-ready." It does **not** install any role software.
- **`ansible_config`** takes over. It runs from the workstation with `bin/ansible-driver` (no node has a
  checkout). The seed sets the hostname from its MAC table and `hostname.yml` keeps it. Then role playbooks
  install k3s / Slurm / Posit / etc. Since 2026-12-21 `ansible_config` supports 26.04 (`resolute`) only.
- **`homelab-k8s`** is the GitOps source for what eventually runs on the k3s nodes; unrelated to provisioning.
- Every fleet node was rebuilt from `2604/` between **2026-12-16 and 2026-12-19** (Ubuntu 26.04.1, kernel
  7.0.0-48; evidence in `2604/README.md`, "Test items").

## File inventory

| File | What it is |
|---|---|
| `2604/user-data` | The autoinstall (`#cloud-config` → `autoinstall:` v1). Embeds `ip_config.sh` |
| `2604/meta-data` | Empty (0 bytes), required by NoCloud |
| `2604/ip_config.sh` | First-boot network identity, the reviewable source of the embedded copy |
| `2604/check-embedded.sh` | Fails unless the embedded copy is byte-identical to `2604/ip_config.sh`. Run it after every edit |
| `2604/build-iso.sh` | Builds the ISO with the GRUB datasource pinned to one commit SHA |
| `2604/USB-STICK.md`, `2604/write-usb-windows.ps1` | Writing and inspecting install sticks from Windows |
| `2604/examples/` | Reference user-data, never fetched |

## The datasource is pinned, but it is still remote

`2604/build-iso.sh` patches the ISO's GRUB with
`ds=nocloud;s=https://raw.githubusercontent.com/samcofer/ubuntu-autoinstall/<sha>/2604/`, so subiquity fetches
`user-data` + `meta-data` **from that commit on raw GitHub at install time**. An ISO built from commit X installs
exactly X, and a later merge can't change it. There is no runtime `curl`: the first-boot script is embedded.

Consequences:
- A `2604/` change reaches an install only through a **new ISO** built from a SHA that contains it.
- Installs need internet, DNS and GitHub reachability at boot, or they fail.

## Secrets (existence only — never print values)

- **SHA-512 password hash** for `samcofer` in `2604/user-data`, committed to a PUBLIC repo and crackable
  offline. Owner-accepted (homelab-docs S-13).
- Two RSA **public** keys in `2604/user-data`: the identity user's and `samcofer@Sam-WorkLaptop` (the `ansible`
  NOPASSWD-sudo account). Public keys are non-secret but identify the operator. The private half of the ansible
  key is indexed in homelab-docs (estate index `ansible-ssh-key`).
- `ip_config.sh` contains no secrets.
- Posture by design: the hash in a public repo, `allow-pw: true`, NOPASSWD sudo. See README "Security notes".

## Conventions

- Plain GitHub markdown in this repo (no Obsidian wikilinks — the vault lives elsewhere).
- Don't print secret values. State that a secret exists and where it lives.
- This repo is public: don't add host or network identifiers beyond the MAC table `2604/` already carries
  without the owner's go.
- Every fact should trace to the code or verified live state.
