#!/usr/bin/env bash
set -Eeuo pipefail
PROJECT="${PROJECT:-/home/ubuntu/sabahos-build}"
ROOTFS="${ROOTFS:-$PROJECT/rootfs}"
if [[ $EUID -ne 0 ]]; then exec sudo -E env PROJECT="$PROJECT" ROOTFS="$ROOTFS" "$0" "$@"; fi

for tool in qemu-system-x86_64 qemu-img qemu-x86_64-static mksquashfs xorriso grub-mkrescue; do
  if ! command -v "$tool" >/dev/null; then
    "$PROJECT/prepare-host-tools.sh"
    break
  fi
done
if [[ ! -d "$ROOTFS" ]]; then "$PROJECT/prepare-rootfs.sh"; fi
ROOTFS="$ROOTFS" PACKAGES_FILE="$PROJECT/packages-stage1.txt" "$PROJECT/install-stage1.sh"
ROOTFS="$ROOTFS" PACKAGES_FILE="$PROJECT/packages-buildtools.txt" "$PROJECT/install-stage1.sh"
ROOTFS="$ROOTFS" "$PROJECT/install-vscodium.sh"
ROOTFS="$ROOTFS" ASSETS="$PROJECT/assets" "$PROJECT/apply-customizations.sh"
PROJECT="$PROJECT" ROOTFS="$ROOTFS" "$PROJECT/build-iso.sh"
