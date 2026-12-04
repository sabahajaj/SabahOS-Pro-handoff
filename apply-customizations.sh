#!/usr/bin/env bash
set -Eeuo pipefail
ROOTFS="${ROOTFS:-/home/ubuntu/sabahos-build/rootfs}"
ASSETS="${ASSETS:-/home/ubuntu/sabahos-build/assets}"
[[ $EUID -eq 0 ]] || { echo 'Run with sudo.' >&2; exit 1; }
[[ -x "$ROOTFS/usr/bin/apt-get" ]] || { echo "Invalid rootfs: $ROOTFS" >&2; exit 1; }

for p in "$ROOTFS/dev/pts" "$ROOTFS/dev" "$ROOTFS/proc" "$ROOTFS/sys"; do
  mountpoint -q "$p" && { echo "Rootfs already has a mounted pseudo-filesystem: $p" >&2; exit 1; }
done
mkdir -p "$ROOTFS/dev/pts" "$ROOTFS/proc" "$ROOTFS/sys"
cleanup_mounts() {
  status=$?
  trap - EXIT INT TERM
  set +e
  for p in "$ROOTFS/dev/pts" "$ROOTFS/dev" "$ROOTFS/proc" "$ROOTFS/sys"; do
    mountpoint -q "$p" && umount -lf "$p"
  done
  exit "$status"
}
trap cleanup_mounts EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
mount --bind /dev "$ROOTFS/dev"
mount -t devpts devpts "$ROOTFS/dev/pts"
# Do not bind host /proc into an amd64 chroot under QEMU-user; target grep can SIGSEGV.
mount -t sysfs sysfs "$ROOTFS/sys"

# The live account is intentionally convenient for a removable live system.
for group in sudo audio video plugdev netdev bluetooth; do
  chroot "$ROOTFS" /usr/sbin/groupadd -f "$group"
done
if ! chroot "$ROOTFS" /usr/bin/id -u sabah >/dev/null 2>&1; then
  chroot "$ROOTFS" /usr/sbin/useradd --create-home --shell /bin/bash --groups sudo,audio,video,plugdev,netdev sabah
fi
SABAH_UID="$(chroot "$ROOTFS" /usr/bin/id -u sabah)"
SABAH_GID="$(chroot "$ROOTFS" /usr/bin/id -g sabah)"
for group in audio video plugdev netdev bluetooth; do
  chroot "$ROOTFS" /usr/sbin/getent group "$group" >/dev/null 2>&1 && chroot "$ROOTFS" /usr/sbin/usermod -aG "$group" sabah || true
done
chroot "$ROOTFS" /usr/bin/passwd --lock sabah || true
mkdir -p "$ROOTFS/etc/sudoers.d"
printf 'sabah ALL=(ALL:ALL) NOPASSWD: ALL\n' > "$ROOTFS/etc/sudoers.d/90-sabah-live"
chmod 0440 "$ROOTFS/etc/sudoers.d/90-sabah-live"

mkdir -p "$ROOTFS/etc/lightdm/lightdm.conf.d" "$ROOTFS/etc/modules-load.d" "$ROOTFS/etc/xdg/lxqt" \
  "$ROOTFS/home/sabah/.config/lxqt" "$ROOTFS/home/sabah/.config/pcmanfm-qt/lxqt" \
  "$ROOTFS/home/sabah/.config/openbox" "$ROOTFS/home/sabah/Desktop" "$ROOTFS/usr/share/backgrounds" \
  "$ROOTFS/usr/share/doc/sabahos" "$ROOTFS/usr/share/themes/SabahLight/openbox-3"

