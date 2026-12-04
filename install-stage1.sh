#!/usr/bin/env bash
set -Eeuo pipefail
ROOTFS="${ROOTFS:-/home/ubuntu/sabahos-build/rootfs}"
PACKAGES_FILE="${PACKAGES_FILE:-/home/ubuntu/sabahos-build/packages-stage1.txt}"
[[ $EUID -eq 0 ]] || { echo 'Run with sudo.' >&2; exit 1; }
[[ -x "$ROOTFS/usr/bin/apt-get" && -s "$PACKAGES_FILE" ]] || { echo 'Missing rootfs or package list.' >&2; exit 1; }

POLICY="$ROOTFS/usr/sbin/policy-rc.d"
POLICY_BACKUP="$POLICY.sabahos-save"
RESOLV="$ROOTFS/etc/resolv.conf"
[[ ! -e "$POLICY_BACKUP" && ! -L "$POLICY_BACKUP" ]] || { echo "Stale backup exists: $POLICY_BACKUP" >&2; exit 1; }
mkdir -p "$ROOTFS/dev/pts" "$ROOTFS/proc" "$ROOTFS/sys"
TMPDIR_SAVE="$(mktemp -d)"
RESOLV_EXISTED=0
POLICY_SAVED=0
POLICY_INSTALLED=0
if [[ -e "$RESOLV" || -L "$RESOLV" ]]; then
  cp -a "$RESOLV" "$TMPDIR_SAVE/resolv.conf"
  RESOLV_EXISTED=1
fi
cleanup() {
  status=$?
  trap - EXIT INT TERM
  set +e
  if (( POLICY_INSTALLED )); then rm -f "$POLICY"; fi
  if (( POLICY_SAVED )); then mv -f "$POLICY_BACKUP" "$POLICY"; fi
  for p in "$ROOTFS/dev/pts" "$ROOTFS/dev" "$ROOTFS/proc" "$ROOTFS/sys"; do
    mountpoint -q "$p" && umount -lf "$p"
  done
  rm -f "$RESOLV"
  if (( RESOLV_EXISTED )); then cp -a "$TMPDIR_SAVE/resolv.conf" "$RESOLV"; fi
  rm -rf "$TMPDIR_SAVE"
  exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

# Preserve and restore the exact original file or symlink, rather than assuming systemd-resolved.
rm -f "$RESOLV"
cp -L /etc/resolv.conf "$RESOLV"
if [[ -e "$POLICY" || -L "$POLICY" ]]; then mv "$POLICY" "$POLICY_BACKUP"; POLICY_SAVED=1; fi
printf '#!/bin/sh\nexit 101\n' > "$POLICY"
chmod 0755 "$POLICY"
POLICY_INSTALLED=1
mount --bind /dev "$ROOTFS/dev"
mount -t devpts devpts "$ROOTFS/dev/pts"
# Do not bind host /proc into an amd64 chroot under QEMU-user; target grep can SIGSEGV.
mount -t sysfs sysfs "$ROOTFS/sys"
mapfile -t PACKAGES < <(grep -Ev '^\s*(#|$)' "$PACKAGES_FILE")
chroot "$ROOTFS" /usr/bin/env DEBIAN_FRONTEND=noninteractive apt-get -o Acquire::Retries=3 update
chroot "$ROOTFS" /usr/bin/env DEBIAN_FRONTEND=noninteractive apt-get -o Dpkg::Use-Pty=0 -o Acquire::Retries=3 install -y --no-install-recommends "${PACKAGES[@]}"
echo 'Stage 1 package installation completed.'
