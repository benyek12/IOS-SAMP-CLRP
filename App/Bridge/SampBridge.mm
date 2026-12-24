#import "SampBridge.h"

#include <algorithm>
#include <cmath>
#include <deque>
#include <memory>
#include <mutex>
#include <string>

#include "net/samp_client.h"
#include "samp_query.h"

extern "C" int benyekDlCount();
extern "C" void benyekDlMarkHave(uint32_t crc, int kind);
extern "C" int benyekDlHave(uint32_t crc, int kind);
extern "C" int benyekDlFiles(int custom, uint32_t *dff, uint32_t *txd, int *base);

using benyek::net::SampClient;
using benyek::net::SampEvent;

static NSString *NS(const std::string &s) {
    if (s.empty()) return @"";
    NSString *r = [[NSString alloc] initWithBytes:s.data() length:s.size() encoding:NSWindowsCP1252StringEncoding];
    if (!r) r = [[NSString alloc] initWithBytes:s.data() length:s.size() encoding:NSISOLatin1StringEncoding];
    return r ?: @"";
}

static std::string CP(NSString *s) {
    if (s.length == 0) return {};
    NSData *d = [s dataUsingEncoding:NSWindowsCP1252StringEncoding allowLossyConversion:YES];
    return std::string(static_cast<const char *>(d.bytes), d.length);
}