cat > "$ROOTFS/etc/lightdm/lightdm.conf.d/50-sabahos-live.conf" <<'EOF'
[Seat:*]
autologin-user=sabah
autologin-user-timeout=0
autologin-session=lxqt
user-session=lxqt
EOF
cat > "$ROOTFS/etc/modules-load.d/sabahos-input.conf" <<'EOF'
i8042
atkbd
EOF
cat > "$ROOTFS/etc/default/keyboard" <<'EOF'
XKBMODEL="pc105"
XKBLAYOUT="us,ara"
XKBVARIANT=""
XKBOPTIONS="grp:alt_shift_toggle"
BACKSPACE="guess"
EOF
cat > "$ROOTFS/etc/hostname" <<'EOF'
sabahos
EOF
OS_RELEASE="$ROOTFS/usr/lib/os-release"
if [[ -f "$OS_RELEASE" ]]; then
  sed -i 's/^NAME=.*/NAME="SabahOS Pro"/; s/^PRETTY_NAME=.*/PRETTY_NAME="SabahOS Pro 24.04.5 LTS (Noble)"/' "$OS_RELEASE"
fi
cat > "$ROOTFS/etc/issue" <<'EOF'
SabahOS Pro 24.04.5 LTS \n \l
EOF
cat > "$ROOTFS/etc/hosts" <<'EOF'
127.0.0.1 localhost
127.0.1.1 sabahos
::1 localhost ip6-localhost ip6-loopback
EOF

# Light, blue desktop palette inspired by the supplied Windows 11 reference.
cat > "$ROOTFS/usr/share/backgrounds/sabahos-pro.svg" <<'EOF'
<svg xmlns="http://www.w3.org/2000/svg" width="1920" height="1080" viewBox="0 0 1920 1080">
<defs><linearGradient id="bg" x1="0" y1="0" x2="1" y2="1"><stop stop-color="#dceaf5"/><stop offset=".55" stop-color="#a9c9df"/><stop offset="1" stop-color="#688eae"/></linearGradient><radialGradient id="orb"><stop stop-color="#ffffff" stop-opacity=".78"/><stop offset="1" stop-color="#ffffff" stop-opacity="0"/></radialGradient></defs>
<rect width="1920" height="1080" fill="url(#bg)"/><circle cx="1420" cy="300" r="590" fill="url(#orb)"/><path d="M0 790 Q500 640 960 800 T1920 730 V1080 H0Z" fill="#f2f7fb" opacity=".26"/><path d="M0 920 Q480 780 1000 940 T1920 850 V1080 H0Z" fill="#244b70" opacity=".16"/>
</svg>
EOF

cat > "$ROOTFS/usr/share/themes/SabahLight/openbox-3/themerc" <<'EOF'
border.width: 1
window.active.title.bg: flat solid
window.active.title.bg.color: #e6f0f8
window.active.title.bg.border.color: #9bb8cf
window.active.label.text.color: #152a3d
window.active.label.text.font: sans bold 10
window.inactive.title.bg: flat solid
window.inactive.title.bg.color: #f3f6f8
window.inactive.title.bg.border.color: #c6d3dc
window.inactive.label.text.color: #526477
window.inactive.label.text.font: sans 10
menu.title.bg: flat solid
menu.title.bg.color: #d9e8f4
menu.title.text.color: #152a3d
menu.items.bg: flat solid
menu.items.bg.color: #f8fbfd
menu.items.text.color: #152a3d
menu.items.active.bg: flat solid
menu.items.active.bg.color: #c4def2
menu.items.active.text.color: #12283a
EOF

# Keep package defaults for the full LXQt panel and Openbox key bindings, then set a theme.
if [[ -f "$ROOTFS/etc/xdg/openbox/rc.xml" ]]; then
  cp -f "$ROOTFS/etc/xdg/openbox/rc.xml" "$ROOTFS/home/sabah/.config/openbox/rc.xml"
  sed -i '/<theme>/,/<\/theme>/ s#<name>[^<]*</name>#<name>SabahLight</name>#' "$ROOTFS/home/sabah/.config/openbox/rc.xml" || true
fi
cat > "$ROOTFS/home/sabah/.config/pcmanfm-qt/lxqt/desktop.conf" <<'EOF'
[Desktop]
Wallpaper=/usr/share/backgrounds/sabahos-pro.svg
WallpaperMode=fit
BgColor=#dceaf5
ShowHidden=false
EOF

