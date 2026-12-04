#!/usr/bin/env bash
set -Eeuo pipefail
ROOTFS="${ROOTFS:-/home/ubuntu/sabahos-build/rootfs}"
ASSET="${ASSET:-/home/ubuntu/sabahos-build/assets/vscodium-archive-keyring.gpg}"
[[ $EUID -eq 0 ]] || { echo 'Run with sudo.' >&2; exit 1; }
[[ -x "$ROOTFS/usr/bin/apt-get" && -s "$ASSET" ]] || { echo 'Missing rootfs or VSCodium repository key.' >&2; exit 1; }

POLICY="$ROOTFS/usr/sbin/policy-rc.d"
POLICY_BACKUP="$POLICY.sabahos-save"
RESOLV="$ROOTFS/etc/resolv.conf"
[[ ! -e "$POLICY_BACKUP" && ! -L "$POLICY_BACKUP" ]] || { echo "Stale backup exists: $POLICY_BACKUP" >&2; exit 1; }
install -D -m 0644 "$ASSET" "$ROOTFS/usr/share/keyrings/vscodium-archive-keyring.gpg"
cat > "$ROOTFS/etc/apt/sources.list.d/vscodium.sources" <<'SRC'
Types: deb
URIs: https://download.vscodium.com/debs
Suites: vscodium
Components: main
Architectures: amd64
Signed-By: /usr/share/keyrings/vscodium-archive-keyring.gpg
SRC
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
chroot "$ROOTFS" /usr/bin/env DEBIAN_FRONTEND=noninteractive apt-get -o Dpkg::Use-Pty=0 -o Acquire::Retries=3 update
chroot "$ROOTFS" /usr/bin/env DEBIAN_FRONTEND=noninteractive apt-get -o Dpkg::Use-Pty=0 install -y --no-install-recommends codium
echo 'VSCodium installation completed.'
