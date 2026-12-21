# ubuntu-autoinstall

Remaster the stock **Ubuntu 26.04.1 Live Server** ISO into an **unattended NoCloud autoinstall** ISO that
produces a bare-metal host which is **Ansible-ready on first boot**: a fixed LAN identity from a MAC table, an
`ansible` sudo service account with an authorized SSH key, and the distro's `/usr/bin/python3` for Ansible to
drive. The `ansible_config` repo takes over from there.

The autoinstall pattern is a personalized fork of Jim Angel's blog post and YouTube walkthrough:

- Video reference: https://www.youtube.com/watch?v=DtXZ6BMaKbA&t=18s
- Article reference: https://www.jimangel.io/posts/automate-ubuntu-22-04-lts-bare-metal/#solution-deep-dive

## The seed lives in `2604/`

Everything you need is in [`2604/README.md`](2604/README.md): the files, the build (`2604/build-iso.sh`), the
install flow from a USB stick, the MAC table and the validation record. Every fleet node was installed from it
between 2026-12-16 and 2026-12-19.

| Path | What it is |
|---|---|
| `2604/` | The Ubuntu 26.04 seed: `user-data` (embeds `ip_config.sh`), `meta-data`, `ip_config.sh`, `check-embedded.sh`, `build-iso.sh`, `USB-STICK.md`, `write-usb-windows.ps1`, `examples/` |
| `CLAUDE.md` | Agent orientation |

## The 22.04 seed is retired (2026-12-21)

The repo root used to hold the **Ubuntu 22.04** seed (`grub.cfg`, `user-data`, `meta-data`, `ip_config.sh`,
`python.sh`) and a stale ESXi variant (`esxi/`). Its GRUB loaded the NoCloud datasource from raw GitHub
**`main`**, and its first boot `curl | bash`ed `ip_config.sh` and `python.sh` from `main` too, with no pin or
checksum. A merge to `main` changed every future 22.04 install, even from ISOs already burned.

No host runs 22.04 any more, so the owner retired that seed on 2026-12-21 and removed it from `main`. The last
version is kept, unchanged, on the branch
[`archive/2204-seed`](https://github.com/samcofer/ubuntu-autoinstall/tree/archive/2204-seed) (commit `9dbee2b`).

**Don't boot old 22.04 install media.** A 22.04 ISO or stick still points its GRUB at `main/`, where the seed no
longer exists. Destroy any you still have. To rebuild a 22.04 host, check out the archive branch deliberately and
pin it the way `2604/build-iso.sh` pins its seed.

## Security notes

This repo is **public**.

1. **Datasource pinning (supply chain).** `2604/build-iso.sh` pins the GRUB datasource to one 40-hex commit SHA,
   and the first-boot script is embedded in `user-data`, so an ISO built from commit X installs exactly X. There
   is no runtime `curl | bash`. A merge to `main` can't change an ISO that's already built.
2. **A hashed password is committed.** `2604/user-data` holds a SHA-512 (`$6$…`) crypt hash for `samcofer`. It is
   crackable offline. The owner accepted this.
3. **Password SSH stays on.** `ssh.allow-pw: true` with `install-server: true`.
4. **NOPASSWD sudo for one key.** The `ansible` account has `ALL=(ALL) NOPASSWD:ALL` and authorizes the
   `samcofer@Sam-WorkLaptop` key. Whoever holds the private half has passwordless root on every host installed
   from this seed.
