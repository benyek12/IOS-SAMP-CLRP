// Jembatan Objective-C ke kode jaringan SA-MP C++ (Vendor/benyek-net, sama dengan client Android).
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, SampEventKind) {
    SampEventKindOther = 0,
    SampEventKindStatus,
    SampEventKindJoined,
    SampEventKindDialog,
    SampEventKindDialogHide,
    SampEventKindChat,
    SampEventKindGameText,
    SampEventKindSpawnInfo,
    SampEventKindSpawn,
    SampEventKindSetPos,
    SampEventKindSetHealth,
    SampEventKindSetArmour,
    SampEventKindMoney,
    SampEventKindDisconnected,
    SampEventKindScores,
    SampEventKindTextDrawShow,
    SampEventKindTextDrawHide,
    SampEventKindTextDrawText,
    SampEventKindTextDrawSelect,
    SampEventKindClassInfo,
    SampEventKindForceClass,
    SampEventKindDlInfo,
    SampEventKindSetTime,
    SampEventKindWanted,
    SampEventKindPlayerInfo,
    // ---- peta 2D ----
    SampEventKindSetInterior,
    SampEventKindCheckpoint,
    SampEventKindRaceCheckpoint,
    SampEventKindMapIcon,
    SampEventKindMapIconRemove,
    SampEventKindGangZone,
    SampEventKindPlayerIn,
    SampEventKindPlayerOut,
    SampEventKindRemoteSync,
    SampEventKindVehicleIn,
    SampEventKindVehicleOut,
    SampEventKindVehiclePos,
    SampEventKindPutInVehicle,
    SampEventKindRemoveFromVehicle,
    SampEventKindMarkers,
    SampEventKindSetFacing,
    SampEventKindSetSkin,
    // ---- kendaraan ----
    SampEventKindVehicleAngle,
    SampEventKindVehicleHealth,
    SampEventKindVehicleParams,
    // ---- objek server ----
    SampEventKindObjectCreate,
    SampEventKindObjectDestroy,
    SampEventKindObjectPos,
    SampEventKindObjectRot,
    SampEventKindObjectMove,
    SampEventKindObjectStop,
    SampEventKindObjectMaterial,
    SampEventKindRemoveBuilding,
    // ---- model custom 0.3.DL ----
    SampEventKindDlFileUrl,
    // ---- label 3D, pickup, nama, aktor ----
    SampEventKindPickupCreate,
    SampEventKindPickupDestroy,
    SampEventKindLabelShow,
    SampEventKindLabelHide,
    SampEventKindChatBubble,
    SampEventKindNameTags,
    SampEventKindNameTagShow,
    SampEventKindActorShow,
    SampEventKindActorHide,
    SampEventKindActorPos,
    SampEventKindActorAngle,
    // ---- animasi dan objek tempel ----
    SampEventKindAnimation,
    SampEventKindAnimationClear,
    SampEventKindAttachedObject,
    // ---- senjata ----
    SampEventKindWeapon,
    SampEventKindAmmo,
    SampEventKindBulletHitMe,
    SampEventKindRemoteShot,
    // ---- kendaraan lanjutan ----
    SampEventKindVehicleDamage,   // a = kendaraan, eventId = panel, style = pintu, b = lampu, color = ban
    SampEventKindVehicleLights,   // a = kendaraan, b = lampu (0/1/-1), eventId = sirene
    // ---- kamera, menonton, dan kendali pemain ----
    SampEventKindControllable,    // a = 1 bisa bergerak, 0 dibekukan
    SampEventKindSpectate,        // a = 1 mulai menonton, 0 berhenti
    SampEventKindSpecTarget,      // pos = posisi target, angle = arah hadap (-1 tidak ada)
    SampEventKindSpecSwitch,      // a = 1 pemain / 2 kendaraan, eventId = target
    SampEventKindCameraPos,       // pos
    SampEventKindCameraLookAt,    // pos, a = 1 halus / 2 langsung
    SampEventKindCameraInterp,    // a = 1 posisi kamera / 0 titik dilihat, pos = dari, target = ke, b = ms
    SampEventKindCameraBehind,
    SampEventKindCameraAttachObject, // a = id objek
    // ---- menu server (CreateMenu) ----
    SampEventKindMenuInit,        // a = id, b = kolom, title, pos, target = lebar kolom, button1/2 = judul kolom,
                                  // text = baris (\n) dan kolom (\t), ints = baris aktif
    SampEventKindMenuShow,        // a = id
    SampEventKindMenuHide,        // a = id
    // ---- suara & lain-lain ----
    SampEventKindAudioStream,     // text = alamat, pos, value = jarak, a = 1 pakai posisi
    SampEventKindAudioStop,
    SampEventKindPosFindZ,        // pos (z dicari dari tanah)
    SampEventKindDeathMessage,    // a = pembunuh (-1), b = korban, style = senjata, text = "nama\tnama\tRRGGBBAA\tRRGGBBAA"
    SampEventKindGameRestart,
    SampEventKindBulletHitCar,    // a = penembak, b = senjata, eventId = kendaraan
};

