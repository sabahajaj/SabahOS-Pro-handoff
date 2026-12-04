#!/usr/bin/env bash
set -Eeuo pipefail
PROJECT="${PROJECT:-/home/ubuntu/sabahos-build}"
ROOTFS="${ROOTFS:-$PROJECT/rootfs}"
BASE_ARCHIVE="${BASE_ARCHIVE:-$PROJECT/downloads/ubuntu-base-24.04.5-base-amd64.tar.gz}"
MOZILLA_KEY="${MOZILLA_KEY:-$PROJECT/assets/mozilla-archive-keyring.gpg}"
EXPECTED_SHA256="e77b6f10c2590cef872b33ee9f635a0e3fd1f57fb074c0e52b5c7f56147a0c86"
EXPECTED_MOZILLA_FPR="35BAA0B33E9EB396F59CA838C0BA5CE6DC6315A3"
[[ $EUID -eq 0 ]] || { echo 'Run with sudo.' >&2; exit 1; }
[[ -s "$BASE_ARCHIVE" && -s "$MOZILLA_KEY" ]] || { echo 'Missing Ubuntu Base archive or Mozilla key asset.' >&2; exit 1; }
[[ ! -e "$ROOTFS" ]] || { echo "Refusing to overwrite existing rootfs: $ROOTFS" >&2; exit 1; }
ACTUAL_SHA256="$(sha256sum "$BASE_ARCHIVE" | awk '{print $1}')"
[[ "$ACTUAL_SHA256" == "$EXPECTED_SHA256" ]] || { echo 'Ubuntu Base SHA-256 mismatch.' >&2; exit 1; }
ACTUAL_MOZILLA_FPR="$(gpg --batch --show-keys --with-colons "$MOZILLA_KEY" 2>/dev/null | awk -F: '$1=="fpr"{print $10; exit}')"
[[ "$ACTUAL_MOZILLA_FPR" == "$EXPECTED_MOZILLA_FPR" ]] || { echo 'Mozilla key fingerprint mismatch.' >&2; exit 1; }
mkdir -p "$(dirname "$ROOTFS")"
mkdir "$ROOTFS"
tar -xzf "$BASE_ARCHIVE" -C "$ROOTFS"
[[ -s "$ROOTFS/usr/share/keyrings/ubuntu-archive-keyring.gpg" ]] || { echo 'Ubuntu archive keyring missing from base.' >&2; exit 1; }
install -m 0755 "$(command -v qemu-x86_64-static)" "$ROOTFS/usr/bin/qemu-x86_64-static"
install -D -m 0644 "$MOZILLA_KEY" "$ROOTFS/usr/share/keyrings/mozilla-archive-keyring.gpg"
cat > "$ROOTFS/etc/apt/sources.list" <<'SRC'
deb [signed-by=/usr/share/keyrings/ubuntu-archive-keyring.gpg] http://archive.ubuntu.com/ubuntu noble main restricted universe multiverse
deb [signed-by=/usr/share/keyrings/ubuntu-archive-keyring.gpg] http://archive.ubuntu.com/ubuntu noble-updates main restricted universe multiverse
deb [signed-by=/usr/share/keyrings/ubuntu-archive-keyring.gpg] http://security.ubuntu.com/ubuntu noble-security main restricted universe multiverse
SRC
cat > "$ROOTFS/etc/apt/sources.list.d/mozilla.sources" <<'SRC'
Types: deb
URIs: https://packages.mozilla.org/apt
Suites: mozilla
Components: main
Architectures: amd64
Signed-By: /usr/share/keyrings/mozilla-archive-keyring.gpg
SRC

RESOLV="$ROOTFS/etc/resolv.conf"
mkdir -p "$ROOTFS/dev/pts" "$ROOTFS/proc" "$ROOTFS/sys"
TMPDIR_SAVE="$(mktemp -d)"
RESOLV_EXISTED=0
if [[ -e "$RESOLV" || -L "$RESOLV" ]]; then
  cp -a "$RESOLV" "$TMPDIR_SAVE/resolv.conf"
  RESOLV_EXISTED=1
fi
cleanup() {
  status=$?
  trap - EXIT INT TERM
  set +e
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
mount --bind /dev "$ROOTFS/dev"
mount -t devpts devpts "$ROOTFS/dev/pts"
# Do not bind host /proc into an amd64 chroot under QEMU-user; target grep can SIGSEGV.
mount -t sysfs sysfs "$ROOTFS/sys"
chroot "$ROOTFS" /usr/bin/env DEBIAN_FRONTEND=noninteractive apt-get -o Dpkg::Use-Pty=0 -o Acquire::Retries=3 update
echo 'Ubuntu Base rootfs prepared; apt signatures verified and package indexes updated.'