static SampEventKind kindOf(SampEvent::Type t) {
    using T = SampEvent::Type;
    switch (t) {
        case T::Status: return SampEventKindStatus;
        case T::Joined: return SampEventKindJoined;
        case T::Dialog: return SampEventKindDialog;
        case T::DialogHide: return SampEventKindDialogHide;
        case T::Chat: return SampEventKindChat;
        case T::GameText: return SampEventKindGameText;
        case T::SpawnInfo: return SampEventKindSpawnInfo;
        case T::Spawn: return SampEventKindSpawn;
        case T::SetPos: return SampEventKindSetPos;
        case T::SetHealth: return SampEventKindSetHealth;
        case T::SetArmour: return SampEventKindSetArmour;
        case T::Money: return SampEventKindMoney;
        case T::Disconnected: return SampEventKindDisconnected;
        case T::Scores: return SampEventKindScores;
        case T::TextDrawShow: return SampEventKindTextDrawShow;
        case T::TextDrawHide: return SampEventKindTextDrawHide;
        case T::TextDrawText: return SampEventKindTextDrawText;
        case T::TextDrawSelect: return SampEventKindTextDrawSelect;
        case T::ClassInfo: return SampEventKindClassInfo;
        case T::ForceClass: return SampEventKindForceClass;
        case T::DlInfo: return SampEventKindDlInfo;
        case T::SetTime: return SampEventKindSetTime;
        case T::Wanted: return SampEventKindWanted;
        case T::PlayerInfo: return SampEventKindPlayerInfo;
        case T::SetInterior: return SampEventKindSetInterior;
        case T::Checkpoint: return SampEventKindCheckpoint;
        case T::RaceCheckpoint: return SampEventKindRaceCheckpoint;
        case T::MapIcon: return SampEventKindMapIcon;
        case T::MapIconRemove: return SampEventKindMapIconRemove;
        case T::GangZone: return SampEventKindGangZone;
        case T::PlayerIn: return SampEventKindPlayerIn;
        case T::PlayerOut: return SampEventKindPlayerOut;
        case T::RemoteSync: return SampEventKindRemoteSync;
        case T::VehicleIn: return SampEventKindVehicleIn;
        case T::VehicleOut: return SampEventKindVehicleOut;
        case T::VehiclePos: return SampEventKindVehiclePos;
        case T::PutInVehicle: return SampEventKindPutInVehicle;
        case T::RemoveFromVehicle: return SampEventKindRemoveFromVehicle;
        case T::VehicleAngle: return SampEventKindVehicleAngle;
        case T::VehicleHealth: return SampEventKindVehicleHealth;
        case T::VehicleParams: return SampEventKindVehicleParams;
        case T::Markers: return SampEventKindMarkers;
        case T::SetFacing: return SampEventKindSetFacing;
        case T::SetSkin: return SampEventKindSetSkin;
        case T::ObjectCreate: return SampEventKindObjectCreate;
        case T::ObjectDestroy: return SampEventKindObjectDestroy;
        case T::ObjectPos: return SampEventKindObjectPos;
        case T::ObjectRot: return SampEventKindObjectRot;
        case T::ObjectMove: return SampEventKindObjectMove;
        case T::ObjectStop: return SampEventKindObjectStop;
        case T::ObjectMaterial: return SampEventKindObjectMaterial;
        case T::RemoveBuilding: return SampEventKindRemoveBuilding;
        case T::DlFileUrl: return SampEventKindDlFileUrl;
        case T::PickupCreate: return SampEventKindPickupCreate;
        case T::PickupDestroy: return SampEventKindPickupDestroy;
        case T::LabelShow: return SampEventKindLabelShow;
        case T::LabelHide: return SampEventKindLabelHide;
        case T::ChatBubble: return SampEventKindChatBubble;
        case T::NameTags: return SampEventKindNameTags;
        case T::NameTagShow: return SampEventKindNameTagShow;
        case T::ActorShow: return SampEventKindActorShow;
        case T::ActorHide: return SampEventKindActorHide;
        case T::ActorPos: return SampEventKindActorPos;
        case T::ActorAngle: return SampEventKindActorAngle;
        case T::Animation: return SampEventKindAnimation;
        case T::AnimationClear: return SampEventKindAnimationClear;
        case T::AttachedObject: return SampEventKindAttachedObject;
        case T::Weapon: return SampEventKindWeapon;
        case T::Ammo: return SampEventKindAmmo;
        case T::BulletHitMe: return SampEventKindBulletHitMe;
        case T::RemoteShot: return SampEventKindRemoteShot;
        case T::VehicleDamage: return SampEventKindVehicleDamage;
        case T::VehicleLights: return SampEventKindVehicleLights;
        case T::Controllable: return SampEventKindControllable;
        case T::Spectate: return SampEventKindSpectate;
        case T::SpecTarget: return SampEventKindSpecTarget;
        case T::SpecSwitch: return SampEventKindSpecSwitch;
        case T::CameraPos: return SampEventKindCameraPos;
        case T::CameraLookAt: return SampEventKindCameraLookAt;
        case T::CameraInterp: return SampEventKindCameraInterp;
        case T::CameraBehind: return SampEventKindCameraBehind;
        case T::CameraAttachObject: return SampEventKindCameraAttachObject;
        case T::MenuInit: return SampEventKindMenuInit;
        case T::MenuShow: return SampEventKindMenuShow;
        case T::MenuHide: return SampEventKindMenuHide;
        case T::AudioStream: return SampEventKindAudioStream;
        case T::AudioStop: return SampEventKindAudioStop;
        case T::PosFindZ: return SampEventKindPosFindZ;
        case T::DeathMessage: return SampEventKindDeathMessage;
        case T::GameRestart: return SampEventKindGameRestart;
        case T::BulletHitCar: return SampEventKindBulletHitCar;
        default: return SampEventKindOther;
    }
}

@implementation SampScoreRow
@end
@implementation SampTextDraw
@end
@implementation SampObjMaterial
@end
@implementation SampEventObj
@end
@implementation SampServerInfo
@end

@implementation SampBridge {
    std::unique_ptr<SampClient> _client;
    std::mutex _logMx;
    std::deque<std::string> _logs;
}

- (void)dealloc {
    [self stop];
}

