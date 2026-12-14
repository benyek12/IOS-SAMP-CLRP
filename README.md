# SAMP CLRP untuk iOS

Client SA-MP buatan sendiri untuk iPhone dan iPad, tema dan alur disamakan dengan SAMP CLRP Android.
Server utama City Lights Roleplay (SA-MP 0.3.7). Bisa juga menyambung ke server open.mp dan 0.3.DL.

**SAMP CLRP · BY BENYEK SAMP**

## Isi

| Bagian | Isi |
| --- | --- |
| `App/Sources` | Aplikasi SwiftUI: beranda, server, mod, pengaturan, layar main, menu jeda |
| `App/Bridge` | Jembatan Objective-C++ ke kode jaringan C++ dan query server UDP |
| `App/Resources` | Logo City Lights, ikon, latar kota, font (OFL) |
| `Vendor/benyek-net` | Kode jaringan SA-MP dari client Android (MIT, commit 37a298e), tanpa perubahan, plus `platform_ios.cpp` |
| `.github/workflows/build-ipa.yml` | Build IPA tanpa tanda tangan di runner macOS |

## Yang sudah ada

- Sambung ke server SA-MP 0.3.7, open.mp, dan 0.3.DL (protokol RakNet sendiri, bukan kode SA-MP asli).
- Chat berwarna `{RRGGBB}`, perintah `/`, dialog semua gaya (pesan, isian, daftar, kata sandi, daftar tab).
- Textdraw dari server (kanvas 640x448), gametext, pilih textdraw yang bisa diklik.
- Pilih karakter (kiri, kanan, spawn), HUD uang, darah, armor, wanted, jam server.
- Papan pemain (TAB), tombol aksi Y, N, H, F, ALT, 2, TAB.
- Menu jeda bertema neon, log koneksi.
- Daftar server: CLRP bawaan, favorit, dan daftar internet open.mp dengan info pemain dan ping.
- Tab Mod: unduh berkas lewat aplikasi, hanya berkas yang berubah (dibandingkan sha256), dan katalog mod CLRP.
- Cek update dari `update.json` dan tombol ke halaman `comun.benyekroblox.my.id/samp`.

## Batasan iOS

- **Belum ada dunia 3D GTA.** Client Android memakai engine GTA SA (`libGTASA.so`) yang ditambal saat berjalan. iOS melarang JIT dan penambalan kode, dan engine itu milik Rockstar, jadi tidak bisa dibawa. Akibatnya skin dan objek custom 0.3.DL belum bisa digambar; datanya tetap diterima dari server.
- **CLEO dan MonetLoader tidak bisa.** Keduanya memuat kode mesin saat berjalan, yang ditolak iOS. Gantinya: skrip Lua lewat interpreter (tanpa JIT) direncanakan untuk versi berikutnya.

## Build

1. Buka tab **Actions**, pilih **Build IPA**, tekan **Run workflow**.
2. Isi versi (opsional). Hasilnya IPA unsigned di **Releases** dengan tag `ios-v<versi>-<build>`.
3. Pasang lewat ESign, AltStore, atau Sideloadly; aplikasi itu yang menandatangani IPA dengan akun atau sertifikat kamu.

Tidak ada sertifikat, token, atau kata sandi di repo ini.

## Format update untuk iOS

Aplikasi membaca objek `ios` di `https://comun.benyekroblox.my.id/samp-clrp/update.json`:

```json
{
  "ios": {
    "versionName": "0.2.0",
    "build": 2,
    "url": "https://comun.benyekroblox.my.id/samp",
    "notes": "Perbaikan dialog dan textdraw"
  }
}
```

Kalau `build` lebih besar dari build terpasang, beranda menampilkan kartu update.

## Format berkas unduhan

`https://comun.benyekroblox.my.id/samp-clrp/ios/content.json`, sama dengan `content.json` Android:

```json
{ "packs": [ { "id": "clrp", "files": [ { "path": "data/a.txt", "url": "https://...", "size": 123, "sha256": "..." } ] } ] }
```

Berkas disimpan di folder Dokumen aplikasi, `content/`.
