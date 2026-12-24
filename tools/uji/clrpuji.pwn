// Server tes untuk uji otomatis client iOS (.github/workflows/uji-simulator.yml).
// Alurnya dibuat seperti server roleplay: kamera kota, dialog kata sandi, pilih karakter, lalu spawn.
// Semua laporan client dicetak dengan awalan [uji] supaya bisa diperiksa sesudah tes.
#include <open.mp>

#define D_LOGIN   (1)
#define D_KARAKTER (2)
#define D_ATURAN  (3)
#define D_COBA    (10)
#define D_HP      (30)

new const gSkin[] = {0, 105, 280, 12, 294, 299, 7, 9};
new gMobilBot, gMobil, gHeli, gZona, Menu:gToko, Text:gJudul, Text:gKotak;
new bool:gLogin[MAX_PLAYERS], gHitung[MAX_PLAYERS], PlayerText:gPilih[MAX_PLAYERS][3], PlayerText:gHp[MAX_PLAYERS][26];
// HP: 0 tertutup, 1 layar utama, 2 halaman iklan, 3 kontak. Telepon: 0 tidak ada, 1 berdering masuk, 2 tersambung, 3 memanggil
new gHpHal[MAX_PLAYERS], gTelp[MAX_PLAYERS], bool:gMati[MAX_PLAYERS];
new const gAplikasi[][] = {"KONTAK", "CALL", "SMS", "ADS", "NO LIVE", "BANK", "CHROME", "KAMERA", "GPS", "TWITTER"};

main() {}

bool:IsBot(playerid)
{
	new name[MAX_PLAYER_NAME];
	GetPlayerName(playerid, name, sizeof name);
	return strfind(name, "Bot_") == 0;
}

Bot(const nama[])
{
	new n[MAX_PLAYER_NAME];
	for (new i; i < MAX_PLAYERS; i++)
	{
		if (!IsPlayerConnected(i)) continue;
		GetPlayerName(i, n, sizeof n);
		if (!strcmp(n, nama)) return i;
	}
	return INVALID_PLAYER_ID;
}

public OnGameModeInit()
{
	SetGameModeText("CLRP Uji iOS");
	UsePlayerPedAnims();
	AddPlayerClass(0, 2495.3, -1687.4, 13.5, 0.0, WEAPON_FIST, 0, WEAPON_FIST, 0, WEAPON_FIST, 0);
	AddPlayerClass(105, 2495.3, -1687.4, 13.5, 0.0, WEAPON_FIST, 0, WEAPON_FIST, 0, WEAPON_FIST, 0);
	gMobil = AddStaticVehicleEx(411, 2499.0, -1683.0, 13.1, 90.0, 3, 3, 600);
	AddStaticVehicleEx(522, 2500.0, -1676.0, 13.0, 90.0, 3, 8, 600);
	gHeli = AddStaticVehicleEx(487, 2510.0, -1665.0, 14.2, 0.0, 1, 1, 600);
	gMobilBot = AddStaticVehicleEx(560, 2482.0, -1669.0, 13.3, 0.0, 6, 6, 600);
	new o = CreateObject(19353, 2490.0, -1690.0, 14.0, 0.0, 0.0, 0.0);
	SetObjectMaterial(o, 0, 10765, "airportgnd_sfse", "white", 0xFFFF0000);
	o = CreateObject(19353, 2503.0, -1672.0, 14.0, 0.0, 0.0, 90.0);
	SetObjectMaterialText(o, "CLRP UJI", 0, OBJECT_MATERIAL_SIZE_256x128, "Arial", 28, true, 0xFFFFFFFF, 0xFF000080, OBJECT_MATERIAL_TEXT_ALIGN_CENTER);
	o = CreateObject(1337, 2498.0, -1674.0, 13.2, 0.0, 0.0, 0.0);
	MoveObject(o, 2498.0, -1660.0, 15.0, 0.3, 0.0, 0.0, 180.0);
	Create3DTextLabel("{FFFF00}Kantor pos\n{FFFFFF}Tekan {FF4D6D}Y{FFFFFF} untuk masuk", 0xFFFFFFFF, 2495.0, -1677.0, 14.3, 25.0, 0, false);
	CreatePickup(1239, 1, 2492.0, -1678.0, 13.3, -1);
	CreateActor(164, 2496.5, -1680.5, 13.5, 180.0);
	gZona = GangZoneCreate(2400.0, -1750.0, 2500.0, -1650.0);

	gToko = CreateMenu("Toko 24/7", 2, 200.0, 100.0, 150.0, 60.0);
	SetMenuColumnHeader(gToko, 0, "Barang"); SetMenuColumnHeader(gToko, 1, "Harga");
	AddMenuItem(gToko, 0, "Air mineral"); AddMenuItem(gToko, 1, "$5");
	AddMenuItem(gToko, 0, "Roti"); AddMenuItem(gToko, 1, "$10");
	AddMenuItem(gToko, 0, "Rokok"); AddMenuItem(gToko, 1, "$25");
	DisableMenuRow(gToko, 2);

	gKotak = TextDrawCreate(320.0, 0.0, "_");
	TextDrawTextSize(gKotak, 0.0, 640.0); TextDrawLetterSize(gKotak, 0.0, 6.5);
	TextDrawAlignment(gKotak, TEXT_DRAW_ALIGN_CENTRE); TextDrawUseBox(gKotak, true); TextDrawBoxColour(gKotak, 0x00000090);
	gJudul = TextDrawCreate(320.0, 14.0, "CITY LIGHTS ~b~~h~ROLEPLAY");
	TextDrawFont(gJudul, TEXT_DRAW_FONT_1); TextDrawLetterSize(gJudul, 0.6, 2.6);
	TextDrawAlignment(gJudul, TEXT_DRAW_ALIGN_CENTRE); TextDrawSetOutline(gJudul, 1);
	SetTimer("JagaBot", 5000, true);
	print("[uji] gamemode siap");
	return 1;
}