# Frequently used graphical launchers; no office suite, voice assistant, or security-scanning tools.
make_desktop() {
  local name="$1" app="$2" icon="$3" comment="$4"
  cat > "$ROOTFS/home/sabah/Desktop/$name.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=$name
Comment=$comment
Exec=$app
Icon=$icon
Terminal=false
Categories=System;
EOF
  chmod 0755 "$ROOTFS/home/sabah/Desktop/$name.desktop"
}
make_desktop 'SabahOS Settings' 'lxqt-config' 'preferences-desktop' 'Desktop, display, keyboard, mouse and session settings'
make_desktop 'Files' 'pcmanfm-qt' 'system-file-manager' 'Manage files and removable drives'
make_desktop 'Web Browser' 'firefox-esr' 'firefox' 'Browse the web with Firefox ESR'
make_desktop 'VSCodium' 'codium' 'codium' 'Edit code with VSCodium'
make_desktop 'Software Manager' 'synaptic' 'synaptic' 'Install and update applications'
make_desktop 'Terminal' 'qterminal' 'utilities-terminal' 'Open a terminal'
make_desktop 'PDF Viewer' 'qpdfview' 'application-pdf' 'Read PDF files'
cat > "$ROOTFS/home/sabah/Desktop/Trash.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=Trash
Comment=Restore or permanently remove deleted files
Exec=pcmanfm-qt trash:///
Icon=user-trash
Terminal=false
Categories=System;FileTools;
EOF
chmod 0755 "$ROOTFS/home/sabah/Desktop/Trash.desktop"

touch "$ROOTFS/etc/locale.gen"
grep -qxF 'en_US.UTF-8 UTF-8' "$ROOTFS/etc/locale.gen" || printf '%s\n' 'en_US.UTF-8 UTF-8' >> "$ROOTFS/etc/locale.gen"
grep -qxF 'ar_SA.UTF-8 UTF-8' "$ROOTFS/etc/locale.gen" || printf '%s\n' 'ar_SA.UTF-8 UTF-8' >> "$ROOTFS/etc/locale.gen"
chroot "$ROOTFS" /usr/sbin/locale-gen en_US.UTF-8 ar_SA.UTF-8
chroot "$ROOTFS" /usr/sbin/update-locale LANG=ar_SA.UTF-8 LANGUAGE=ar_SA:ar:en_US:en LC_MESSAGES=ar_SA.UTF-8 || true
systemctl --root="$ROOTFS" enable lightdm.service NetworkManager.service bluetooth.service ufw.service unattended-upgrades.service 2>/dev/null || true
cat > "$ROOTFS/usr/share/doc/sabahos/README-LIVE-PERSISTENCE.txt" <<'EOF'
SabahOS Pro Live USB

Create a second writable ext4 partition on the USB drive, label it exactly: persistence
At the root of that partition create persistence.conf containing:
/ union
Boot the GRUB entry that includes the persistence option. Back up your USB before
partition changes. Hardware support depends on firmware and the actual device.

The live account is sabah and automatically signs in. It is a disposable live-session
account and has passwordless sudo for configuration in this live image. Do not use this
account as a secure multi-user installation without setting a password and reviewing sudo.

Third-party components retain their original licenses and notices. This build is not a
claim of complete hardware compatibility or verified operation on every PC.
EOF
cat > "$ROOTFS/usr/share/doc/sabahos/BUILD-NOTES.txt" <<'EOF'
SabahOS Pro is based on Ubuntu 24.04.5 LTS (Noble), amd64 Ubuntu Base.
LXQt, Openbox, Firefox ESR, and other third-party components remain under their own
licenses and trademarks. Preserve all upstream copyright and license notices.
EOF
chown -R "$SABAH_UID:$SABAH_GID" "$ROOTFS/home/sabah"
chmod +x "$ROOTFS/home/sabah/Desktop"/*.desktop

# Play a short desktop-login event if an audio device is available; this is not speech or voice control.
mkdir -p "$ROOTFS/home/sabah/.config/autostart"
cat > "$ROOTFS/home/sabah/.config/autostart/sabahos-login-sound.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=SabahOS Login Sound
Comment=Play the desktop login event sound
Exec=canberra-gtk-play --id=desktop-login --description=SabahOS-login
Terminal=false
X-GNOME-Autostart-enabled=true
EOF
chown -R "$SABAH_UID:$SABAH_GID" "$ROOTFS/home/sabah/.config"