- (void)startWithHost:(NSString *)host
                 port:(NSInteger)port
             nickname:(NSString *)nickname
             password:(NSString *)password
           pcIdentity:(BOOL)pcIdentity
               pcAuto:(BOOL)pcAuto
             pcSerial:(NSString *)pcSerial
             dlModels:(BOOL)dlModels
             dlPrefer:(BOOL)dlPrefer {
    [self stop];
    _client = std::make_unique<SampClient>();
    std::mutex *mx = &_logMx;
    std::deque<std::string> *logs = &_logs;
    _client->setLog([mx, logs](const std::string &s) {
        std::lock_guard<std::mutex> l(*mx);
        logs->push_back(s);
        while (logs->size() > 400) logs->pop_front();
    });
    // Model custom 0.3.DL: dlPrefer = masuk sebagai 0.3.DL dulu (server 0.3.7 biasa menolak, lalu disambung
    // ulang sebagai 0.3.7), berkas yang belum ada di HP diminta alamatnya lalu diunduh aplikasi.
    _client->setDlDownload(dlModels, dlPrefer, [](uint32_t crc, int kind) { return benyekDlHave(crc, kind) != 0; });
    // Serial gaya PC: langsung dipakai (pcIdentity), atau hanya kalau server menolak client HP (pcAuto).
    _client->setPcIdentity(pcIdentity, pcAuto, CP(pcSerial));
    _client->setVoiceMic(false);
    _client->start(CP(host), static_cast<uint16_t>(port), CP(nickname), CP(password));
}

- (void)stop {
    if (_client) {
        _client->stop();
        _client.reset();
    }
}

- (BOOL)running { return _client && _client->running(); }
- (BOOL)joined { return _client && _client->joined(); }
- (NSInteger)playerId { return _client ? _client->playerId() : -1; }
- (NSInteger)classCount { return _client ? _client->classCount() : 0; }

- (NSArray<SampEventObj *> *)pollEvents {
    NSMutableArray *out = [NSMutableArray array];
    if (!_client) return out;
    SampEvent ev;
    int guard = 0;
    while (guard++ < 2000 && _client->poll(ev)) {
        SampEventObj *o = [SampEventObj new];
        o.kind = kindOf(ev.type);
        o.rawType = static_cast<NSInteger>(ev.type);
        o.eventId = ev.id;
        o.weapon = ev.weapon;
        o.special = ev.special;
        o.carHp = ev.carHp;
        o.style = ev.style;
        o.a = ev.a;
        o.b = ev.b;
        o.color = ev.color;
        o.value = ev.value;
        o.angle = ev.angle;
        o.x = ev.pos.x;
        o.y = ev.pos.y;
        o.z = ev.pos.z;
        o.tx = ev.target.x;
        o.ty = ev.target.y;
        o.tz = ev.target.z;
        o.qw = ev.quat[0];
        o.qx = ev.quat[1];
        o.qy = ev.quat[2];
        o.qz = ev.quat[3];
        o.haveQuat = ev.haveQuat;
        o.vx = ev.vel.x;
        o.vy = ev.vel.y;
        o.vz = ev.vel.z;
        o.rx = ev.rot.x;
        o.ry = ev.rot.y;
        o.rz = ev.rot.z;
        o.ex = ev.extra.x;
        o.ey = ev.extra.y;
        o.ez = ev.extra.z;
        if (!ev.mats.empty()) {
            NSMutableArray *mats = [NSMutableArray arrayWithCapacity:ev.mats.size()];
            for (const auto &m : ev.mats) {
                SampObjMaterial *om = [SampObjMaterial new];
                om.type = m.type;
                om.index = m.index;
                om.model = m.model;
                om.txd = NS(m.txd);
                om.texture = NS(m.texture);
                om.color = m.color;
                om.text = NS(m.text);
                om.fontColor = m.fontColor;
                om.backColor = m.backColor;
                om.size = m.size;
                om.fontSize = m.fontSize;
                om.bold = m.bold;
                om.align = m.align;
                om.font = NS(m.font);
                [mats addObject:om];
            }
            o.mats = mats;
        } else {
            o.mats = @[];
        }
        o.title = NS(ev.title);
        o.text = NS(ev.text);
        o.button1 = NS(ev.button1);
        o.button2 = NS(ev.button2);
        NSMutableArray *rows = [NSMutableArray arrayWithCapacity:ev.rows.size()];
        for (const auto &r : ev.rows) {
            SampScoreRow *row = [SampScoreRow new];
            row.playerId = r.id;
            row.name = NS(r.name);
            row.color = r.color;
            row.score = r.score;
            row.ping = r.ping;
            [rows addObject:row];
        }
        o.rows = rows;
        NSMutableArray<NSNumber *> *ints = [NSMutableArray arrayWithCapacity:ev.ints.size()];
        for (int v : ev.ints) [ints addObject:@(v)];
        o.ints = ints;
        if (ev.type == SampEvent::Type::TextDrawShow) {
            const auto &t = ev.td;
            SampTextDraw *td = [SampTextDraw new];
            td.tdId = t.id;
            td.flags = t.flags;
            td.letterX = t.letterX;
            td.letterY = t.letterY;
            td.letterColor = t.letterColor;
            td.textX = t.textX;
            td.textY = t.textY;
            td.boxColor = t.boxColor;
            td.shadow = t.shadow;
            td.outline = t.outline;
            td.backColor = t.backColor;
            td.style = t.style;
            td.selectable = t.selectable != 0;
            td.x = t.x;
            td.y = t.y;
            td.model = t.model;
            td.text = NS(t.text);
            o.textDraw = td;
        }
        [out addObject:o];
    }
    return out;
}