/// Material objek (SetObjectMaterial): ganti tekstur bagian ke-index dengan tekstur dari txd lain.
@interface SampObjMaterial : NSObject
@property (nonatomic) NSInteger type;   // 1 tekstur, 2 teks
@property (nonatomic) NSInteger index;
@property (nonatomic) NSInteger model;
@property (nonatomic, copy) NSString *txd;
@property (nonatomic, copy) NSString *texture;
@property (nonatomic) uint32_t color;   // ARGB, 0 = asli
@property (nonatomic, copy) NSString *text;
@property (nonatomic) uint32_t fontColor, backColor;  // ARGB
@property (nonatomic) NSInteger size, fontSize, bold, align;
@property (nonatomic, copy) NSString *font;
@end

@interface SampScoreRow : NSObject
@property (nonatomic) NSInteger playerId;
@property (nonatomic, copy) NSString *name;
@property (nonatomic) uint32_t color;  // RGBA
@property (nonatomic) NSInteger score;
@property (nonatomic) NSInteger ping;
@end

@interface SampTextDraw : NSObject
@property (nonatomic) NSInteger tdId;
@property (nonatomic) NSInteger flags;  // bit0 kotak, bit1-3 perataan, bit4 proporsional
@property (nonatomic) float letterX, letterY;
@property (nonatomic) uint32_t letterColor;  // RGBA
@property (nonatomic) float textX, textY;
@property (nonatomic) uint32_t boxColor;     // RGBA
@property (nonatomic) NSInteger shadow, outline;
@property (nonatomic) uint32_t backColor;    // RGBA
@property (nonatomic) NSInteger style;
@property (nonatomic) BOOL selectable;
@property (nonatomic) float x, y;
@property (nonatomic) NSInteger model;
@property (nonatomic, copy) NSString *text;
@end

