#!/usr/bin/env bash
set -Eeuo pipefail
PROJECT="${PROJECT:-/home/ubuntu/sabahos-build}"
ROOTFS="${ROOTFS:-$PROJECT/rootfs}"
OUTPUT="${OUTPUT:-$PROJECT/SabahOS-Pro.iso}"
MAX_ISO_BYTES="${MAX_ISO_BYTES:-2147483648}"
[[ $EUID -eq 0 ]] || { echo 'Run with sudo.' >&2; exit 1; }
[[ -s "$ROOTFS/etc/os-release" ]] || { echo 'Missing target rootfs.' >&2; exit 1; }
[[ ! -e "$OUTPUT" ]] || { echo "Refusing to overwrite existing output: $OUTPUT" >&2; exit 1; }
command -v mksquashfs >/dev/null || { echo 'Host tool missing: mksquashfs (squashfs-tools).' >&2; exit 1; }
for tool in grub-mkrescue xorriso; do
  [[ -x "$ROOTFS/usr/bin/$tool" || -x "$ROOTFS/usr/sbin/$tool" ]] || { echo "Target build tool missing: $tool; install packages-buildtools.txt first." >&2; exit 1; }
done
for p in "$ROOTFS/dev/pts" "$ROOTFS/dev" "$ROOTFS/proc" "$ROOTFS/sys"; do
  mountpoint -q "$p" && { echo "Rootfs still has a mounted pseudo-filesystem: $p" >&2; exit 1; }
done
mkdir -p "$ROOTFS/dev/pts" "$ROOTFS/proc" "$ROOTFS/sys"
unmount_target_pseudofs() {
  for p in "$ROOTFS/dev/pts" "$ROOTFS/dev" "$ROOTFS/proc" "$ROOTFS/sys"; do
    if mountpoint -q "$p"; then umount -lf "$p" || true; fi
  done
  return 0
}
cleanup_mounts() {
  status=$?
  trap - EXIT INT TERM
  set +e
  unmount_target_pseudofs
  exit "$status"
}
trap cleanup_mounts EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
mount --bind /dev "$ROOTFS/dev"
mount -t devpts devpts "$ROOTFS/dev/pts"
# Do not bind host /proc into an amd64 chroot under QEMU-user; target grep can SIGSEGV.
mount -t sysfs sysfs "$ROOTFS/sys"
chroot "$ROOTFS" /usr/sbin/update-initramfs -u -k all
unmount_target_pseudofs
mkdir -p "$ROOTFS/dev/pts" "$ROOTFS/proc" "$ROOTFS/sys" "$ROOTFS/run" "$ROOTFS/tmp"
chmod 1777 "$ROOTFS/tmp"

WORK="$ROOTFS/tmp/sabahos-iso"
ISO_TREE="$WORK/tree"
mkdir -p "$ISO_TREE/live" "$ISO_TREE/boot/grub/themes/sabahos"

KERNEL="$(find "$ROOTFS/boot" -maxdepth 1 -type f -name 'vmlinuz-*' -print | sort -V | tail -n 1)"
INITRD="$(find "$ROOTFS/boot" -maxdepth 1 -type f -name 'initrd.img-*' -print | sort -V | tail -n 1)"
[[ -s "$KERNEL" && -s "$INITRD" ]] || { echo 'No installed kernel or initramfs found.' >&2; exit 1; }
install -m 0644 "$KERNEL" "$ISO_TREE/live/vmlinuz"
install -m 0644 "$INITRD" "$ISO_TREE/live/initrd.img"
install -m 0644 "$PROJECT/assets/boot-splash.jpg" "$ISO_TREE/boot/grub/themes/sabahos/background.jpg"

cat > "$ISO_TREE/boot/grub/grub.cfg" <<'EOF'
set default=0
set timeout=8
insmod all_video
insmod gfxterm
insmod jpeg
insmod png
insmod part_gpt
insmod part_msdos
insmod iso9660
set gfxmode=auto
terminal_output gfxterm
set theme=/boot/grub/themes/sabahos/theme.txt

menuentry "SabahOS Pro Live - Start Desktop (persistence if configured)" {
    search --no-floppy --set=root --file /live/filesystem.squashfs
    linux /live/vmlinuz boot=live components quiet splash persistence username=sabah hostname=sabahos
    initrd /live/initrd.img
}

menuentry "SabahOS Pro Live - Safe Graphics" {
    search --no-floppy --set=root --file /live/filesystem.squashfs
    linux /live/vmlinuz boot=live components quiet splash nomodeset username=sabah hostname=sabahos
    initrd /live/initrd.img
}
EOF

cat > "$ISO_TREE/boot/grub/themes/sabahos/theme.txt" <<'EOF'
title-text: "SabahOS Pro"
title-color: "#e4c46c"
desktop-image: "background.jpg"
desktop-color: "#03060a"
terminal-font: "unicode"

+ boot_menu {
  left = 7%
  top = 68%
  width = 86%
  height = 27%
  item_font = "unicode"
  item_color = "#e8eef5"
  selected_item_color = "#f0cf75"
}
EOF