- (NSArray<NSString *> *)pollLogs {
    std::deque<std::string> take;
    {
        std::lock_guard<std::mutex> l(_logMx);
        take.swap(_logs);
    }
    NSMutableArray *out = [NSMutableArray arrayWithCapacity:take.size()];
    for (const auto &s : take) [out addObject:NS(s)];
    return out;
}

- (void)dialogResponse:(NSInteger)dialogId button1:(BOOL)button1 listItem:(NSInteger)listItem text:(NSString *)text {
    if (_client) _client->dialogResponse(static_cast<int>(dialogId), button1, static_cast<int>(listItem), CP(text));
}

- (void)sendChat:(NSString *)text {
    if (_client && text.length > 0) _client->sendChat(CP(text));
}

- (void)clickMapX:(float)x y:(float)y z:(float)z {
    if (_client) _client->clickMap(benyek::net::Vec3{x, y, z});
}

- (void)requestClass:(NSInteger)classId {
    if (_client) _client->requestClass(static_cast<int>(classId));
}
- (void)requestSpawn {
    if (_client) _client->requestSpawn();
}
- (void)notifySpawned {
    if (_client) _client->notifySpawned();
}
- (void)spawnNow {
    if (_client) _client->spawnNow();
}
- (void)requestScores {
    if (_client) _client->requestScores();
}
- (void)clickTextDraw:(NSInteger)tdId {
    if (_client) _client->clickTextDraw(static_cast<int>(tdId));
}
- (void)pressKeys:(NSInteger)keys extra:(NSInteger)extra {
    if (_client) _client->pressKey(static_cast<uint16_t>(keys), static_cast<uint8_t>(extra), 250);
}

- (void)menuSelect:(NSInteger)row {
    if (_client && row >= 0) _client->menuSelect(static_cast<int>(row));
}

- (void)menuQuit {
    if (_client) _client->menuQuit();
}

- (void)interiorChanged:(NSInteger)interior {
    if (_client && interior >= 0 && interior < 256) _client->interiorChanged(static_cast<int>(interior));
}

- (void)updateMoney:(NSInteger)money {
    if (_client) _client->updateStats(static_cast<int32_t>(money), 0);
}

- (void)clickPlayer:(NSInteger)playerId {
    if (_client && playerId >= 0) _client->clickPlayer(static_cast<int>(playerId));
}

- (void)spectatorCameraX:(float)x y:(float)y z:(float)z valid:(BOOL)valid {
    if (_client) _client->setSpectatorCamera(benyek::net::Vec3{x, y, z}, valid);
}