@interface SampEventObj : NSObject
@property (nonatomic) SampEventKind kind;
@property (nonatomic) NSInteger rawType;
@property (nonatomic) NSInteger eventId;
/// RemoteSync jalan kaki: senjata di tangan (-1 = tidak ada data)
@property (nonatomic) NSInteger weapon;
@property (nonatomic) NSInteger special;   // jalan kaki: special action; sopir: bit0 sirene
@property (nonatomic) float carHp;         // sinkron sopir: darah kendaraan (-1 tidak ada)
@property (nonatomic) NSInteger style;
@property (nonatomic) NSInteger a;
@property (nonatomic) NSInteger b;
@property (nonatomic) uint32_t color;
@property (nonatomic) float value;
@property (nonatomic) float angle;
@property (nonatomic) float x, y, z;
/// target (RaceCheckpoint berikutnya, GangZone maks)
@property (nonatomic) float tx, ty, tz;
/// RemoteSync: rotasi seperti yang dikirim SA-MP (w, x, y, z; bentuk konjugat) dan kecepatan (satuan GTA per frame)
@property (nonatomic) float qw, qx, qy, qz;
@property (nonatomic) BOOL haveQuat;
@property (nonatomic) float vx, vy, vz;
/// Objek: rotasi Euler SA-MP (derajat)
@property (nonatomic) float rx, ry, rz;
/// ObjectCreate yang ditempel: rotasi tempel (derajat)
@property (nonatomic) float ex, ey, ez;
@property (nonatomic, copy) NSArray<SampObjMaterial *> *mats;
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *text;
@property (nonatomic, copy) NSString *button1;
@property (nonatomic, copy) NSString *button2;
@property (nonatomic, copy) NSArray<SampScoreRow *> *rows;
@property (nonatomic, copy) NSArray<NSNumber *> *ints;
@property (nonatomic, strong, nullable) SampTextDraw *textDraw;
@end

@interface SampServerInfo : NSObject
@property (nonatomic) BOOL ok;
@property (nonatomic) NSInteger pingMs;
@property (nonatomic) BOOL passworded;
@property (nonatomic) NSInteger players;
@property (nonatomic) NSInteger maxPlayers;
@property (nonatomic, copy) NSString *hostname;
@property (nonatomic, copy) NSString *gamemode;
@property (nonatomic, copy) NSString *language;
@end

@interface SampBridge : NSObject

- (void)startWithHost:(NSString *)host
                 port:(NSInteger)port
             nickname:(NSString *)nickname
             password:(NSString *)password
           pcIdentity:(BOOL)pcIdentity
               pcAuto:(BOOL)pcAuto
             pcSerial:(NSString *)pcSerial
             dlModels:(BOOL)dlModels
             dlPrefer:(BOOL)dlPrefer;
- (void)stop;
/// Model custom 0.3.DL: berkas (jenis 1 dff, 2 txd) dengan crc ini sudah ada di HP.
+ (void)dlMarkHave:(uint32_t)crc kind:(NSInteger)kind;
/// Berkas model custom (id dari server). NO kalau server tidak mengirim model itu.
+ (BOOL)dlFilesForModel:(NSInteger)model dff:(uint32_t * _Nullable)dff txd:(uint32_t * _Nullable)txd base:(NSInteger * _Nullable)base;
@property (nonatomic, readonly) BOOL running;
@property (nonatomic, readonly) BOOL joined;
@property (nonatomic, readonly) NSInteger playerId;
@property (nonatomic, readonly) NSInteger classCount;

/// Semua kejadian yang menunggu (aman dipanggil dari thread utama).
- (NSArray<SampEventObj *> *)pollEvents;
/// Baris log jaringan yang menunggu.
- (NSArray<NSString *> *)pollLogs;

- (void)dialogResponse:(NSInteger)dialogId button1:(BOOL)button1 listItem:(NSInteger)listItem text:(NSString *)text;
- (void)sendChat:(NSString *)text;
- (void)requestClass:(NSInteger)classId;
- (void)requestSpawn;
- (void)notifySpawned;
- (void)spawnNow;
- (void)requestScores;
- (void)clickTextDraw:(NSInteger)tdId;
- (void)pressKeys:(NSInteger)keys extra:(NSInteger)extra;
/// Menu server: pilih baris / tutup.
- (void)menuSelect:(NSInteger)row;
- (void)menuQuit;
/// Interior GTA sudah berganti (OnPlayerInteriorChange, dipakai GetPlayerInterior di server).
- (void)interiorChanged:(NSInteger)interior;
/// Uang yang tampil di layar, dilaporkan ke server (GetPlayerMoney).
- (void)updateMoney:(NSInteger)money;
/// OnPlayerClickPlayer (ketuk nama di daftar pemain).
- (void)clickPlayer:(NSInteger)playerId;
/// Posisi kamera saat menonton (sinkron penonton). valid = NO: pakai posisi target.
- (void)spectatorCameraX:(float)x y:(float)y z:(float)z valid:(BOOL)valid;
/// Tanda peta (OnPlayerClickMap).
- (void)clickMapX:(float)x y:(float)y z:(float)z;
/// Posisi diam pemain (berdiri di titik spawn / SetPlayerPos terakhir).
- (void)updateFootX:(float)x y:(float)y z:(float)z angle:(float)angle health:(NSInteger)health armour:(NSInteger)armour;
/// Posisi dari pemain yang berjalan di dunia 3D: kecepatan (satuan GTA per frame), tombol, dan analog.
- (void)moveFootX:(float)x y:(float)y z:(float)z angle:(float)angle health:(NSInteger)health armour:(NSInteger)armour
               vx:(float)vx vy:(float)vy vz:(float)vz keys:(NSInteger)keys upDown:(NSInteger)upDown leftRight:(NSInteger)leftRight;

