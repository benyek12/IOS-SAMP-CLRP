# SAMP CLRP untuk iOS

Client SA-MP buatan sendiri untuk iPhone dan iPad (iOS 15 ke atas), tampilan "komik" dan alurnya disamakan dengan SAMP CLRP Android 0.44.
Server utama City Lights Roleplay (SA-MP 0.3.7). Bisa juga menyambung ke server open.mp dan 0.3.DL.

**SAMP CLRP · BY BENYEK SAMP**

## Isi

| Bagian | Isi |
| --- | --- |
| `App/Sources` | Aplikasi SwiftUI: beranda, server, mod, pengaturan. `Komik.swift` dan `Theme.swift` berisi komponen tampilan |
| `App/Sources/Game` | Tampilan saat bermain: layar loading, HUD, chat, tombol, menu jeda |
| `App/Sources/World` | Dunia 3D (SceneKit): kota, tabrakan, pemain, kendaraan, senjata, objek server |
| `App/Bridge` | Jembatan Objective-C++ ke kode jaringan C++ dan query server UDP |
| `App/Resources` | Logo City Lights, ikon, karakter tim, tombol HUD, font (OFL) |
| `UITests`, `tools/uji` | Uji otomatis di simulator dan server tesnya |
| `Vendor/benyek-net` | Kode jaringan SA-MP dari client Android (MIT, 0.44.0 commit 444ea34). Tambahan iOS hanya `setInVehicle` di `samp_client` dan `platform_ios.cpp` |
| `.github/workflows/build-ipa.yml` | Build IPA tanpa tanda tangan di runner macOS |

## Yang sudah ada

- Sambung ke server SA-MP 0.3.7, open.mp, dan 0.3.DL (protokol RakNet sendiri, bukan kode SA-MP asli). Kalau server menolak client HP, sambungan diulang sebagai client PC.
- Dunia 3D: kota San Andreas, interior, pemain lain, kendaraan, objek server, dan model custom 0.3.DL. Berkas kota diunduh sekali dari Beranda (sekitar 310 MB, butuh ruang sekitar 620 MB) dan bisa dilanjutkan kalau terputus.
- Jalan kaki, menyetir, terbang, menembak, kamera server, dan mode menonton.
- Chat berwarna `{RRGGBB}`, perintah `/`, dialog semua gaya (pesan, isian, daftar, kata sandi, daftar tab), menu server, gametext, dan kabar tewas.
- Textdraw dari server (kanvas 640x448) termasuk gambar sprite dan pilihan yang bisa diketuk.
- Tombol SA-MP: TAB, ALT, F, H, Y, N, G, C, 2. Spidometer, radar, dan peta penuh.
- HP dalam game khusus City Lights Roleplay, sama seperti di Android: SMS per nama, kontak, telepon, panggilan warga, dan aplikasi server (Bank, GPS, Iklan, dan lainnya). Bisa dimatikan di Pengaturan ("HP gaya baru").
- Daftar server: CLRP bawaan, favorit, dan daftar internet open.mp dengan info pemain dan ping.
- Skrip Lua (`.lua`) lewat interpreter Lua 5.4, dengan sebagian API MoonLoader dan SAMP.Lua.
- Cek update dari `update.json` dan tombol ke halaman `comun.benyekroblox.my.id/samp`.

Tanpa berkas kota, aplikasi tetap bisa masuk server, tapi hanya menampilkan peta, chat, dan dialog.

## Batasan iOS

- **Mesin game bukan GTA SA asli.** Client Android memakai `libGTASA.so` yang ditambal saat berjalan. iOS melarang JIT dan penambalan kode, jadi dunia 3D di sini digambar sendiri dan tidak sama persis dengan Android.
- **Paket mod Android tidak bisa dipasang.** Paket itu dibuat untuk mesin GTA SA.
- **CLEO, MonetLoader, dan skrip `.luac` tidak bisa.** Semuanya memuat kode mesin atau bytecode LuaJIT.

## Build

1. Buka tab **Actions**, pilih **Build IPA**, tekan **Run workflow**.
2. Isi versi (opsional). Hasilnya IPA unsigned di **Releases** dengan tag `ios-v<versi>-<build>`.
3. Pasang lewat ESign, AltStore, atau Sideloadly; aplikasi itu yang menandatangani IPA dengan akun atau sertifikat kamu.

Tidak ada sertifikat, token, atau kata sandi di repo ini.

## Uji otomatis

**Actions → Uji simulator → Run workflow** menjalankan aplikasi di simulator iPhone 16 Pro, iPhone SE, dan iPad melawan server tes open.mp milik repo ini (`tools/uji`). Tesnya menekan tombol seperti pemain: launcher, unduh kota, login, jalan, menembak, mobil, helikopter, dialog, HP, dan server mati. Alamat server CLRP dialihkan ke mesin tes, jadi server asli tidak dihubungi. Tangkapan layar dan catatannya ada di bagian **Artifacts**.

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

Kartu update tampil di Beranda kalau `versionName` lebih baru dari versi terpasang, atau versinya sama tapi `build` lebih besar.

## Format berkas unduhan

`https://comun.benyekroblox.my.id/samp-clrp/ios/content.json`, sama dengan `content.json` Android:

```json
{ "packs": [ { "id": "clrp", "files": [ { "path": "data/a.txt", "url": "https://...", "size": 123, "sha256": "..." } ] } ] }
```

Berkas disimpan di folder Dokumen aplikasi, `content/`. Selama `content.json` ini belum ada di server, kartu unduhannya disembunyikan di tab Mod.
