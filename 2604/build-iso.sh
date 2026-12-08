#!/bin/bash
# Build the 26.04 autoinstall ISO, pinned to ONE commit of this repo (S-14).
#
#   2604/build-iso.sh <40-hex-commit-sha> <ubuntu-26.04.1-live-server-amd64.iso> <out.iso>
#
# The commit must contain the 2604/ seed you want and must already be on GitHub (the installer
# fetches 2604/user-data + 2604/meta-data from raw.githubusercontent.com/<sha>/2604/ at install
# time). Only /boot/grub/grub.cfg is changed; `-boot_image any replay` keeps Canonical's BIOS and
# EFI boot setup as-is. UNTESTED until first run (no xorriso on the workstation, 2026-12-08).
set -euo pipefail

ISO_NAME=ubuntu-26.04.1-live-server-amd64.iso
ISO_SHA256=cc8a95cde20f6ced61a322420de00f10cc3c90ced545daa46cb9c1a117f1d927  # releases.ubuntu.com SHA256SUMS, 2026-12-08
RAW=https://raw.githubusercontent.com/samcofer/ubuntu-autoinstall
TIMEOUT=5

die() { echo "build-iso: $*" >&2; exit 1; }
[ $# -eq 3 ] || die "usage: $0 <40-hex-commit-sha> <$ISO_NAME> <out.iso>"
REF=$1 ISO=$2 OUT=$3

[[ $REF =~ ^[0-9a-f]{40}$ ]] || die "ref must be a full 40-hex commit SHA, not a branch/tag/short SHA (got '$REF')"
command -v xorriso >/dev/null || die "xorriso not found (apt install xorriso, or run this in a throwaway pod)"
[ -f "$ISO" ] || die "ISO not found: $ISO"
[ ! -e "$OUT" ] || die "refusing to overwrite $OUT"

echo "verifying $ISO sha256 ..."
have=$(sha256sum "$ISO" | cut -d' ' -f1)
[ "$have" = "$ISO_SHA256" ] || die "sha256 mismatch: got $have, want $ISO_SHA256 ($ISO_NAME)"

SEED="$RAW/$REF/2604/"
if [ "${SKIP_REMOTE_CHECK:-0}" != 1 ]; then
  for f in user-data meta-data; do
    code=$(curl -s -o /dev/null -w '%{http_code}' "$SEED$f") || code=000
    [ "$code" = 200 ] || die "$SEED$f returned HTTP $code; push the commit first (or SKIP_REMOTE_CHECK=1)"
  done
fi

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
xorriso -osirrox on -indev "$ISO" -extract /boot/grub/grub.cfg "$work/grub.cfg.orig" 2>"$work/x.log" \
  || { cat "$work/x.log" >&2; die "could not extract /boot/grub/grub.cfg"; }
chmod u+w "$work/grub.cfg.orig"
if grep -qE 'autoinstall|ds=nocloud' "$work/grub.cfg.orig"; then
  die "the ISO's grub.cfg already has autoinstall/ds=nocloud; use the stock $ISO_NAME"
fi

# GRUB needs the ';' escaped. ENVIRON (not awk -v) so awk doesn't eat the backslash.
export DS="autoinstall ds=nocloud\;s=$SEED" TIMEOUT
awk '
  BEGIN { ds = ENVIRON["DS"]; patched = 0; t = 0 }
  !patched && /^[[:space:]]*linux[[:space:]]+\/casper\/vmlinuz([[:space:]]|$)/ {
    n = index($0, " ---")
    if (n == 0) { print "first vmlinuz line has no \" ---\"" > "/dev/stderr"; exit 4 }
    $0 = substr($0, 1, n - 1) " " ds substr($0, n); patched = 1
  }
  !t && /^[[:space:]]*set[[:space:]]+timeout=/ { $0 = "set timeout=" ENVIRON["TIMEOUT"]; t = 1 }
  { print }
  END { if (!patched) exit 5; if (!t) exit 6 }
' "$work/grub.cfg.orig" > "$work/grub.cfg" || die "grub.cfg patch failed (awk exit $?)"
# Count occurrences, not lines; "autoinstall" only as a kernel arg (the seed URL contains ubuntu-autoinstall).
[ "$(grep -oF -- "$DS" "$work/grub.cfg" | wc -l)" -eq 1 ] || die "datasource not present exactly once after patch"
[ "$(grep -oE '(^|[[:space:]])autoinstall([[:space:]]|$)' "$work/grub.cfg" | wc -l)" -eq 1 ] \
  || die "'autoinstall' kernel arg not present exactly once after patch"
echo "--- grub.cfg diff ---"; diff -u "$work/grub.cfg.orig" "$work/grub.cfg" || true

xorriso -indev "$ISO" -outdev "$OUT" -map "$work/grub.cfg" /boot/grub/grub.cfg -boot_image any replay
echo "built $OUT"
echo "seed: $SEED"
sha256sum "$OUT"