public OnPlayerConnect(playerid)
{
	new name[MAX_PLAYER_NAME], versi[32];
	GetPlayerName(playerid, name, sizeof name);
	GetPlayerVersion(playerid, versi, sizeof versi);
	printf("[uji] connect id=%d nama=%s versi=%s", playerid, name, versi);
	gLogin[playerid] = false; gHitung[playerid] = 0;
	for (new i; i < sizeof gHp[]; i++) gHp[playerid][i] = PlayerText:INVALID_TEXT_DRAW;
	gHpHal[playerid] = 0; gTelp[playerid] = 0; gMati[playerid] = false;
	if (IsBot(playerid)) { SetTimerEx("MulaiBot", 2500, false, "i", playerid); return 1; }
	for (new i; i < 30; i++) SendClientMessage(playerid, -1, " ");
	SendClientMessage(playerid, 0x88AA88FF, "Selamat datang di {FFFFFF}City Lights Roleplay{88AA88} (server uji).");
	return 1;
}

public OnPlayerRequestClass(playerid, classid)
{
	printf("[uji] kelas id=%d kelas=%d", playerid, classid);
	if (IsBot(playerid) || gLogin[playerid]) return 1;
	TogglePlayerSpectating(playerid, true);
	SetTimerEx("LayarLogin", 700, false, "i", playerid);
	return 1;
}

forward LayarLogin(playerid);
public LayarLogin(playerid)
{
	if (!IsPlayerConnected(playerid)) return 0;
	SetPlayerCameraPos(playerid, 2520.0, -1700.0, 32.0);
	SetPlayerCameraLookAt(playerid, 2490.0, -1668.0, 14.0);
	TextDrawShowForPlayer(playerid, gKotak);
	TextDrawShowForPlayer(playerid, gJudul);
	TanyaSandi(playerid, "");
	return 1;
}

TanyaSandi(playerid, const pesan[])
{
	new isi[300];
	format(isi, sizeof isi, "{FFFFFF}Selamat datang di {00E5FF}City Lights Roleplay{FFFFFF}\n\nAkun ini {39E58C}sudah terdaftar{FFFFFF}. Masukkan kata sandi di bawah.\n{FF4D6D}%s", pesan);
	ShowPlayerDialog(playerid, D_LOGIN, DIALOG_STYLE_PASSWORD, "{00E5FF}CLRP{FFFFFF} - Login", isi, "Masuk", "Keluar");
}

public OnDialogResponse(playerid, dialogid, response, listitem, inputtext[])
{
	printf("[uji] dialog id=%d tombol=%d baris=%d teks=%s", dialogid, response, listitem, inputtext);
	if (dialogid >= D_HP) return DialogHp(playerid, dialogid, response, listitem, inputtext);
	switch (dialogid)
	{
		case D_LOGIN:
		{
			if (!response) { Kick(playerid); return 1; }
			if (strcmp(inputtext, "rahasia") || !strlen(inputtext)) { TanyaSandi(playerid, "Kata sandi salah, coba lagi."); return 1; }
			ShowPlayerDialog(playerid, D_KARAKTER, DIALOG_STYLE_TABLIST_HEADERS, "Pilih karakter",
				"Nama\tLevel\tUang\nZayn_Benyek\t12\t{39E58C}$125.000\nMadam_Benyek\t7\t{39E58C}$56.200\n{FFC93D}Buat karakter baru\t-\t-", "Pilih", "Keluar");
		}
		case D_KARAKTER:
		{
			if (!response) { Kick(playerid); return 1; }
			ShowPlayerDialog(playerid, D_ATURAN, DIALOG_STYLE_MSGBOX, "Aturan kota",
				"{FFFFFF}1. Dilarang keras RDM dan VDM.\n2. Hormati warga lain.\n3. Selalu bermain sesuai peran.\n\n{A9B3D6}Dengan menekan Setuju kamu mengikuti semua aturan City Lights Roleplay. Pelanggaran akan ditindak oleh admin yang sedang bertugas.", "Setuju", "");
		}
		case D_ATURAN:
		{
			gLogin[playerid] = true;
			TextDrawHideForPlayer(playerid, gKotak); TextDrawHideForPlayer(playerid, gJudul);
			TogglePlayerSpectating(playerid, false);
			SetSpawnInfo(playerid, NO_TEAM, 299, 2495.3, -1687.4, 13.5, 0.0, WEAPON_M4, 200, WEAPON_DEAGLE, 70, WEAPON_FIST, 0);
			SpawnPlayer(playerid);
		}
	}
	return 1;
}

