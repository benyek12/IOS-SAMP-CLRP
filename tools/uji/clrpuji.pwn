// Server tes untuk uji otomatis client iOS (.github/workflows/uji-simulator.yml).
// Alurnya dibuat seperti server roleplay: kamera kota, dialog kata sandi, pilih karakter, lalu spawn.
// Semua laporan client dicetak dengan awalan [uji] supaya bisa diperiksa sesudah tes.
#include <open.mp>

#define D_LOGIN   (1)
#define D_KARAKTER (2)
#define D_ATURAN  (3)
#define D_COBA    (10)

new const gSkin[] = {0, 105, 280, 12, 294, 299, 7, 9};
new gMobilBot, gMobil, gHeli, gZona, Menu:gToko, Text:gJudul, Text:gKotak;
new bool:gLogin[MAX_PLAYERS], gHitung[MAX_PLAYERS], PlayerText:gPilih[MAX_PLAYERS][3];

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
	for (new i; i < 3; i++) PlayerTextDrawDestroy(playerid, gPilih[playerid][i]);
	CancelSelectTextDraw(playerid);
	return 1;
}

public OnPlayerClickTextDraw(playerid, Text:clickedid)
{
	printf("[uji] textdraw id=%d td=%d", playerid, _:clickedid);
	return 1;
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
