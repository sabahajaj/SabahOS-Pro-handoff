#!/usr/bin/env bash
set -Eeuo pipefail
bin="$(command -v qemu-system-x86_64)"
args=()
while (($#)); do
  if [[ "$1" == "-machine" && "${2:-}" == "q35,accel=tcg" ]]; then
    args+=(-machine q35 -accel tcg,thread=multi)
    shift 2
  else
    args+=("$1")
    shift
  fi
done
args+=(-drive file=/tmp/sabahos-persistence-final.img,format=raw,if=virtio)
exec "$bin" "${args[@]}"