forward MulaiBot(playerid);
public MulaiBot(playerid)
{
	if (!IsPlayerConnected(playerid)) return 0;
	SetSpawnInfo(playerid, NO_TEAM, gSkin[playerid % sizeof gSkin], 2493.0 + float(playerid % 4) * 1.5, -1684.0, 13.5, 0.0, WEAPON_M4, 100, WEAPON_FIST, 0, WEAPON_FIST, 0);
	SpawnPlayer(playerid);
	return 1;
}

// Bot_Dua menyetir, Bot_Tiga di kursi 1.
forward JagaBot();
public JagaBot()
{
	new s = Bot("Bot_Dua"), p = Bot("Bot_Tiga");
	if (s != INVALID_PLAYER_ID && GetPlayerVehicleID(s) != gMobilBot) { SetVehicleToRespawn(gMobilBot); PutPlayerInVehicle(s, gMobilBot, 0); }
	if (p != INVALID_PLAYER_ID && !IsPlayerInAnyVehicle(p)) PutPlayerInVehicle(p, gMobilBot, 1);
	return 1;
}

PlayerText:Tulisan(playerid, Float:x, Float:y, const isi[], Float:lx, Float:ly, TEXT_DRAW_ALIGN:rata, TEXT_DRAW_FONT:font = TEXT_DRAW_FONT_1)
{
	new PlayerText:t = CreatePlayerTextDraw(playerid, x, y, isi);
	PlayerTextDrawFont(playerid, t, font);
	PlayerTextDrawLetterSize(playerid, t, lx, ly);
	PlayerTextDrawAlignment(playerid, t, rata);
	PlayerTextDrawSetOutline(playerid, t, 1);
	PlayerTextDrawShow(playerid, t);
	return t;
}

PlayerText:Kotak(playerid, Float:x, Float:y, Float:kanan, Float:tinggi, warna)
{
	new PlayerText:t = CreatePlayerTextDraw(playerid, x, y, "_");
	PlayerTextDrawLetterSize(playerid, t, 0.0, tinggi);
	PlayerTextDrawTextSize(playerid, t, kanan, 0.0);
	PlayerTextDrawUseBox(playerid, t, true);
	PlayerTextDrawBoxColour(playerid, t, warna);
	PlayerTextDrawShow(playerid, t);
	return t;
}

PlayerText:Gambar(playerid, Float:x, Float:y, Float:w, Float:h, const isi[], TEXT_DRAW_FONT:font, model = 0)
{
	new PlayerText:t = CreatePlayerTextDraw(playerid, x, y, isi);
	PlayerTextDrawFont(playerid, t, font);
	PlayerTextDrawTextSize(playerid, t, w, h);
	PlayerTextDrawBackgroundColour(playerid, t, 0x20204080);
	PlayerTextDrawColour(playerid, t, 0xFFFFFFFF);
	if (model) { PlayerTextDrawSetPreviewModel(playerid, t, model); PlayerTextDrawSetPreviewRot(playerid, t, -10.0, 0.0, -20.0, 1.0); }
	return t;
}

// Textdraw yang lazim di server roleplay: nama kota rata kanan, bar lapar dan haus, sprite.
Hud(playerid)
{
	Tulisan(playerid, 632.0, 428.0, "City Lights ~y~Roleplay", 0.24, 1.2, TEXT_DRAW_ALIGN_RIGHT);
	Tulisan(playerid, 320.0, 434.0, "~w~Jalan Grove, ~g~Los Santos", 0.22, 1.1, TEXT_DRAW_ALIGN_CENTRE);
	Kotak(playerid, 500.0, 150.0, 560.0, 0.5, 0x00000090);
	Kotak(playerid, 500.0, 150.0, 545.0, 0.5, 0xFFA500FF);
	Kotak(playerid, 500.0, 160.0, 560.0, 0.5, 0x00000090);
	Kotak(playerid, 500.0, 160.0, 530.0, 0.5, 0x00A0FFFF);
	PlayerTextDrawShow(playerid, Gambar(playerid, 482.0, 146.0, 12.0, 12.0, "LD_BEAT:chit", TEXT_DRAW_FONT_SPRITE_DRAW));
}

// HP roleplay: badan, ikon yang bisa ditekan, dan label, dengan letak dan ukuran seperti di server CLRP.
HapusHp(playerid)
{
	for (new i; i < sizeof gHp[]; i++) if (gHp[playerid][i] != PlayerText:INVALID_TEXT_DRAW)
	{
		PlayerTextDrawDestroy(playerid, gHp[playerid][i]);
		gHp[playerid][i] = PlayerText:INVALID_TEXT_DRAW;
	}
}

