import SwiftUI
import UIKit
import simd

struct ChatLine: Identifiable {
    let id = UUID()
    let text: AttributedString
    var plain: String = ""
    let time: Date
}

struct DialogState: Identifiable, Equatable {
    var id: Int
    var style: Int
    var title: String
    var body: String
    var button1: String
    var button2: String
}

struct GameTextState: Equatable {
    var text: String
    var style: Int
    var until: Date
}

struct ScoreRow: Identifiable {
    var id: Int
    var name: String
    var color: UInt32
    var score: Int
    var ping: Int
}

/// Sesi bermain: memanggil SampBridge, menampung chat, dialog, textdraw, dan status pemain.
@MainActor
final class SampSession: ObservableObject {
    enum Phase: Equatable { case idle, connecting, joined, spawned, disconnected(String) }

    @Published var phase: Phase = .idle
    @Published var server: ServerEntry = .cityLights
    @Published var chat: [ChatLine] = []
    @Published var dialog: DialogState?
    @Published var textDraws: [Int: SampTextDraw] = [:]
    @Published var tdSelectColor: UInt32? = nil
    @Published var gameTexts: [Int: GameTextState] = [:]
    @Published var classSelect = false
    @Published var classIndex = 0
    @Published var scores: [ScoreRow] = []
    @Published var health: Int = 100
    @Published var armour: Int = 0
    private var dead = false
    private var spawnPos: (x: Float, y: Float, z: Float, angle: Float)?
    @Published var money: Int = 0
    @Published var wanted: Int = 0
    @Published var hour: Int = 12
    @Published var minute: Int = 0
    @Published var paused = false
    @Published var logs: [String] = []
    @Published var dlModels = 0
    private var dlExpected = 0

    let bridge = SampBridge()
    let map = MapLive()
    private var timer: Timer?
    private var tick = 0
    private var pos = (x: Float(0), y: Float(0), z: Float(0), angle: Float(0))
    private var hasPos = false
    private var lastLocalMove = Date.distantPast
    var maxChat = 100

    var active: Bool {
        switch phase {
        case .connecting, .joined, .spawned: return true
        default: return false
        }
    }