- (void)updateFootX:(float)x y:(float)y z:(float)z angle:(float)angle health:(NSInteger)health armour:(NSInteger)armour {
    if (!_client) return;
    benyek::net::FootState s;
    s.pos = {x, y, z};
    // arah hadap (derajat) -> quaternion putaran sumbu Z
    const float rad = angle * static_cast<float>(M_PI) / 180.0f;
    s.quat[0] = std::cos(rad / 2.0f);
    s.quat[1] = 0;
    s.quat[2] = 0;
    s.quat[3] = -std::sin(rad / 2.0f);  // SA-MP memakai konjugat rotasi (lihat headingFromQuat)
    s.health = static_cast<uint8_t>(std::max<NSInteger>(0, std::min<NSInteger>(255, health)));
    s.armour = static_cast<uint8_t>(std::max<NSInteger>(0, std::min<NSInteger>(255, armour)));
    s.weapon = static_cast<uint8_t>(std::max<NSInteger>(0, std::min<NSInteger>(46, _weapon)));
    _client->updateFoot(s);
}

- (void)moveFootX:(float)x y:(float)y z:(float)z angle:(float)angle health:(NSInteger)health armour:(NSInteger)armour
               vx:(float)vx vy:(float)vy vz:(float)vz keys:(NSInteger)keys upDown:(NSInteger)upDown leftRight:(NSInteger)leftRight {
    if (!_client) return;
    benyek::net::FootState s;
    s.pos = {x, y, z};
    const float rad = angle * static_cast<float>(M_PI) / 180.0f;
    s.quat[0] = std::cos(rad / 2.0f);
    s.quat[1] = 0;
    s.quat[2] = 0;
    s.quat[3] = -std::sin(rad / 2.0f);  // SA-MP memakai konjugat rotasi (lihat headingFromQuat)
    s.velocity = {vx, vy, vz};
    s.keys = static_cast<uint16_t>(keys & 0xFFFF);
    s.upDown = static_cast<uint16_t>(static_cast<int16_t>(upDown));
    s.leftRight = static_cast<uint16_t>(static_cast<int16_t>(leftRight));
    s.health = static_cast<uint8_t>(std::max<NSInteger>(0, std::min<NSInteger>(255, health)));
    s.armour = static_cast<uint8_t>(std::max<NSInteger>(0, std::min<NSInteger>(255, armour)));
    s.weapon = static_cast<uint8_t>(std::max<NSInteger>(0, std::min<NSInteger>(46, _weapon)));
    _client->updateFoot(s);
}

- (void)driveCar:(NSInteger)vehicleId seat:(NSInteger)seat x:(float)x y:(float)y z:(float)z
              qw:(float)qw qx:(float)qx qy:(float)qy qz:(float)qz
              vx:(float)vx vy:(float)vy vz:(float)vz carHealth:(float)carHealth
          health:(NSInteger)health armour:(NSInteger)armour keys:(NSInteger)keys upDown:(NSInteger)upDown leftRight:(NSInteger)leftRight {
    if (!_client || vehicleId < 0) return;
    benyek::net::CarState s;
    s.vehicleId = static_cast<uint16_t>(vehicleId);
    s.seat = static_cast<uint8_t>(std::max<NSInteger>(0, std::min<NSInteger>(7, seat)));
    s.pos = {x, y, z};
    // konjugat: begitulah SA-MP menyimpan rotasi kendaraan
    s.quat[0] = qw;
    s.quat[1] = -qx;
    s.quat[2] = -qy;
    s.quat[3] = -qz;
    s.velocity = {vx, vy, vz};
    s.carHealth = carHealth;
    s.keys = static_cast<uint16_t>(keys & 0xFFFF);
    s.upDown = static_cast<uint16_t>(static_cast<int16_t>(upDown));
    s.leftRight = static_cast<uint16_t>(static_cast<int16_t>(leftRight));
    s.health = static_cast<uint8_t>(std::max<NSInteger>(0, std::min<NSInteger>(255, health)));
    s.armour = static_cast<uint8_t>(std::max<NSInteger>(0, std::min<NSInteger>(255, armour)));
    s.weapon = static_cast<uint8_t>(std::max<NSInteger>(0, std::min<NSInteger>(46, _weapon)));
    _client->updateCar(s);
}