PlayerText:TekanHp(playerid, Float:x, Float:y, Float:w, Float:h, warna)
{
	new PlayerText:t = Gambar(playerid, x, y, w, h, "LD_SPAC:white", TEXT_DRAW_FONT_SPRITE_DRAW);
	PlayerTextDrawColour(playerid, t, warna);
	PlayerTextDrawSetSelectable(playerid, t, true);
	PlayerTextDrawShow(playerid, t);
	return t;
}

// Badan HP, jam, dan tombol beranda (nomor 0-3), sama di semua halaman.
BadanHp(playerid, halaman)
{
	HapusHp(playerid);
	gHpHal[playerid] = halaman;
	gHp[playerid][0] = Kotak(playerid, 376.0, 184.0, 474.0, 22.6, 0x101010FF);
	gHp[playerid][1] = Kotak(playerid, 380.0, 190.0, 470.0, 21.4, 0x203A70FF);
	gHp[playerid][2] = Tulisan(playerid, 425.0, 200.0, "1:17", 0.16, 0.8, TEXT_DRAW_ALIGN_CENTRE);
	gHp[playerid][3] = TekanHp(playerid, 411.0, 384.0, 28.0, 3.0, 0xFFFFFFFF);
}

BukaHp(playerid)
{
	static const warna[] = {0x34C759FF, 0x00A0FFFF, 0xFFC93DFF, 0xFF4D6DFF, 0x8E5CFFFF, 0x00C2B0FF, 0xFFFFFFFF, 0xA0A0A0FF, 0xFF8A00FF, 0x1DA1F2FF};
	BadanHp(playerid, 1);
	for (new i; i < sizeof gAplikasi; i++)
	{
		new Float:x = 398.0 + float(i % 3) * 28.0, Float:y = 251.0 + float(i / 3) * 34.6;
		gHp[playerid][4 + i * 2] = TekanHp(playerid, x - 9.0, y - 21.5, 18.0, 17.0, warna[i]);
		gHp[playerid][5 + i * 2] = Tulisan(playerid, x, y - 3.0, gAplikasi[i], 0.10, 0.6, TEXT_DRAW_ALIGN_CENTRE);
	}
	SelectTextDraw(playerid, 0x00E5FFFF);
	return 1;
}

// Halaman berisi tulisan dan satu tombol lanjut, seperti IKLAN dan KONTAK.
HalamanHp(playerid, halaman, const judul[], const a[], const b[], const c[])
{
	BadanHp(playerid, halaman);
	gHp[playerid][4] = Tulisan(playerid, 425.0, 212.0, judul, 0.16, 0.9, TEXT_DRAW_ALIGN_CENTRE);
	gHp[playerid][5] = Tulisan(playerid, 425.0, 238.0, a, 0.12, 0.7, TEXT_DRAW_ALIGN_CENTRE);
	gHp[playerid][6] = Tulisan(playerid, 425.0, 256.0, b, 0.12, 0.7, TEXT_DRAW_ALIGN_CENTRE);
	gHp[playerid][7] = Tulisan(playerid, 425.0, 274.0, c, 0.12, 0.7, TEXT_DRAW_ALIGN_CENTRE);
	gHp[playerid][8] = TekanHp(playerid, 395.0, 355.0, 60.0, 12.0, 0x3355AAFF);
	gHp[playerid][9] = Tulisan(playerid, 425.0, 357.0, ">>>", 0.14, 0.8, TEXT_DRAW_ALIGN_CENTRE);
}

TutupHp(playerid)
{
	if (!gHpHal[playerid]) return 0;
	HapusHp(playerid);
	gHpHal[playerid] = 0;
	printf("[uji] hp id=%d ditutup", playerid);
	return 1;
}