# The target's own amd64 GRUB utilities create the optical-hybrid boot image under QEMU binfmt.
# Remove build-only and stale data from the live filesystem. Keep copyright and license notices.
rm -f "$ROOTFS/usr/bin/qemu-x86_64-static"
find "$ROOTFS/tmp" -mindepth 1 -maxdepth 1 ! -name 'sabahos-iso' -exec rm -rf -- {} +
rm -rf "$ROOTFS/var/cache/apt/archives"/* "$ROOTFS/var/lib/apt/lists"/*
: > "$ROOTFS/etc/machine-id"
rm -f "$ROOTFS/var/lib/dbus/machine-id"
ln -sf /etc/machine-id "$ROOTFS/var/lib/dbus/machine-id"
SABAH_UID="$(chroot "$ROOTFS" /usr/bin/id -u sabah)"
SABAH_GID="$(chroot "$ROOTFS" /usr/bin/id -g sabah)"
chown -R "$SABAH_UID:$SABAH_GID" "$ROOTFS/home/sabah"

# The Live overlay is volatile. Stamp the fully prepared image so systemd does not
# repeat expensive ldconfig/hwdb/sysusers refreshes on every boot.
# Keep network initialization from holding the multi-user target open. The
# NetworkManager daemon still starts immediately and can bring links up later.
mkdir -p "$ROOTFS/etc/systemd/system/NetworkManager.service.d"
cat > "$ROOTFS/etc/systemd/system/NetworkManager.service.d/10-fast-desktop.conf" <<'EOF'
[Service]
Type=simple
TimeoutStartSec=45s
EOF
ln -sfn /dev/null "$ROOTFS/etc/systemd/system/NetworkManager-wait-online.service"
# Blueman's D-Bus service remains available on demand; do not start it at boot
# on systems that have no Bluetooth controller.
rm -f "$ROOTFS/etc/systemd/system/multi-user.target.wants/blueman-mechanism.service"
# UDisks is D-Bus/systemd activatable; defer hardware scans until a desktop
# component actually requests storage information instead of blocking boot.
rm -f "$ROOTFS/etc/systemd/system/graphical.target.wants/udisks2.service"
# Do not let Plymouth's unbounded wait hold startup indefinitely on live media.
mkdir -p "$ROOTFS/etc/systemd/system/plymouth-quit-wait.service.d"
cat > "$ROOTFS/etc/systemd/system/plymouth-quit-wait.service.d/10-live-timeout.conf" <<'EOF'
[Service]
TimeoutStartSec=15s
EOF
# LightDM's wrapper sources Xsession.d scripts without the helper they expect.
python3 - "$ROOTFS/usr/sbin/lightdm-session" <<'PY'
from pathlib import Path
import sys
p = Path(sys.argv[1])
s = p.read_text()
anchor = 'OPTIONFILE=/etc/X11/Xsession.options\n'
if 'has_option() {' not in s:
    addition = '''OPTIONFILE=/etc/X11/Xsession.options
OPTIONS="$(
  if [ -r "$OPTIONFILE" ]; then cat "$OPTIONFILE"; fi
  if [ -d /etc/X11/Xsession.options.d ]; then
    run-parts --list --regex '\\.conf$' /etc/X11/Xsession.options.d | xargs -d '\\n' cat
  fi
)"
has_option() {
    [ "$(printf '%s\\n' "$OPTIONS" | grep -Eo "^(no-)?$1\\>" | tail -n 1)" = "$1" ]
}
'''
    if anchor not in s:
        raise SystemExit('Expected LightDM session insertion point not found')
    s = s.replace(anchor, addition, 1)
    p.write_text(s)
PY
touch "$ROOTFS/usr"
chroot "$ROOTFS" /usr/lib/systemd/systemd-update-done

# Keep proc/sys/dev/run/tmp and caches outside the compressed live filesystem.
rm -f "$ISO_TREE/live/filesystem.squashfs" "$ROOTFS/tmp/sabahos-iso/SabahOS-Pro.iso"
mksquashfs "$ROOTFS" "$ISO_TREE/live/filesystem.squashfs" \
  -noappend -comp xz -b 1M -Xdict-size 1M -processors 2 \
  -e tmp/sabahos-iso var/cache/apt/archives var/lib/apt/lists

mount --bind /dev "$ROOTFS/dev"
mount -t devpts devpts "$ROOTFS/dev/pts"
mount -t sysfs sysfs "$ROOTFS/sys"
chroot "$ROOTFS" /usr/bin/grub-mkrescue -o /tmp/sabahos-iso/SabahOS-Pro.iso /tmp/sabahos-iso/tree
unmount_target_pseudofs
ISO_TMP="$ROOTFS/tmp/sabahos-iso/SabahOS-Pro.iso"
ISO_BYTES="$(stat -c '%s' "$ISO_TMP")"
(( ISO_BYTES <= MAX_ISO_BYTES )) || { rm -f "$OUTPUT"; echo "ISO exceeds maximum: $MAX_ISO_BYTES bytes." >&2; exit 2; }
cp -f "$ISO_TMP" "$OUTPUT"
ISO_SHA256="$(sha256sum "$OUTPUT" | awk '{print $1}')"
printf 'ISO=%s\nBYTES=%s\nSHA256=%s\n' "$OUTPUT" "$ISO_BYTES" "$ISO_SHA256"

cat > "$PROJECT/BUILD-INFO.txt" <<EOF
SabahOS Pro build record
Date UTC: $(date -u '+%Y-%m-%d %H:%M:%S')
Base: Ubuntu 24.04.5 LTS Noble, amd64 Ubuntu Base
Output: $OUTPUT
Bytes: $ISO_BYTES
SHA256: $ISO_SHA256
Live USB persistence: live-boot persistence parameter; create ext4 partition labelled persistence with / union in persistence.conf
Note: QEMU tests cannot validate every physical Wi-Fi/Bluetooth/PS/2/USB device or prove sub-500 MiB idle RAM on every PC.
EOF