- (void)enterVehicle:(NSInteger)vehicleId passenger:(BOOL)passenger {
    if (_client && vehicleId >= 0) _client->enterVehicle(static_cast<uint16_t>(vehicleId), passenger);
}

- (void)exitVehicle:(NSInteger)vehicleId {
    if (_client && vehicleId >= 0) _client->exitVehicle(static_cast<uint16_t>(vehicleId));
}

- (void)shootHitType:(NSInteger)hitType hitId:(NSInteger)hitId
             originX:(float)ox y:(float)oy z:(float)oz hitX:(float)hx y:(float)hy z:(float)hz
             offsetX:(float)fx y:(float)fy z:(float)fz weapon:(NSInteger)weapon {
    if (!_client) return;
    _client->sendBulletSync(static_cast<uint8_t>(hitType), static_cast<uint16_t>(hitId < 0 ? 0xFFFF : hitId),
                            {ox, oy, oz}, {hx, hy, hz}, {fx, fy, fz}, static_cast<uint8_t>(weapon));
}

- (void)damagePlayer:(NSInteger)playerId amount:(float)amount weapon:(NSInteger)weapon bodypart:(NSInteger)bodypart taking:(BOOL)taking {
    if (_client) _client->giveTakeDamage(taking, static_cast<int>(playerId), amount, static_cast<int>(weapon), static_cast<int>(bodypart));
}

- (void)aimFrontX:(float)fx y:(float)fy z:(float)fz posX:(float)px y:(float)py z:(float)pz aimZ:(float)aimZ {
    if (_client) _client->sendAimSync(53, {fx, fy, fz}, {px, py, pz}, aimZ, 0);
}

- (void)sendDeathReason:(NSInteger)reason killer:(NSInteger)killer {
    if (_client) _client->sendDeath(static_cast<uint8_t>(reason), static_cast<uint16_t>(killer < 0 ? 0xFFFF : killer));
}

- (void)vehicleDestroyed:(NSInteger)vehicleId {
    if (_client && vehicleId >= 0) _client->vehicleDestroyed(static_cast<int>(vehicleId));
}

- (void)pickUpPickup:(NSInteger)pickupId {
    if (_client && pickupId >= 0) _client->pickUpPickup(static_cast<int>(pickupId));
}

- (void)setInVehicle:(NSInteger)vehicleId seat:(NSInteger)seat {
    if (_client) _client->setInVehicle(vehicleId < 0 ? 0 : static_cast<uint16_t>(vehicleId), static_cast<int>(vehicleId < 0 ? -1 : seat));
}

+ (SampServerInfo *)queryHost:(NSString *)host port:(NSInteger)port timeoutMs:(NSInteger)timeoutMs {
    auto q = benyek::ios::queryServer(CP(host), static_cast<uint16_t>(port), static_cast<int>(timeoutMs));
    SampServerInfo *i = [SampServerInfo new];
    i.ok = q.ok;
    i.pingMs = q.pingMs;
    i.passworded = q.passworded;
    i.players = q.players;
    i.maxPlayers = q.maxPlayers;
    i.hostname = NS(q.hostname);
    i.gamemode = NS(q.gamemode);
    i.language = NS(q.language);
    return i;
}

+ (NSInteger)customModelCount {
    return benyekDlCount();
}

+ (void)dlMarkHave:(uint32_t)crc kind:(NSInteger)kind {
    benyekDlMarkHave(crc, static_cast<int>(kind));
}

+ (BOOL)dlFilesForModel:(NSInteger)model dff:(uint32_t * _Nullable)dff txd:(uint32_t * _Nullable)txd base:(NSInteger * _Nullable)base {
    uint32_t d = 0, t = 0;
    int b = 0;
    if (!benyekDlFiles(static_cast<int>(model), &d, &t, &b)) return NO;
    if (dff) *dff = d;
    if (txd) *txd = t;
    if (base) *base = b;
    return YES;
}

@end