    func connect(server: ServerEntry, nickname: String, password: String = "", pcIdentity: Bool) {
        disconnect(silent: true)
        self.server = server
        chat.removeAll(); textDraws.removeAll(); gameTexts.removeAll(); scores.removeAll()
        dialog = nil; tdSelectColor = nil; classSelect = false; hasPos = false
        map.reset()
        PedLive.shared.reset()
        LabelLive.shared.reset()
        WeaponLive.shared.reset()
        dead = false
        let b = bridge
        LabelLive.shared.onPickup = { id in b.pickUpPickup(id) }
        VehicleLive.shared.reset()
        VehicleLive.shared.onExplode = { [weak self] id, inside in
            guard let self, self.phase == .spawned else { return }
            self.bridge.vehicleDestroyed(id)
            if inside {
                self.health = 0
                self.die(killer: 65535, reason: 51)
            }
        }
        ObjectLive.shared.reset()
        health = 100; armour = 0; money = 0; wanted = 0
        setUpLua()
        phase = .connecting
        addChat("{00E5FF}Menyambung ke \(server.title) (\(server.key))...")
        let dl = UserDefaults.standard.object(forKey: "dl_models") as? Bool ?? true
        dlExpected = 0
        DLStore.shared.resetCounters()
        DLStore.shared.onProgress = { [weak self] done, failed in
            Task { @MainActor in
                guard let self, self.dlExpected > 0, done + failed == self.dlExpected else { return }
                self.addChat(failed == 0
                    ? "{00E5FF}Model custom server siap (\(done) berkas)."
                    : "{FFB020}Model custom: \(done) berkas terunduh, \(failed) gagal. Objek yang gagal tampil dengan model dasarnya.")
                self.dlExpected = 0
            }
        }
        bridge.start(withHost: server.host, port: server.port, nickname: nickname, password: password, pcIdentity: pcIdentity, dlModels: dl)
        timer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.poll() }
        }
        UIApplication.shared.isIdleTimerDisabled = true
    }

    func disconnect(silent: Bool = false) {
        timer?.invalidate(); timer = nil
        ScriptStore.shared.end()
        if bridge.running { bridge.stop() }
        if !silent { phase = .idle }
        paused = false
        UIApplication.shared.isIdleTimerDisabled = false
    }

    func addChat(_ raw: String, color: UInt32? = nil) {
        var text = raw
        if let c = color { text = String(format: "{%06X}", (c >> 8) & 0xFFFFFF) + raw }
        chat.append(ChatLine(text: SampText.colored(text), plain: SampText.stripColors(text), time: Date()))
        if chat.count > maxChat { chat.removeFirst(chat.count - maxChat) }
    }

    // MARK: aksi pemain

    func send(_ text: String) {
        let t = text.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return }
        let lua = ScriptStore.shared.host
        if t.hasPrefix("/") {
            if t.lowercased() == "/luareload" {
                ScriptStore.shared.restart()
                addChat("{00E5FF}Skrip Lua dimuat ulang (\(ScriptStore.shared.runningCount) aktif).")
                return
            }
            if lua.runLocalCommand(t) { return }
            var x = t as NSString
            guard lua.filterSendCommand(&x) else { return }
            bridge.sendChat(x as String)
        } else {
            var x = t as NSString
            guard lua.filterSendChat(&x) else { return }
            bridge.sendChat(x as String)
        }
    }

    // MARK: skrip Lua

    private func setUpLua() {
        let h = ScriptStore.shared.host
        h.addChat = { [weak self] text, rgb in
            self?.addChat(text, color: (rgb << 8) | 0xFF)
        }
        h.sendChat = { [weak self] text in
            self?.bridge.sendChat(text)
        }
        h.dialogResponse = { [weak self] dialogId, button, listItem, input in
            guard let self else { return }
            self.bridge.dialogResponse(Int(dialogId), button1: button != 0, listItem: Int(listItem), text: input)
            if self.dialog?.id == Int(dialogId) { self.dialog = nil }
        }
        h.playerName = { id in
            LabelLive.shared.names[Int(id)]?.0
        }
        h.localId = {
            Int32(PedLive.shared.myId)
        }
        h.localPos = { [weak self] in
            guard let self else { return [] }
            return [NSNumber(value: self.pos.x), NSNumber(value: self.pos.y), NSNumber(value: self.pos.z), NSNumber(value: self.pos.angle)]
        }
        h.localStats = { [weak self] in
            guard let self else { return [] }
            return [NSNumber(value: self.health), NSNumber(value: self.armour), NSNumber(value: self.money)]
        }
        h.connected = { [weak self] in
            guard let self else { return false }
            return self.phase == .joined || self.phase == .spawned
        }
        h.gameText = { [weak self] text, ms, style in
            self?.gameTexts[Int(style)] = GameTextState(text: text, style: Int(style),
                                                        until: Date().addingTimeInterval(Double(max(500, ms)) / 1000))
        }
        ScriptStore.shared.begin()
        let n = ScriptStore.shared.runningCount
        if n > 0 { addChat("{00E5FF}\(n) skrip Lua aktif.") }
    }

    func respondDialog(button1: Bool, listItem: Int = -1, text: String = "") {
        guard let d = dialog else { return }
        bridge.dialogResponse(d.id, button1: button1, listItem: listItem, text: text)
        dialog = nil
    }

    func clickTextDraw(_ id: Int) { bridge.clickTextDraw(id) }

    func cancelTextDrawSelect() {
        bridge.clickTextDraw(65535)
        tdSelectColor = nil
    }

    func nextClass(_ delta: Int) {
        let count = max(1, bridge.classCount)
        classIndex = (classIndex + delta + count) % count
        bridge.requestClass(classIndex)
    }

    func spawn() { bridge.requestSpawn() }

    func press(keys: Int, extra: Int = 0) {
        bridge.pressKeys(keys, extra: extra)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in self?.bridge.pressKeys(0, extra: 0) }
    }

    func refreshScores() { bridge.requestScores() }

    /// Tanda peta (OnPlayerClickMap). Tinggi tanah tidak diketahui tanpa dunia 3D, jadi z = 0
    /// (server biasanya memakai SetPlayerPosFindZ untuk teleport admin).
    func clickMap(x: Float, y: Float) {
        guard phase == .spawned else { return }
        bridge.clickMapX(x, y: y, z: 0)
    }

    /// Gerak pemain dari dunia 3D: simpan posisi, perbarui peta, dan kirim sinkron jalan kaki.
    func moveLocal(_ m: FootMove) {
        guard phase == .spawned else { return }
        pos = (m.pos.x, m.pos.y, m.pos.z, m.angle); hasPos = true
        lastLocalMove = Date()
        map.setMeLocal(x: m.pos.x, y: m.pos.y, z: m.pos.z, angle: m.angle)
        bridge.weapon = WeaponLive.shared.current
        bridge.moveFootX(m.pos.x, y: m.pos.y, z: m.pos.z, angle: m.angle, health: health, armour: armour,
                         vx: m.velocity.x, vy: m.velocity.y, vz: m.velocity.z, keys: m.keys, upDown: m.upDown, leftRight: m.leftRight)
    }

    /// Gerak kendaraan dari dunia 3D (sopir atau penumpang): kirim sinkron kendaraan.
    func moveCar(_ m: CarMove) {
        guard phase == .spawned else { return }
        let f = m.rot.act(SIMD3<Float>(0, 1, 0))
        var a = atan2(-f.x, f.y) * 180 / .pi
        if a < 0 { a += 360 }
        pos = (m.pos.x, m.pos.y, m.pos.z, a); hasPos = true
        lastLocalMove = Date()
        map.setMeLocal(x: m.pos.x, y: m.pos.y, z: m.pos.z, angle: a)
        let q = m.rot.normalized
        bridge.driveCar(m.vehicleId, seat: m.seat, x: m.pos.x, y: m.pos.y, z: m.pos.z,
                        qw: q.real, qx: q.imag.x, qy: q.imag.y, qz: q.imag.z,
                        vx: m.velocity.x, vy: m.velocity.y, vz: m.velocity.z, carHealth: m.carHealth,
                        health: health, armour: armour, keys: m.keys, upDown: m.upDown, leftRight: m.leftRight)
    }

    /// Tembakan/pukulan pemain sendiri dari dunia 3D.
    func shoot(_ s: ShotInfo) {
        guard phase == .spawned, !dead else { return }
        if !s.melee {
            bridge.shootHitType(s.target >= 0 ? 1 : 0, hitId: s.target,
                                originX: s.origin.x, y: s.origin.y, z: s.origin.z,
                                hitX: s.hit.x, y: s.hit.y, z: s.hit.z,
                                offsetX: s.offset.x, y: s.offset.y, z: s.offset.z, weapon: s.weapon)
        }
        if s.target >= 0 && s.damage > 0 {
            bridge.damagePlayer(s.target, amount: s.damage, weapon: s.weapon, bodypart: 3, taking: false)
        }
    }

    /// Arah bidikan (sinkron bidik) selama menembak.
    func aim(eye: SIMD3<Float>, dir: SIMD3<Float>) {
        guard phase == .spawned else { return }
        bridge.aimFrontX(dir.x, y: dir.y, z: dir.z, posX: eye.x, y: eye.y, z: eye.z, aimZ: asin(max(-1, min(1, dir.z))))
    }

    /// Terkena peluru pemain lain: kurangi pelindung lalu darah, laporkan ke server.
    private func takeHit(from shooter: Int, weapon: Int) {
        guard phase == .spawned, !dead else { return }
        let dmg = WeaponInfo.get(weapon).damage
        guard dmg > 0 else { return }
        var left = dmg
        if armour > 0 {
            let a = min(Float(armour), left)
            armour = max(0, armour - Int(a.rounded(.up)))
            left -= a
        }
        health = max(0, health - Int(left.rounded()))
        bridge.damagePlayer(shooter, amount: dmg, weapon: weapon, bodypart: 3, taking: true)
        if health <= 0 { die(killer: shooter, reason: weapon) }
    }

    /// Mati: lapor ke server (OnPlayerDeath), lalu spawn ulang di titik spawn setelah beberapa detik.
    private func die(killer: Int, reason: Int) {
        guard !dead else { return }
        dead = true
        bridge.sendDeathReason(reason, killer: killer)
        WeaponLive.shared.reset()
        addChat("{FF5A5A}Kamu mati. Spawn ulang sebentar lagi...")
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
            guard let self, self.dead, self.phase == .spawned else { return }
            self.dead = false
            self.health = 100
            if let sp = self.spawnPos {
                self.pos = sp; self.hasPos = true
                self.map.setMe(x: sp.x, y: sp.y, z: sp.z, angle: sp.angle)
            }
            self.bridge.spawnNow()
        }
    }

    /// Naik/turun kendaraan dari dunia 3D.
    func vehicleAction(_ a: VehicleAction) {
        guard phase == .spawned else { return }
        switch a {
        case .enter(let id, let passenger): bridge.enterVehicle(id, passenger: passenger)
        case .exit(let id): bridge.exitVehicle(id)
        case .seated(let id, let seat): bridge.setInVehicle(id, seat: seat)
        case .left: bridge.setInVehicle(-1, seat: -1)
        }
    }

    // MARK: polling

    private func poll() {
        for e in bridge.pollEvents() { handle(e) }
        ScriptStore.shared.host.tick()
        let newLogs = bridge.pollLogs()
        if !newLogs.isEmpty {
            logs.append(contentsOf: newLogs)
            if logs.count > 300 { logs.removeFirst(logs.count - 300) }
        }
        tick += 1
        if tick % 6 == 0 { map.flushPlayers() }
        if tick % 20 == 0 {
            let now = Date()
            gameTexts = gameTexts.filter { $0.value.until > now }
            if phase == .spawned, hasPos, Date().timeIntervalSince(lastLocalMove) > 1 {
                bridge.updateFootX(pos.x, y: pos.y, z: pos.z, angle: pos.angle, health: health, armour: armour)
            }
        }
    }

    private func handle(_ e: SampEventObj) {
        switch e.kind {
        case .joined, .spawnInfo, .setSkin, .playerIn, .playerOut, .remoteSync,
             .actorShow, .actorHide, .actorPos, .actorAngle, .animation, .animationClear, .attachedObject, .remoteShot:
            PedLive.shared.handle(e)
        default: break
        }
        switch e.kind {
        case .weapon, .ammo:
            WeaponLive.shared.handle(e)
        case .bulletHitMe:
            takeHit(from: e.a, weapon: e.b)
        default: break
        }
        switch e.kind {
        case .labelShow, .labelHide, .pickupCreate, .pickupDestroy, .chatBubble, .nameTags, .nameTagShow, .playerOut,
             .playerInfo, .playerIn:
            LabelLive.shared.handle(e)
        default: break
        }
        switch e.kind {
        case .joined, .vehicleIn, .vehicleOut, .vehiclePos, .vehicleAngle, .vehicleHealth, .vehicleParams, .vehicleLights, .vehicleDamage,
             .putInVehicle, .removeFromVehicle, .remoteSync, .playerOut:
            VehicleLive.shared.handle(e)
        case .objectCreate, .objectDestroy, .objectPos, .objectRot, .objectMove, .objectStop, .objectMaterial, .removeBuilding:
            ObjectLive.shared.handle(e)
        default: break
        }
        switch e.kind {
        case .status:
            if !e.text.isEmpty { addChat("{A9B3D6}" + e.text) }
        case .joined:
            phase = .joined
            addChat("{39E58C}Tersambung ke \(e.text.isEmpty ? server.title : e.text).")
            ScriptStore.shared.host.joined()
        case .classInfo:
            classSelect = true
        case .forceClass:
            classSelect = true
        case .spawnInfo:
            spawnPos = (e.x, e.y, e.z, e.angle)
            pos = (e.x, e.y, e.z, e.angle); hasPos = true
            map.setMe(x: e.x, y: e.y, z: e.z, angle: e.angle)
        case .spawn:
            classSelect = false
            bridge.notifySpawned()
            phase = .spawned
            ScriptStore.shared.host.spawned()
            if hasPos { bridge.updateFootX(pos.x, y: pos.y, z: pos.z, angle: pos.angle, health: health, armour: armour) }
        case .setPos:
            pos = (e.x, e.y, e.z, pos.angle); hasPos = true
            map.setMe(x: e.x, y: e.y, z: e.z, angle: pos.angle)
        case .setFacing:
            pos.angle = e.angle
            if hasPos { map.setMe(x: pos.x, y: pos.y, z: pos.z, angle: e.angle) }
        case .setInterior, .checkpoint, .raceCheckpoint, .mapIcon, .mapIconRemove, .gangZone,
             .playerIn, .playerOut, .remoteSync, .markers, .playerInfo:
            map.handle(e)
        case .setHealth:
            health = Int(e.value.rounded())
            if health <= 0 && phase == .spawned { die(killer: -1, reason: 255) }
        case .setArmour: armour = Int(e.value.rounded())
        case .money:
            // a = jumlah yang ditambahkan, b = 1 kalau uang direset dulu
            if e.b == 1 { money = 0 }
            money += e.a
        case .wanted: wanted = e.a
        case .setTime: hour = e.a; minute = e.b; VehicleLive.shared.hour = e.a
        case .dialog:
            if e.style < 0 || e.eventId < 0 { dialog = nil; break }
            var title = e.title as NSString, b1 = e.button1 as NSString, b2 = e.button2 as NSString, body = e.text as NSString
            var style = e.style
            guard ScriptStore.shared.host.showDialogId(Int32(e.eventId), style: Int32(style), title: &title,
                                                       button1: &b1, button2: &b2, text: &body) else { dialog = nil; break }
            style = e.style
            dialog = DialogState(id: e.eventId, style: style, title: title as String, body: body as String,
                                 button1: b1 as String, button2: b2 as String)
        case .dialogHide:
            dialog = nil
        case .chat:
            var rgb: UInt32 = e.color == 0 ? 0xFFFFFF : (e.color >> 8) & 0xFFFFFF
            var text = e.text as NSString
            guard ScriptStore.shared.host.serverMessageColor(&rgb, text: &text) else { break }
            let keep = e.color == 0 && rgb == 0xFFFFFF
            addChat(text as String, color: keep ? nil : (rgb << 8) | 0xFF)
        case .gameText:
            let ms = max(800, e.a)
            var text = e.text as NSString
            guard ScriptStore.shared.host.gameTextStyle(Int32(e.b), time: Int32(ms), text: &text) else { break }
            gameTexts[e.b] = GameTextState(text: text as String, style: e.b, until: Date().addingTimeInterval(Double(ms) / 1000))
        case .scores:
            scores = e.rows.map { ScoreRow(id: $0.playerId, name: $0.name, color: $0.color, score: $0.score, ping: $0.ping) }
        case .textDrawShow:
            if let td = e.textDraw { textDraws[td.tdId] = td }
        case .textDrawHide:
            textDraws.removeValue(forKey: e.a)
        case .textDrawText:
            if let td = textDraws[e.a] {
                td.text = e.text
                textDraws[e.a] = td
            }
        case .textDrawSelect:
            tdSelectColor = e.a != 0 ? e.color : nil
        case .dlInfo:
            dlModels = e.a
            if e.b > 0 {
                dlExpected = e.b
                let mb = Double(e.value) / 1024
                addChat("{00E5FF}Mengunduh \(e.b) berkas model custom server (\(String(format: "%.1f", mb)) MB)...")
            }
        case .dlFileUrl:
            DLStore.shared.enqueue(crc: UInt32(truncatingIfNeeded: e.eventId), kind: e.a, url: e.text)
        case .disconnected:
            let reason = e.text.isEmpty ? "Koneksi terputus." : e.text
            addChat("{FF4D6D}" + reason)
            timer?.invalidate(); timer = nil
            phase = .disconnected(reason)
            UIApplication.shared.isIdleTimerDisabled = false
        default:
            break
        }
    }
}