/// Pemain di kendaraan (sopir atau penumpang). Rotasi diberikan dalam bentuk biasa (w, x, y, z);
/// jembatan mengubahnya ke bentuk konjugat yang dipakai SA-MP.
- (void)driveCar:(NSInteger)vehicleId seat:(NSInteger)seat x:(float)x y:(float)y z:(float)z
              qw:(float)qw qx:(float)qx qy:(float)qy qz:(float)qz
              vx:(float)vx vy:(float)vy vz:(float)vz carHealth:(float)carHealth
          health:(NSInteger)health armour:(NSInteger)armour keys:(NSInteger)keys upDown:(NSInteger)upDown leftRight:(NSInteger)leftRight;
/// Naik (OnPlayerEnterVehicle) / turun (OnPlayerExitVehicle).
- (void)enterVehicle:(NSInteger)vehicleId passenger:(BOOL)passenger;
- (void)exitVehicle:(NSInteger)vehicleId;
/// Kendaraan meledak (OnVehicleDeath).
- (void)vehicleDestroyed:(NSInteger)vehicleId;
/// OnPlayerPickUpPickup: pemain menyentuh pickup.
- (void)pickUpPickup:(NSInteger)pickupId;
/// Senjata di tangan untuk sinkron jalan kaki dan kendaraan.
@property (nonatomic) NSInteger weapon;
/// Sinkron tembakan: hitType 0 tidak kena, 1 pemain. offset = titik kena relatif ke pemain yang kena.
- (void)shootHitType:(NSInteger)hitType hitId:(NSInteger)hitId
             originX:(float)ox y:(float)oy z:(float)oz hitX:(float)hx y:(float)hy z:(float)hz
             offsetX:(float)fx y:(float)fy z:(float)fz weapon:(NSInteger)weapon;
/// OnPlayerGiveDamage / OnPlayerTakeDamage.
- (void)damagePlayer:(NSInteger)playerId amount:(float)amount weapon:(NSInteger)weapon bodypart:(NSInteger)bodypart taking:(BOOL)taking;
/// Arah bidikan kamera (sinkron bidik).
- (void)aimFrontX:(float)fx y:(float)fy z:(float)fz posX:(float)px y:(float)py z:(float)pz aimZ:(float)aimZ;
/// OnPlayerDeath.
- (void)sendDeathReason:(NSInteger)reason killer:(NSInteger)killer;
/// Dimasukkan/dikeluarkan server (PutPlayerInVehicle / RemovePlayerFromVehicle): ganti jenis sinkron tanpa RPC.
/// seat < 0 = kembali jalan kaki.
- (void)setInVehicle:(NSInteger)vehicleId seat:(NSInteger)seat;

+ (SampServerInfo *)queryHost:(NSString *)host port:(NSInteger)port timeoutMs:(NSInteger)timeoutMs;
+ (NSInteger)customModelCount;

@end

NS_ASSUME_NONNULL_END
