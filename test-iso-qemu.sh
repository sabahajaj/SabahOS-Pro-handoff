#!/usr/bin/env bash
set -Eeuo pipefail
PROJECT="${PROJECT:-/home/ubuntu/sabahos-build}"
ISO="${ISO:-$PROJECT/SabahOS-Pro.iso}"
MODE="${1:-bios}"
WAIT_SECS="${WAIT_SECS:-240}"
OUTDIR="${OUTDIR:-$PROJECT/test-results}"
QEMU="${QEMU:-qemu-system-x86_64}"
[[ -s "$ISO" ]] || { echo "Missing ISO: $ISO" >&2; exit 1; }
command -v "$QEMU" >/dev/null || { echo "Missing QEMU executable: $QEMU" >&2; exit 1; }
[[ "$MODE" == bios || "$MODE" == uefi ]] || { echo 'Usage: test-iso-qemu.sh bios|uefi' >&2; exit 2; }
mkdir -p "$OUTDIR"
RUN_DIR="$(mktemp -d "$OUTDIR/qemu-${MODE}.XXXXXX")"
MON="$RUN_DIR/monitor.sock"
SERIAL="$RUN_DIR/serial.log"
SCREEN="$RUN_DIR/screen.ppm"
VNC_DISPLAY=""
for candidate in {2..99}; do
  port=$((5900 + candidate))
  if ! ss -H -ltn "sport = :$port" 2>/dev/null | grep -q .; then VNC_DISPLAY="$candidate"; break; fi
done
[[ -n "$VNC_DISPLAY" ]] || { echo 'No free local VNC display was found.' >&2; exit 1; }
ARGS=(-machine q35,accel=tcg -cpu qemu64 -smp 2 -m 2048 -no-reboot -cdrom "$ISO" -boot once=d -vga std -display "vnc=127.0.0.1:$VNC_DISPLAY" -monitor "unix:$MON,server,nowait" -serial "file:$SERIAL" -nic user,model=e1000 -device qemu-xhci,id=xhci -device usb-kbd,bus=xhci.0 -device usb-tablet,bus=xhci.0 -audiodev none,id=audio0 -device AC97,audiodev=audio0)
if [[ "$MODE" == uefi ]]; then
  CODE=""
  VARS=""
  for candidate in /usr/share/OVMF/OVMF_CODE.fd /usr/share/OVMF/OVMF_CODE_4M.fd; do [[ -s "$candidate" ]] && { CODE="$candidate"; break; }; done
  for candidate in /usr/share/OVMF/OVMF_VARS.fd /usr/share/OVMF/OVMF_VARS_4M.fd; do [[ -s "$candidate" ]] && { VARS="$candidate"; break; }; done
  [[ -n "$CODE" && -n "$VARS" ]] || { echo 'OVMF UEFI firmware files are missing.' >&2; exit 1; }
  cp "$VARS" "$RUN_DIR/OVMF_VARS.fd"
  ARGS+=(-drive "if=pflash,format=raw,readonly=on,file=$CODE" -drive "if=pflash,format=raw,file=$RUN_DIR/OVMF_VARS.fd")
fi
"$QEMU" "${ARGS[@]}" >"$RUN_DIR/qemu.log" 2>&1 &
QEMU_PID=$!
cleanup() { kill "$QEMU_PID" 2>/dev/null || true; wait "$QEMU_PID" 2>/dev/null || true; }
trap cleanup EXIT INT TERM
for _ in $(seq 1 30); do [[ -S "$MON" ]] && break; sleep 1; done
[[ -S "$MON" ]] || { echo 'QEMU monitor did not become available.' >&2; exit 1; }
if [[ "${SAFEBOOT:-0}" == 1 ]]; then
  python3 - "$MON" <<'PY'
import socket, sys, time
s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
s.settimeout(4)
s.connect(sys.argv[1])
time.sleep(2)
try: s.recv(8192)
except TimeoutError: pass
s.sendall(b'sendkey down\n')
time.sleep(.2)
s.sendall(b'sendkey ret\n')
time.sleep(.2)
s.close()
PY
fi
sleep "$WAIT_SECS"
python3 - "$MON" "$SCREEN" <<'PY'
import socket, sys, time
sock_path, screen = sys.argv[1:]
s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
s.settimeout(4)
for _ in range(15):
    try:
        s.connect(sock_path)
        break
    except OSError:
        time.sleep(1)
else:
    raise SystemExit('Unable to connect to QEMU monitor')
time.sleep(.2)
try: s.recv(8192)
except TimeoutError: pass
s.sendall(f'screendump {screen}\n'.encode())
time.sleep(1)
try: print(s.recv(8192).decode(errors='replace'))
except TimeoutError: print('No monitor response after screendump request')
s.sendall(b'info status\n')
time.sleep(.2)
try: print(s.recv(8192).decode(errors='replace'))
except TimeoutError: pass
s.close()
PY
[[ -s "$SCREEN" ]] || { echo 'QEMU did not produce a screenshot.' >&2; exit 1; }
printf 'Mode: %s\nISO: %s\nElapsed boot wait: %s seconds\nScreenshot: %s\nSerial log: %s\nQEMU log: %s\n' "$MODE" "$ISO" "$WAIT_SECS" "$SCREEN" "$SERIAL" "$RUN_DIR/qemu.log"
