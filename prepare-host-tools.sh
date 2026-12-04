#!/usr/bin/env bash
set -Eeuo pipefail
PROJECT="${PROJECT:-/home/ubuntu/sabahos-build}"
[[ $EUID -eq 0 ]] || { echo 'Run with sudo.' >&2; exit 1; }
LIST="$PROJECT/packages-host-buildtools.txt"
[[ -s "$LIST" ]] || { echo "Missing package list: $LIST" >&2; exit 1; }
mapfile -t PACKAGES < <(grep -Ev '^\s*(#|$)' "$LIST")
apt-get update
DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends "${PACKAGES[@]}"
for tool in qemu-system-x86_64 qemu-img mksquashfs xorriso grub-mkrescue; do
  command -v "$tool" >/dev/null || { echo "Required host tool missing after install: $tool" >&2; exit 1; }
done
echo 'Host build and QEMU tools are ready.'