bool:KlikHp(playerid, PlayerText:td)
{
	if (!gHpHal[playerid] || td == PlayerText:INVALID_TEXT_DRAW) return false;
	new n = -1;
	for (new i; i < sizeof gHp[]; i++) if (gHp[playerid][i] == td) n = i;
	if (n < 0) return false;
	if (n == 3)
	{
		if (gHpHal[playerid] == 1) { TutupHp(playerid); CancelSelectTextDraw(playerid); } else BukaHp(playerid);
		return true;
	}
	if (gHpHal[playerid] > 1)
	{
		printf("[uji] hp id=%d halaman=%d tombol lanjut", playerid, gHpHal[playerid]);
		HalamanHp(playerid, 2, "IKLAN", "Tidak ada iklan lain", "_", "_");
		return true;
	}
	n = (n - 4) / 2;
	printf("[uji] hp id=%d aplikasi=%s", playerid, gAplikasi[n]);
	switch (n)
	{
		case 0: HalamanHp(playerid, 3, "KONTAK", "Renbork_Medez 1605", "Ismael_Cienfuegos 1070470", "Bengkel_Kota 5501");
		case 1: ShowPlayerDialog(playerid, D_HP + 1, DIALOG_STYLE_INPUT, "Telepon", "{FFFFFF}Masukkan Nomor sambung yang ingin kamu hubungi:", "Panggil", "Batal");
		case 2: ShowPlayerDialog(playerid, D_HP + 2, DIALOG_STYLE_INPUT, "SMS", "{FFFFFF}Masukkan nomor tujuan:", "Lanjut", "Batal");
		case 3: HalamanHp(playerid, 2, "IKLAN", "Jual rumah di LS, hubungi 1605", "Dicari sopir taksi", "Bengkel buka 24 jam");
		case 5: ShowPlayerDialog(playerid, D_HP + 5, DIALOG_STYLE_TABLIST, "Bank {FFC93D}City Lights", "Cek saldo\t$125.000\nTransfer\tke rekening lain\nRiwayat\t10 terakhir", "Pilih", "Tutup");
		case 6: HalamanHp(playerid, 2, "CHROME", "citylights.id", "Halaman tidak tersedia", "_");
		case 8: ShowPlayerDialog(playerid, D_HP + 8, DIALOG_STYLE_INPUT, "GPS", "{FFFFFF}Pilih tujuan:\n1. Tempat umum\n2. Pekerjaan\n3. Toko dan bengkel", "Pilih", "Tutup");
		default: ShowPlayerDialog(playerid, D_HP, DIALOG_STYLE_MSGBOX, gAplikasi[n], "{FFFFFF}Aplikasi ini {FFC93D}belum tersedia{FFFFFF} di server tes.", "Oke", "");
	}
	return true;
}

DialogHp(playerid, dialogid, response, listitem, const inputtext[])
{
	if (!response) return 1;
	switch (dialogid - D_HP)
	{
		case 1: Telepon(playerid, inputtext);
		case 5: if (!listitem) ShowPlayerDialog(playerid, D_HP, DIALOG_STYLE_MSGBOX, "Saldo", "{FFFFFF}Saldo rekeningmu: {39E58C}$125.000", "Oke", "");
		case 8: SendClientMessage(playerid, 0x00E5FFFF, "GPS: tujuan ditandai di peta");
	}
	return 1;
}

// ---- telepon dan SMS, tulisannya sama dengan City Lights Roleplay ----
Telepon(playerid, const no[])
{
	new b[144];
	printf("[uji] telepon id=%d nomor=%s", playerid, no);
	if (!strcmp(no, "02") && strlen(no))
	{
		SendClientMessage(playerid, 0xFFFFFFFF, "[Informasi] Anda telah berhasil memanggil polisi. Harapkan panggilan!");
		SetTimerEx("TelpPetugas", 4000, false, "i", playerid);
	}
	else if (!strcmp(no, "1605") && strlen(no))
	{
		format(b, sizeof b, "Panggilan keluar | Nomor: %s {ffff00}| Menunggu respons dari Renbork_Medez...", no);
		SendClientMessage(playerid, 0xFFFFFFFF, b);
		SetTimerEx("TelpDijawab", 4000, false, "i", playerid);
	}
	else { SendClientMessage(playerid, 0xFF4D6DFF, "Ponsel ini di luar jangkauan"); return 1; }
	gTelp[playerid] = 3;
	return 1;
}

forward TelpPetugas(playerid);
public TelpPetugas(playerid)
{
	if (gTelp[playerid] != 3) return 0;
	SendClientMessage(playerid, 0xFFFFFFFF, "{FFFF00}[Panggilan]{FFFFFF} Chief Of Police Renbork_Medez menerima panggilan Anda. Tersambung!");
	return Tersambung(playerid, "Renbork_Medez", "polisi di sini, ada apa?");
}

forward TelpDijawab(playerid);
public TelpDijawab(playerid)
{
	if (gTelp[playerid] != 3) return 0;
	SendClientMessage(playerid, 0xFFFFFFFF, "Renbork_Medez menjawab panggilan Anda");
	return Tersambung(playerid, "Renbork_Medez", "halo, siapa ini?");
}

Tersambung(playerid, const siapa[], const ucapan[])
{
	new b[144];
	gTelp[playerid] = 2;
	format(b, sizeof b, "[Telp] %s: %s", siapa, ucapan);
	SendClientMessage(playerid, 0xFFFF00FF, b);
	return 1;
}

forward SmsBalas(playerid);
public SmsBalas(playerid) return SendClientMessage(playerid, 0xFFFF00FF, "SMS: siap, aku meluncur ke sana | Pengirim: Renbork_Medez [no.1605]");

