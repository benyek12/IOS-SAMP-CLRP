#!/usr/bin/env bash
# Membungkus server open.mp (hanya ada untuk Linux 32-bit dan Windows) menjadi kernel + initramfs kecil,
# supaya bisa dijalankan QEMU di Mac tempat simulator iPhone berada.
#   bash tools/uji/buat-image.sh <folder-keluar>        (Ubuntu)
set -euo pipefail
SINI=$(cd "$(dirname "$0")" && pwd); AKAR=$(cd "$SINI/../.." && pwd)
mkdir -p "$1"; KELUAR=$(cd "$1" && pwd)
OMP=https://github.com/openmultiplayer/open.mp/releases/download/v1.6.7.3218/open.mp-linux-x86.tar.gz
OMP_SHA=0f7bfe70bb68ea780fe24a910b69412046e53d10feb65a9d4a9de8ff1f7f1329

sudo dpkg --add-architecture i386
sudo apt-get update -q
sudo apt-get install -y -q busybox-static cpio zstd kmod libc6:i386 libstdc++6:i386 zlib1g:i386 libatomic1:i386
T=$(mktemp -d); R=$T/akar; mkdir -p "$R"/{bin,dev,proc,sys,tmp,etc,lib,modul,srv}

# server dan pustaka 32-bit yang dipakainya
curl -fsSL --retry 3 -o "$T/omp.tgz" "$OMP"
echo "$OMP_SHA  $T/omp.tgz" | sha256sum -c -
tar xzf "$T/omp.tgz" -C "$T"
cp -r "$T/Server/omp-server" "$T/Server/components" "$R/srv/"; chmod +x "$R/srv/omp-server"
mkdir -p "$R/srv"/{gamemodes,models,scriptfiles}
cp "$SINI/clrpuji.amx" "$R/srv/gamemodes/"; cp "$SINI/config.json" "$R/srv/"
{ ldd "$R/srv/omp-server"; for c in "$R"/srv/components/*.so; do ldd "$c"; done; } | tee "$T/ldd.txt" | grep -i "not found" && { echo "pustaka kurang"; exit 1; }
grep -oE '/[^ ]+' "$T/ldd.txt" | grep -v "^$R" | grep -E '^/(usr/)?lib' | sort -u | while read -r f; do mkdir -p "$R$(dirname "$f")"; cp -L "$f" "$R$f"; done
find "$R" -name '*.so*' | wc -l

# pemain tes (statis, 64-bit)
g++ -std=c++17 -O1 -static -pthread -I"$AKAR/Vendor/benyek-net" -I"$AKAR/Vendor/benyek-net/net" \
  "$SINI/bot.cpp" "$SINI/lua_kosong.cpp" "$AKAR"/Vendor/benyek-net/net/*.cpp -o "$R/bin/bot"

cp "$(command -v busybox)" "$R/bin/busybox"
cp "$SINI/init" "$R/init"; chmod +x "$R/init" "$R/bin/bot"

# kernel Ubuntu dan modul kartu jaringan virtio (kalau bukan bawaan kernel)
cd "$T"
PAKET=$(apt-cache depends linux-image-virtual | grep -oE 'linux-image-[0-9][^ ]*-generic' | head -1)
KVER=${PAKET#linux-image-}
apt-get download -q "$PAKET" "linux-modules-$KVER"
for d in linux-*.deb; do dpkg-deb -x "$d" "$T/k"; done
[ -d "$T/k/lib/modules" ] || { mkdir -p "$T/k/lib"; ln -s "$T/k/usr/lib/modules" "$T/k/lib/modules"; }
depmod -b "$T/k" "$KVER"
n=10
modprobe -d "$T/k" -S "$KVER" --show-depends virtio_net | while read -r jenis berkas _; do
  echo "$jenis $berkas"; [ "$jenis" = insmod ] || continue
  tujuan="$R/modul/$n-$(basename "${berkas%%.ko*}").ko"; n=$((n+1))
  case $berkas in *.zst) zstd -dq "$berkas" -o "$tujuan";; *.xz) xz -dc "$berkas" > "$tujuan";; *) cp "$berkas" "$tujuan";; esac
done
grep -E 'CONFIG_(IA32_EMULATION|VIRTIO_PCI|VIRTIO_NET|DEVTMPFS)=' "$T"/k/boot/config-* || true
cp "$T"/k/boot/vmlinuz-* "$KELUAR/kernel"; chmod 644 "$KELUAR/kernel"
(cd "$R" && find . | cpio -o -H newc --quiet) | gzip -6 > "$KELUAR/initrd.gz"
ls -l "$KELUAR"
