#!/usr/bin/env python3
"""ambil-kota.py <folder>: unduh berkas kota dari paket game resmi dengan HTTP Range, seperti yang dilakukan aplikasi.

Alamat dan daftar berkas dibaca dari kode aplikasi supaya tesnya selalu sama dengan yang dipakai pemain."""
import concurrent.futures as cf, json, os, re, struct, sys, urllib.request, zlib

AKAR = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'App', 'Sources')
KE = sys.argv[1]
POTONG = 8 << 20


def baca(p):
    return open(os.path.join(AKAR, p), encoding='utf-8').read()


def ambil(url, a, b):
    for coba in range(4):
        try:
            q = urllib.request.Request(url, headers={'User-Agent': 'Mozilla/5.0', 'Range': f'bytes={a}-{b}'})
            with urllib.request.urlopen(q, timeout=60) as r:
                d = r.read()
                if len(d) != b - a + 1 and coba < 3:
                    continue
                return d, r.geturl(), r.headers.get('Content-Range', '')
        except OSError:
            if coba == 3:
                raise


def main():
    manifes = next(u for u in re.findall(r'https://[^"\s]+', ' '.join(
        baca(p) for p in os.listdir(AKAR) if p.endswith('.swift'))) if u.endswith('update.json'))
    with urllib.request.urlopen(urllib.request.Request(manifes, headers={'User-Agent': 'Mozilla/5.0'}), timeout=30) as r:
        awal = json.load(r)['files']['url']
    _, url, cr = ambil(awal, 0, 0)
    total = int(cr.split('/')[-1])
    ekor = ambil(url, max(0, total - 65558), total - 1)[0]
    e = ekor.rfind(b'PK\5\6')
    uk, off = struct.unpack_from('<II', ekor, e + 12)
    cd, p, isi = ambil(url, off, off + uk - 1)[0], 0, {}
    while cd[p:p + 4] == b'PK\1\2':
        m, = struct.unpack_from('<H', cd, p + 10)
        crc, cs, us = struct.unpack_from('<III', cd, p + 16)
        nl, el, cl = struct.unpack_from('<HHH', cd, p + 28)
        lo, = struct.unpack_from('<I', cd, p + 42)
        n = cd[p + 46:p + 46 + nl].decode('utf-8', 'replace')
        isi[n.lower()] = (n, m, cs, us, crc, lo)
        p += 46 + nl + el + cl

    kolam = cf.ThreadPoolExecutor(8)

    def pasang(nama):
        n, m, cs, us, crc, lo = isi[nama.lower()]
        tujuan = os.path.join(KE, nama)
        if os.path.exists(tujuan) and os.path.getsize(tujuan) == us:
            return
        a, b = struct.unpack_from('<HH', ambil(url, lo, lo + 29)[0], 26)
        s = lo + 30 + a + b
        bagian = [(s + i, min(s + i + POTONG, s + cs) - 1) for i in range(0, cs, POTONG)]
        d = b''.join(x[0] for x in kolam.map(lambda r: ambil(url, *r), bagian))
        if m == 8:
            d = zlib.decompress(d, -15)
        assert zlib.crc32(d) == crc and len(d) == us, nama + ' rusak'
        os.makedirs(os.path.dirname(tujuan) or '.', exist_ok=True)
        with open(tujuan, 'wb') as f:
            f.write(d)

    toko = baca('World/WorldStore.swift')
    daftar = []
    for v in ('bigFiles', 'smallFiles', 'extraBig', 'extraSmall'):
        daftar += re.findall(r'"([^"]+)"', re.search(r'static let ' + v + r' = \[(.*?)\]', toko, re.S).group(1))
    daftar += re.findall(r'"([^"]+)"', re.search(r'static let paths = \[(.*?)\]', baca('World/PedSystem.swift'), re.S).group(1))
    daftar += ['SAMP/samaps.txd', 'Text/american.gxt', 'data/info.zon', 'data/map.zon', 'data/gta.dat']
    for n in dict.fromkeys(daftar):
        pasang(n)
    with open(os.path.join(KE, 'data/gta.dat'), encoding='latin1') as f:
        peta = [b[4:].strip().replace('\\', '/') for b in f if b[:4] in ('IDE ', 'IPL ')]
    with cf.ThreadPoolExecutor(8) as k2:
        list(k2.map(pasang, [n for n in peta if n.lower() in isi]))
    print('berkas kota siap:', len(set(daftar)) + len(peta))


main()