// true = perintah telepon
bool:PerintahHp(playerid, const cmd[])
{
	new b[144];
	if (!strcmp(cmd, "/hp")) BukaHp(playerid);
	else if (!strcmp(cmd, "/p"))
	{
		if (gTelp[playerid] != 1) return true;
		SendClientMessage(playerid, 0xFFFFFFFF, "Anda menjawab panggilan Ismael_Cienfuegos");
		Tersambung(playerid, "Ismael_Cienfuegos", "lagi di mana?");
	}
	else if (!strcmp(cmd, "/h"))
	{
		if (gTelp[playerid]) SendClientMessage(playerid, 0xFFFFFFFF, "Panggilan berakhir");
		gTelp[playerid] = 0;
	}
	else if (!strcmp(cmd, "/togphone"))
	{
		gMati[playerid] = !gMati[playerid];
		SendClientMessage(playerid, 0xFFFFFFFF, gMati[playerid] ? "Telepon terputus" : "Telepon aktif");
	}
	else if (!strcmp(cmd, "/ditelepon"))
	{
		gTelp[playerid] = 1;
		SendClientMessage(playerid, 0xFFFFFFFF, "Panggilan masuk | Nomor: 1070470 {ffff00}| Memohon Ismael_Cienfuegos");
		SendClientMessage(playerid, 0xFFFFFFFF, "Gunakan {32a44b}/p {FFFFFF}untuk menjawab atau {CECECE}/h {FFFFFF}untuk menolak panggilan");
	}
	else if (!strcmp(cmd, "/disms")) SendClientMessage(playerid, 0xFFFF00FF, "SMS: Halo, motornya masih dijual? | Pengirim: Joko_Santoso [no.5512]");
	else if (!strcmp(cmd, "/warga")) SendClientMessage(playerid, 0xFFFFFFFF, "{FFFF00}[Tantangan]{FFFFFF} Ismael_Cienfuegos [1] Memanggil polisi. Masuk /accept [1], untuk menerima tantangan!");
	else if (!strcmp(cmd, "/accept 1"))
	{
		SendClientMessage(playerid, 0xFFFFFFFF, "{FFFF00}[Panggilan]{FFFFFF} Anda berhasil menerima panggilan!");
		Tersambung(playerid, "Ismael_Cienfuegos", "tolong, ada perampokan di toko!");
	}
	else if (!strcmp(cmd, "/shareloc ", false, 10)) SendClientMessage(playerid, 0x00E5FFFF, "Lokasimu dikirim");
	else if (!strcmp(cmd, "/sms ", false, 5))
	{
		new i = 5;
		while (cmd[i] > ' ') i++;
		if (cmd[i] != ' ') return true;
		new no[16];
		strmid(no, cmd, 5, i, sizeof no);
		if (strcmp(no, "1605")) { SendClientMessage(playerid, 0xFF4D6DFF, "Ponsel ini di luar jangkauan"); return true; }
		format(b, sizeof b, "SMS: %s | Penerima: Renbork_Medez [no.%s]", cmd[i + 1], no);
		SendClientMessage(playerid, 0xFFFF00FF, b);
		SetTimerEx("SmsBalas", 3000, false, "i", playerid);
	}
	else return false;
	return true;
}

public OnPlayerSpawn(playerid)
{
	printf("[uji] spawn id=%d skin=%d", playerid, GetPlayerSkin(playerid));
	if (IsBot(playerid) || !gLogin[playerid]) return 1;
	SetCameraBehindPlayer(playerid);
	ResetPlayerMoney(playerid); GivePlayerMoney(playerid, 125000);
	SetPlayerWantedLevel(playerid, 3);
	SetPlayerArmour(playerid, 60.0); SetPlayerHealth(playerid, 90.0);
	SetPlayerTime(playerid, 12, 0);
	GivePlayerWeapon(playerid, WEAPON_M4, 200); GivePlayerWeapon(playerid, WEAPON_DEAGLE, 70);
	SetPlayerMapIcon(playerid, 1, 2520.0, -1670.0, 13.0, 55, 0, MAPICON_LOCAL);
	SetPlayerMapIcon(playerid, 2, 1500.0, -1600.0, 13.0, 30, 0, MAPICON_GLOBAL);
	GangZoneShowForPlayer(playerid, gZona, 0x00FF0055);
	SetPlayerCheckpoint(playerid, 2487.0, -1672.0, 12.4, 3.0);
	if (!gHitung[playerid]++) Hud(playerid);
	SendClientMessage(playerid, 0xFFFFFFFF, "Kamu masuk sebagai {00E5FF}Zayn_Benyek{FFFFFF}. Ketik {FFC93D}/bantuan{FFFFFF} untuk daftar perintah.");
	SendClientMessage(playerid, 0xC2A2DAAA, "* Zayn_Benyek melihat ke sekeliling Jalan Grove.");
	GameTextForPlayer(playerid, "~w~Selamat datang~n~~y~Zayn Benyek", 4000, 1);
	return 1;
}

public OnPlayerText(playerid, text[])
{
	printf("[uji] chat id=%d teks=%s", playerid, text);
	if (gTelp[playerid] == 2)
	{
		// di telepon: ucapan hanya sampai ke lawan bicara, dan dikirim balik sebagai baris [Telp]
		new b[144], n[MAX_PLAYER_NAME + 1];
		GetPlayerName(playerid, n, sizeof n);
		format(b, sizeof b, "[Telp] %s: %s", n, text);
		SendClientMessage(playerid, 0xFFFF00FF, b);
		return 0;
	}
	return 1;
}

