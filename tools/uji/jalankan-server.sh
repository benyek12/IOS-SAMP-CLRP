#!/usr/bin/env bash
# Menjalankan server tes di QEMU dan menunggu sampai menjawab di UDP 7777.
#   bash tools/uji/jalankan-server.sh <folder-image> <berkas-log>
set -euo pipefail
G=$1; LOG=$2; SINI=$(cd "$(dirname "$0")" && pwd)
ulimit -n 4096 || true
nohup qemu-system-x86_64 -m 640 -smp 1 -cpu max -accel "${AKSEL:-tcg}" -kernel "$G/kernel" -initrd "$G/initrd.gz" \
  -append "console=ttyS0 quiet panic=1 mitigations=off" -no-reboot -display none -monitor none -serial "file:$LOG" \
  -nic user,model=virtio-net-pci,hostfwd=udp::7777-10.0.2.15:7777 > "$LOG.qemu" 2>&1 &
echo $! > "$LOG.pid"
for i in $(seq 1 60); do
  if python3 "$SINI/cek.py" 127.0.0.1 7777; then echo "server siap setelah $((i*2)) detik"; exit 0; fi
  kill -0 "$(cat "$LOG.pid")" 2>/dev/null || { echo "QEMU berhenti"; cat "$LOG.qemu"; tail -40 "$LOG"; exit 1; }
  sleep 2
done
cat "$LOG.qemu"; tail -60 "$LOG"; exit 1