Pindah(playerid, Float:x, Float:y, Float:z, Float:a, interior = 0)
{
	if (IsPlayerInAnyVehicle(playerid)) RemovePlayerFromVehicle(playerid);
	SetPlayerInterior(playerid, interior);
	SetPlayerPos(playerid, x, y, z);
	SetPlayerFacingAngle(playerid, a);
	SetCameraBehindPlayer(playerid);
}

public OnPlayerCommandText(playerid, cmdtext[])
{
	printf("[uji] perintah id=%d teks=%s", playerid, cmdtext);
	if (!strcmp(cmdtext, "/bantuan")) { SendClientMessage(playerid, 0xFFC93DFF, "Perintah: /dlg /toko /malam /siang /mati /nonton /mobil /heli /toko247 /pilih /pulang"); return 1; }
	if (!strcmp(cmdtext, "/dlg0")) return ShowPlayerDialog(playerid, D_COBA, DIALOG_STYLE_MSGBOX, "Pesan", "Satu baris saja.", "Oke", "Batal");
	if (!strcmp(cmdtext, "/dlg1")) return ShowPlayerDialog(playerid, D_COBA + 1, DIALOG_STYLE_INPUT, "Nomor telepon", "Masukkan nomor yang mau ditelepon:", "Telepon", "Batal");
	if (!strcmp(cmdtext, "/dlg2"))
	{
		new isi[600], baris[32];
		for (new i = 1; i <= 24; i++) { format(baris, sizeof baris, "%sBarang nomor %d", i > 1 ? "\n" : "", i); strcat(isi, baris); }
		return ShowPlayerDialog(playerid, D_COBA + 2, DIALOG_STYLE_LIST, "Tas ({FFC93D}24{FFFFFF} barang)", isi, "Pakai", "Tutup");
	}
	if (!strcmp(cmdtext, "/dlg4")) return ShowPlayerDialog(playerid, D_COBA + 4, DIALOG_STYLE_TABLIST, "Garasi", "Infernus\t{39E58C}Siap\tLantai 1\nNRG-500\t{FF4D6D}Rusak\tLantai 1\nMaverick\t{39E58C}Siap\tAtap", "Ambil", "Tutup");
	if (!strcmp(cmdtext, "/toko")) return ShowMenuForPlayer(gToko, playerid);
	if (!strcmp(cmdtext, "/malam")) return SetPlayerTime(playerid, 0, 30);
	if (!strcmp(cmdtext, "/siang")) return SetPlayerTime(playerid, 12, 0);
	if (!strcmp(cmdtext, "/mati")) return SetPlayerHealth(playerid, 0.0);
	if (!strcmp(cmdtext, "/nonton"))
	{
		new b = Bot("Bot_Satu");
		if (b == INVALID_PLAYER_ID) return SendClientMessage(playerid, -1, "Bot belum ada.");
		TogglePlayerSpectating(playerid, true);
		PlayerSpectatePlayer(playerid, b);
		SetTimerEx("Selesai", 9000, false, "i", playerid);
		return 1;
	}
	if (!strcmp(cmdtext, "/mobil")) { SetVehicleToRespawn(gMobil); return PutPlayerInVehicle(playerid, gMobil, 0); }
	if (!strcmp(cmdtext, "/heli")) { SetVehicleToRespawn(gHeli); return PutPlayerInVehicle(playerid, gHeli, 0); }
	if (!strcmp(cmdtext, "/turun")) return RemovePlayerFromVehicle(playerid);
	if (!strcmp(cmdtext, "/toko247")) { Pindah(playerid, -25.9, -185.9, 1003.6, 0.0, 17); return 1; }
	if (!strcmp(cmdtext, "/rumah")) { Pindah(playerid, 2496.0, -1692.1, 1014.8, 180.0, 3); return 1; }
	if (!strcmp(cmdtext, "/pulang")) { Pindah(playerid, 2495.3, -1687.4, 13.5, 0.0); return 1; }
	if (!strcmp(cmdtext, "/pusat")) { Pindah(playerid, 1481.0, -1750.0, 15.4, 0.0); return 1; }
	if (!strcmp(cmdtext, "/kabar")) { new b = Bot("Bot_Satu"); SendDeathMessage(b, playerid, WEAPON_M4); SendDeathMessage(INVALID_PLAYER_ID, playerid, WEAPON_COLLISION); return 1; }
	if (!strcmp(cmdtext, "/bubble")) { new b = Bot("Bot_Satu"); if (b != INVALID_PLAYER_ID) SetPlayerChatBubble(b, "* melambaikan tangan", 0xC2A2DAFF, 40.0, 9000); return 1; }
	if (!strcmp(cmdtext, "/pilih"))
	{
		static const model[] = {411, 299, 356};
		for (new i; i < 3; i++)
		{
			gPilih[playerid][i] = Gambar(playerid, 200.0 + 85.0 * float(i), 170.0, 80.0, 90.0, "_", TEXT_DRAW_FONT_MODEL_PREVIEW, model[i]);
			PlayerTextDrawSetSelectable(playerid, gPilih[playerid][i], true);
			PlayerTextDrawShow(playerid, gPilih[playerid][i]);
		}
		SelectTextDraw(playerid, 0x00E5FFFF);
		return 1;
	}
	if (!strcmp(cmdtext, "/radio")) return PlayAudioStreamForPlayer(playerid, "http://127.0.0.1:8088/radio.aac");
	if (!strcmp(cmdtext, "/lagu")) return PlayAudioStreamForPlayer(playerid, "http://127.0.0.1:8088/lagu.m4a");
	if (!strcmp(cmdtext, "/diam")) return StopAudioStreamForPlayer(playerid);
	if (PerintahHp(playerid, cmdtext)) return 1;
	if (!strcmp(cmdtext, "/beku")) { TogglePlayerControllable(playerid, false); SetTimerEx("Cair", 4000, false, "i", playerid); return 1; }
	return 0;
}

forward Cair(playerid);
public Cair(playerid) { TogglePlayerControllable(playerid, true); return 1; }

forward Selesai(playerid);
public Selesai(playerid)
{
	if (!IsPlayerConnected(playerid)) return 0;
	TogglePlayerSpectating(playerid, false);
	return 1;
}

public OnPlayerClickPlayerTextDraw(playerid, PlayerText:playertextid)
{
	printf("[uji] textdraw pemain id=%d td=%d", playerid, _:playertextid);
	if (KlikHp(playerid, playertextid)) return 1;
	for (new i; i < 3; i++) PlayerTextDrawDestroy(playerid, gPilih[playerid][i]);
	CancelSelectTextDraw(playerid);
	return 1;
}

public OnPlayerClickTextDraw(playerid, Text:clickedid)
{
	printf("[uji] textdraw id=%d td=%d", playerid, _:clickedid);
	if (clickedid == Text:INVALID_TEXT_DRAW && TutupHp(playerid)) return 1;
	return 0;
}

public OnPlayerSelectedMenuRow(playerid, row) { printf("[uji] menu id=%d baris=%d", playerid, row); return 1; }
public OnPlayerExitedMenu(playerid) { printf("[uji] menu id=%d ditutup", playerid); return 1; }
public OnPlayerEnterVehicle(playerid, vehicleid, ispassenger) { if (!IsBot(playerid)) printf("[uji] naik id=%d kendaraan=%d penumpang=%d", playerid, vehicleid, ispassenger); return 1; }
public OnPlayerExitVehicle(playerid, vehicleid) { if (!IsBot(playerid)) printf("[uji] turun id=%d kendaraan=%d", playerid, vehicleid); return 1; }
public OnPlayerStateChange(playerid, PLAYER_STATE:newstate, PLAYER_STATE:oldstate) { if (!IsBot(playerid)) printf("[uji] status id=%d %d ke %d", playerid, _:oldstate, _:newstate); return 1; }
public OnPlayerEnterCheckpoint(playerid) { printf("[uji] checkpoint id=%d", playerid); return 1; }
public OnPlayerPickUpPickup(playerid, pickupid) { if (!IsBot(playerid)) printf("[uji] pickup id=%d nomor=%d", playerid, pickupid); return 1; }
public OnPlayerDeath(playerid, killerid, WEAPON:reason) { printf("[uji] tewas id=%d pembunuh=%d sebab=%d", playerid, killerid, _:reason); return 1; }
public OnPlayerClickMap(playerid, Float:fX, Float:fY, Float:fZ) { printf("[uji] peta id=%d %.0f %.0f %.0f", playerid, fX, fY, fZ); return 1; }
public OnPlayerClickPlayer(playerid, clickedplayerid, CLICK_SOURCE:source) { printf("[uji] klik pemain id=%d ke %d", playerid, clickedplayerid); return 1; }

public OnPlayerWeaponShot(playerid, WEAPON:weaponid, BULLET_HIT_TYPE:hittype, hitid, Float:fX, Float:fY, Float:fZ)
{
	if (!IsBot(playerid)) printf("[uji] tembak id=%d senjata=%d jenis=%d kena=%d", playerid, _:weaponid, _:hittype, hitid);
	return 1;
}

public OnPlayerKeyStateChange(playerid, KEY:newkeys, KEY:oldkeys)
{
	if (!IsBot(playerid)) printf("[uji] tombol id=%d %d", playerid, _:newkeys);
	return 1;
}

public OnPlayerDisconnect(playerid, reason)
{
	printf("[uji] disconnect id=%d sebab=%d", playerid, reason);
	return 1;
}

public OnPlayerUpdate(playerid)
{
	static n[MAX_PLAYERS];
	if (IsBot(playerid) || ++n[playerid] % 60 != 1) return 1;
	new Float:x, Float:y, Float:z, Float:a, Float:h;
	GetPlayerPos(playerid, x, y, z); GetPlayerFacingAngle(playerid, a);
	new v = GetPlayerVehicleID(playerid);
	if (v) GetVehicleHealth(v, h);
	printf("[uji] posisi id=%d %.1f %.1f %.1f arah %.0f kendaraan %d (%.0f) interior %d", playerid, x, y, z, a, v, h, GetPlayerInterior(playerid));
	return 1;
}
