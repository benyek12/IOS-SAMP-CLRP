// Mesin skrip Lua SAMP CLRP iOS. Lihat LuaHost.h.
// Setiap berkas .lua jalan di lua_State sendiri (seperti MoonLoader), dengan batas memori
// dan batas waktu per giliran supaya skrip yang macet tidak membekukan game.

#import "LuaHost.h"
#include "lua.h"
#include "lauxlib.h"
#include "lualib.h"
#include <time.h>
#include <string.h>

static const size_t kMemLimit = 32u * 1024u * 1024u;   // per skrip
static const double kSliceLimit = 0.35;                 // detik tanpa wait()
static const int kPlayerPed = 1;
static const int kPlayerHandle = 0;

static double nowSec(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (double)ts.tv_sec + (double)ts.tv_nsec / 1e9;
}

@implementation LuaButton {
@public
    NSString *_key;
    NSString *_label;
}
- (NSString *)key { return _key; }
- (NSString *)label { return _label; }
@end

@interface LuaTask : NSObject {
@public
    lua_State *co;
    int ref;
    int taskId;
    int pendingArgs;     // argumen untuk resume pertama
    double wakeAt;
    BOOL done;
    BOOL isChunk;        // badan skrip; setelah selesai, main() dijalankan
    BOOL isMain;
}
@end
@implementation LuaTask
@end

@interface LuaScript : NSObject {
@public
    lua_State *L;
    size_t mem;
    double sliceStart;
    BOOL dead;
    int depth;
    int nextTaskId;
    int nextButton;
    double startedAt;
    __unsafe_unretained LuaHost *host;
}
@property (nonatomic, copy) NSString *name;
@property (nonatomic, strong) NSMutableArray<LuaTask *> *tasks;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSNumber *> *commands;
@property (nonatomic, strong) NSMutableDictionary<NSNumber *, NSNumber *> *buttonRefs;
@property (nonatomic, strong) NSMutableDictionary<NSNumber *, NSString *> *buttonLabels;
@end
@implementation LuaScript
@end

@interface LuaHost ()
@property (nonatomic, strong) NSMutableArray<LuaScript *> *scripts;
@property (nonatomic, strong) NSMutableArray<LuaScript *> *graveyard;   // ditutup saat tidak sedang dipanggil
- (void)report:(LuaScript *)s message:(NSString *)msg;
- (void)kill:(LuaScript *)s reason:(NSString *)reason;
- (void)notifyButtons;
@end

// ---------------------------------------------------------------------------
// utilitas C

static LuaScript *SC(lua_State *L) {
    return (__bridge LuaScript *)(*(void **)lua_getextraspace(L));
}

static NSString *NS(lua_State *L, int idx) {
    size_t n = 0;
    const char *s = luaL_tolstring(L, idx, &n);
    NSString *r = [[NSString alloc] initWithBytes:s length:n encoding:NSUTF8StringEncoding];
    if (!r) r = [[NSString alloc] initWithBytes:s length:n encoding:NSWindowsCP1252StringEncoding];
    lua_pop(L, 1);
    return r ?: @"";
}

static void pushNS(lua_State *L, NSString *s) {
    const char *c = s.UTF8String ?: "";
    lua_pushstring(L, c);
}

static void *luaAlloc(void *ud, void *ptr, size_t osize, size_t nsize) {
    LuaScript *s = (__bridge LuaScript *)ud;
    size_t old = ptr ? osize : 0;
    if (nsize == 0) {
        free(ptr);
        s->mem -= old;
        return NULL;
    }
    if (nsize > old && s->mem - old + nsize > kMemLimit) return NULL;
    void *p = realloc(ptr, nsize);
    if (p) s->mem = s->mem - old + nsize;
    return p;
}

static void countHook(lua_State *L, lua_Debug *ar) {
    (void)ar;
    LuaScript *s = SC(L);
    if (nowSec() - s->sliceStart > kSliceLimit) {
        luaL_error(L, "skrip berjalan terlalu lama tanpa wait()");
    }
}

// ---------------------------------------------------------------------------
// fungsi untuk skrip

static int l_print(lua_State *L) {
    LuaScript *s = SC(L);
    int n = lua_gettop(L);
    NSMutableArray *parts = [NSMutableArray array];
    for (int i = 1; i <= n; i++) [parts addObject:NS(L, i)];
    if (s->host.log) s->host.log([NSString stringWithFormat:@"[%@] %@", s.name, [parts componentsJoinedByString:@"\t"]]);
    return 0;
}

static int l_addChat(lua_State *L) {
    LuaScript *s = SC(L);
    NSString *t = NS(L, 1);
    lua_Integer c = luaL_optinteger(L, 2, -1);
    uint32_t rgb = c < 0 ? 0xFFFFFF : (uint32_t)(c & 0xFFFFFF);
    if (s->host.addChat) s->host.addChat(t, rgb);
    return 0;
}

static int l_sendChat(lua_State *L) {
    LuaScript *s = SC(L);
    NSString *t = NS(L, 1);
    if (t.length && s->host.sendChat) s->host.sendChat(t);
    return 0;
}

static int l_registerCmd(lua_State *L) {
    LuaScript *s = SC(L);
    NSString *name = NS(L, 1).lowercaseString;
    luaL_checktype(L, 2, LUA_TFUNCTION);
    while ([name hasPrefix:@"/"]) name = [name substringFromIndex:1];
    if (!name.length) { lua_pushboolean(L, 0); return 1; }
    NSNumber *old = s.commands[name];
    if (old) luaL_unref(L, LUA_REGISTRYINDEX, old.intValue);
    lua_pushvalue(L, 2);
    int ref = luaL_ref(L, LUA_REGISTRYINDEX);
    s.commands[name] = @(ref);
    lua_pushboolean(L, 1);
    return 1;
}

static int l_unregisterCmd(lua_State *L) {
    LuaScript *s = SC(L);
    NSString *name = NS(L, 1).lowercaseString;
    while ([name hasPrefix:@"/"]) name = [name substringFromIndex:1];
    NSNumber *old = s.commands[name];
    if (old) { luaL_unref(L, LUA_REGISTRYINDEX, old.intValue); [s.commands removeObjectForKey:name]; }
    lua_pushboolean(L, old != nil);
    return 1;
}

static int l_dialogResponse(lua_State *L) {
    LuaScript *s = SC(L);
    int did = (int)luaL_checkinteger(L, 1);
    int btn = (int)luaL_optinteger(L, 2, 1);
    int li = (int)luaL_optinteger(L, 3, -1);
    NSString *input = lua_isnoneornil(L, 4) ? @"" : NS(L, 4);
    if (s->host.dialogResponse) s->host.dialogResponse(did, btn, li, input);
    return 0;
}

static int localIdOf(LuaScript *s) { return s->host.localId ? s->host.localId() : -1; }

static int l_isConnected(lua_State *L) {
    LuaScript *s = SC(L);
    int id = (int)luaL_checkinteger(L, 1);
    BOOL ok = id == localIdOf(s) || (s->host.playerName && s->host.playerName(id) != nil);
    lua_pushboolean(L, ok);
    return 1;
}

static int l_nickname(lua_State *L) {
    LuaScript *s = SC(L);
    int id = (int)luaL_checkinteger(L, 1);
    NSString *n = s->host.playerName ? s->host.playerName(id) : nil;
    pushNS(L, n ?: @"");
    return 1;
}

static int l_idByChar(lua_State *L) {
    LuaScript *s = SC(L);
    lua_Integer ped = luaL_optinteger(L, 1, kPlayerPed);
    int id = localIdOf(s);
    if (ped == kPlayerPed && id >= 0) { lua_pushboolean(L, 1); lua_pushinteger(L, id); }
    else { lua_pushboolean(L, 0); lua_pushinteger(L, -1); }
    return 2;
}

static NSArray<NSNumber *> *posOf(LuaScript *s) {
    NSArray *p = s->host.localPos ? s->host.localPos() : nil;
    return p.count >= 4 ? p : @[@0, @0, @0, @0];
}

static NSArray<NSNumber *> *statsOf(LuaScript *s) {
    NSArray *p = s->host.localStats ? s->host.localStats() : nil;
    return p.count >= 3 ? p : @[@100, @0, @0];
}

static int l_coords(lua_State *L) {
    NSArray *p = posOf(SC(L));
    lua_pushnumber(L, [p[0] doubleValue]);
    lua_pushnumber(L, [p[1] doubleValue]);
    lua_pushnumber(L, [p[2] doubleValue]);
    return 3;
}

static int l_heading(lua_State *L) { lua_pushnumber(L, [posOf(SC(L))[3] doubleValue]); return 1; }
static int l_health(lua_State *L) { lua_pushinteger(L, [statsOf(SC(L))[0] integerValue]); return 1; }
static int l_armour(lua_State *L) { lua_pushinteger(L, [statsOf(SC(L))[1] integerValue]); return 1; }
static int l_money(lua_State *L) { lua_pushinteger(L, [statsOf(SC(L))[2] integerValue]); return 1; }

static int l_available(lua_State *L) {
    LuaScript *s = SC(L);
    lua_pushboolean(L, s->host.connected ? s->host.connected() : 0);
    return 1;
}

static int l_true(lua_State *L) { lua_pushboolean(L, 1); return 1; }
static int l_noop(lua_State *L) { (void)L; return 0; }

static int l_gameTimer(lua_State *L) {
    LuaScript *s = SC(L);
    lua_pushinteger(L, (lua_Integer)((nowSec() - s->startedAt) * 1000.0));
    return 1;
}

static int l_printNow(lua_State *L) {
    LuaScript *s = SC(L);
    NSString *t = NS(L, 1);
    int ms = (int)luaL_optinteger(L, 2, 1000);
    if (s->host.gameText) s->host.gameText(t, ms, 4);
    return 0;
}

static int l_printStyled(lua_State *L) {
    LuaScript *s = SC(L);
    NSString *t = NS(L, 1);
    int ms = (int)luaL_optinteger(L, 2, 1000);
    int st = (int)luaL_optinteger(L, 3, 1);
    if (s->host.gameText) s->host.gameText(t, ms, st);
    return 0;
}

static int l_scriptName(lua_State *L) {
    LuaScript *s = SC(L);
    NSString *n = NS(L, 1);
    if (n.length) {
        lua_pushstring(L, n.UTF8String);
        lua_setfield(L, LUA_REGISTRYINDEX, "clrp_title");
    }
    (void)s;
    return 0;
}

static int l_wait(lua_State *L) {
    lua_Integer ms = luaL_optinteger(L, 1, 0);
    if (!lua_isyieldable(L)) return luaL_error(L, "wait() hanya bisa dipakai di main() atau lua_thread");
    lua_pushinteger(L, ms < 0 ? 0 : ms);
    return lua_yield(L, 1);
}

static LuaTask *addTask(LuaScript *s, lua_State *L, int fnIndex, int nargs) {
    // fungsi di fnIndex, argumen tepat di atasnya
    lua_State *co = lua_newthread(L);
    int ref = luaL_ref(L, LUA_REGISTRYINDEX);
    lua_pushvalue(L, fnIndex);
    lua_xmove(L, co, 1);
    for (int i = 1; i <= nargs; i++) {
        lua_pushvalue(L, fnIndex + i);
        lua_xmove(L, co, 1);
    }
    LuaTask *t = [LuaTask new];
    t->co = co; t->ref = ref; t->pendingArgs = nargs; t->wakeAt = 0;
    t->taskId = ++s->nextTaskId;
    [s.tasks addObject:t];
    return t;
}

static LuaTask *findTask(LuaScript *s, int taskId) {
    for (LuaTask *t in s.tasks) if (t->taskId == taskId) return t;
    return nil;
}

static int threadId(lua_State *L) {
    luaL_checktype(L, 1, LUA_TTABLE);
    lua_getfield(L, 1, "id");
    int id = (int)lua_tointeger(L, -1);
    lua_pop(L, 1);
    return id;
}

static int l_threadTerminate(lua_State *L) {
    LuaScript *s = SC(L);
    LuaTask *t = findTask(s, threadId(L));
    if (t) t->done = YES;
    return 0;
}

static int l_threadStatus(lua_State *L) {
    LuaScript *s = SC(L);
    LuaTask *t = findTask(s, threadId(L));
    lua_pushstring(L, (t && !t->done) ? (t->wakeAt > nowSec() ? "yielded" : "running") : "dead");
    return 1;
}

static int l_threadCreate(lua_State *L) {
    LuaScript *s = SC(L);
    luaL_checktype(L, 1, LUA_TFUNCTION);
    int nargs = lua_gettop(L) - 1;
    LuaTask *t = addTask(s, L, 1, nargs);
    lua_createtable(L, 0, 3);
    lua_pushinteger(L, t->taskId); lua_setfield(L, -2, "id");
    lua_pushcfunction(L, l_threadTerminate); lua_setfield(L, -2, "terminate");
    lua_pushcfunction(L, l_threadStatus); lua_setfield(L, -2, "status");
    return 1;
}

static int l_addButton(lua_State *L) {
    LuaScript *s = SC(L);
    NSString *label = NS(L, 1);
    luaL_checktype(L, 2, LUA_TFUNCTION);
    if (label.length > 24) label = [label substringToIndex:24];
    if (s.buttonRefs.count >= 8) return luaL_error(L, "maksimal 8 tombol per skrip");
    lua_pushvalue(L, 2);
    int ref = luaL_ref(L, LUA_REGISTRYINDEX);
    int bid = ++s->nextButton;
    s.buttonRefs[@(bid)] = @(ref);
    s.buttonLabels[@(bid)] = label;
    [s->host notifyButtons];
    lua_pushinteger(L, bid);
    return 1;
}

static int l_removeButton(lua_State *L) {
    LuaScript *s = SC(L);
    NSNumber *bid = @((int)luaL_checkinteger(L, 1));
    NSNumber *ref = s.buttonRefs[bid];
    if (ref) {
        luaL_unref(L, LUA_REGISTRYINDEX, ref.intValue);
        [s.buttonRefs removeObjectForKey:bid];
        [s.buttonLabels removeObjectForKey:bid];
        [s->host notifyButtons];
    }
    return 0;
}

static int l_require(lua_State *L) {
    const char *name = luaL_checkstring(L, 1);
    lua_getfield(L, LUA_REGISTRYINDEX, LUA_LOADED_TABLE);
    lua_getfield(L, -1, name);
    if (!lua_isnil(L, -1)) return 1;
    lua_pop(L, 2);
    return luaL_error(L, "modul '%s' tidak tersedia di SAMP CLRP iOS", name);
}

// load() hanya menerima teks, bukan bytecode
static int l_load(lua_State *L) {
    size_t n = 0;
    const char *src = luaL_checklstring(L, 1, &n);
    const char *chunk = luaL_optstring(L, 2, "=(load)");
    int st = luaL_loadbufferx(L, src, n, chunk, "t");
    if (st != LUA_OK) { lua_pushnil(L); lua_insert(L, -2); return 2; }
    return 1;
}

// ---------------------------------------------------------------------------

static void setFn(lua_State *L, const char *name, lua_CFunction f) {
    lua_pushcfunction(L, f);
    lua_setglobal(L, name);
}

static void preloadTable(lua_State *L, const char *name, int tableIndex) {
    lua_getfield(L, LUA_REGISTRYINDEX, LUA_LOADED_TABLE);
    lua_pushvalue(L, tableIndex);
    lua_setfield(L, -2, name);
    lua_pop(L, 1);
}

static void openSafe(lua_State *L) {
    luaL_requiref(L, LUA_GNAME, luaopen_base, 1); lua_pop(L, 1);
    luaL_requiref(L, LUA_STRLIBNAME, luaopen_string, 1); lua_pop(L, 1);
    luaL_requiref(L, LUA_TABLIBNAME, luaopen_table, 1); lua_pop(L, 1);
    luaL_requiref(L, LUA_MATHLIBNAME, luaopen_math, 1); lua_pop(L, 1);
    luaL_requiref(L, LUA_COLIBNAME, luaopen_coroutine, 1); lua_pop(L, 1);
    luaL_requiref(L, LUA_UTF8LIBNAME, luaopen_utf8, 1); lua_pop(L, 1);
    // os: hanya jam dan tanggal
    luaL_requiref(L, "clrp_os_full", luaopen_os, 0);
    lua_createtable(L, 0, 4);
    const char *keep[] = {"clock", "time", "date", "difftime"};
    for (int i = 0; i < 4; i++) {
        lua_getfield(L, -2, keep[i]);
        lua_setfield(L, -2, keep[i]);
    }
    lua_setglobal(L, "os");
    lua_pop(L, 1);
    lua_getfield(L, LUA_REGISTRYINDEX, LUA_LOADED_TABLE);
    lua_pushnil(L); lua_setfield(L, -2, "clrp_os_full");
    lua_pop(L, 1);
    // tutup akses berkas dan bytecode
    lua_pushnil(L); lua_setglobal(L, "dofile");
    lua_pushnil(L); lua_setglobal(L, "loadfile");
    setFn(L, "load", l_load);
    setFn(L, "loadstring", l_load);
}

static void installApi(lua_State *L) {
    setFn(L, "print", l_print);
    setFn(L, "require", l_require);
    setFn(L, "wait", l_wait);
    setFn(L, "sampAddChatMessage", l_addChat);
    setFn(L, "sampSendChat", l_sendChat);
    setFn(L, "sampRegisterChatCommand", l_registerCmd);
    setFn(L, "sampUnregisterChatCommand", l_unregisterCmd);
    setFn(L, "sampSendDialogResponse", l_dialogResponse);
    setFn(L, "sampIsPlayerConnected", l_isConnected);
    setFn(L, "sampGetPlayerNickname", l_nickname);
    setFn(L, "sampGetPlayerIdByCharHandle", l_idByChar);
    setFn(L, "getCharCoordinates", l_coords);
    setFn(L, "getCharHeading", l_heading);
    setFn(L, "getCharHealth", l_health);
    setFn(L, "getCharArmour", l_armour);
    setFn(L, "getPlayerMoney", l_money);
    setFn(L, "isSampAvailable", l_available);
    setFn(L, "isSampLoaded", l_true);
    setFn(L, "isSampfuncsLoaded", l_true);
    setFn(L, "getGameTimer", l_gameTimer);
    setFn(L, "printStringNow", l_printNow);
    setFn(L, "printString", l_printNow);
    setFn(L, "printStyledString", l_printStyled);
    setFn(L, "script_name", l_scriptName);
    const char *noops[] = {"script_author", "script_version", "script_version_number", "script_description",
                           "script_url", "script_dependencies", "script_properties", "script_moonloader"};
    for (size_t i = 0; i < sizeof(noops) / sizeof(noops[0]); i++) setFn(L, noops[i], l_noop);
    setFn(L, "clrpAddButton", l_addButton);
    setFn(L, "clrpRemoveButton", l_removeButton);
    lua_pushinteger(L, kPlayerPed); lua_setglobal(L, "PLAYER_PED");
    lua_pushinteger(L, kPlayerHandle); lua_setglobal(L, "PLAYER_HANDLE");
    lua_pushboolean(L, 1); lua_setglobal(L, "CLRP_IOS");

    lua_createtable(L, 0, 1);
    lua_pushcfunction(L, l_threadCreate); lua_setfield(L, -2, "create");
    lua_setglobal(L, "lua_thread");

    // samp.events: skrip menaruh fungsi on... di tabel ini
    lua_createtable(L, 0, 8);
    int ev = lua_gettop(L);
    lua_pushvalue(L, ev);
    lua_setfield(L, LUA_REGISTRYINDEX, "clrp_events");
    preloadTable(L, "lib.samp.events", ev);
    preloadTable(L, "samp.events", ev);
    lua_pop(L, 1);
    const char *empties[] = {"lib.moonloader", "moonloader", "lib.vkeys", "vkeys", "lib.sampfuncs", "sampfuncs"};
    for (size_t i = 0; i < sizeof(empties) / sizeof(empties[0]); i++) {
        lua_createtable(L, 0, 0);
        preloadTable(L, empties[i], lua_gettop(L));
        lua_pop(L, 1);
    }
}

// ---------------------------------------------------------------------------

@implementation LuaHost

- (instancetype)init {
    if ((self = [super init])) { _scripts = [NSMutableArray array]; _graveyard = [NSMutableArray array]; }
    return self;
}

- (void)dealloc {
    [self stopAll];
    for (LuaScript *g in _graveyard) [self closeScript:g];
}

- (NSArray<NSString *> *)runningScripts {
    NSMutableArray *a = [NSMutableArray array];
    for (LuaScript *s in _scripts) if (!s->dead) [a addObject:s.name];
    return a;
}

- (NSArray<LuaButton *> *)buttons {
    NSMutableArray *out = [NSMutableArray array];
    for (LuaScript *s in _scripts) {
        if (s->dead) continue;
        NSArray *ids = [s.buttonLabels.allKeys sortedArrayUsingSelector:@selector(compare:)];
        for (NSNumber *bid in ids) {
            LuaButton *b = [LuaButton new];
            b->_key = [NSString stringWithFormat:@"%@#%@", s.name, bid];
            b->_label = s.buttonLabels[bid];
            [out addObject:b];
        }
    }
    return out;
}

- (void)notifyButtons { if (self.buttonsChanged) self.buttonsChanged(); }

- (void)report:(LuaScript *)s message:(NSString *)msg {
    NSString *line = [NSString stringWithFormat:@"[%@] %@", s.name, msg];
    if (self.log) self.log(line);
    if (self.addChat) self.addChat([@"[Lua] " stringByAppendingString:line], 0xFF4D6D);
}

- (void)kill:(LuaScript *)s reason:(NSString *)reason {
    if (s->dead) return;
    s->dead = YES;
    if (reason.length) [self report:s message:[@"skrip dihentikan: " stringByAppendingString:reason]];
    for (LuaTask *t in s.tasks) t->done = YES;
    [s.commands removeAllObjects];
    if (s.buttonLabels.count) { [s.buttonLabels removeAllObjects]; [s.buttonRefs removeAllObjects]; [self notifyButtons]; }
}

- (void)closeScript:(LuaScript *)s {
    if (s->L) { lua_close(s->L); s->L = NULL; }
    s.tasks = [NSMutableArray array];
}

- (void)stopAll {
    for (LuaScript *s in _scripts) {
        s->dead = YES;
        if (s->depth == 0) [self closeScript:s];
        else [_graveyard addObject:s];
    }
    BOOL hadButtons = NO;
    for (LuaScript *s in _scripts) if (s.buttonLabels.count) hadButtons = YES;
    [_scripts removeAllObjects];
    if (hadButtons) [self notifyButtons];
}

- (void)startScripts:(NSArray<NSDictionary<NSString *, NSString *> *> *)list {
    [self stopAll];
    for (NSDictionary *d in list) {
        NSString *name = d[@"name"] ?: @"skrip.lua";
        NSString *src = d[@"source"] ?: @"";
        LuaScript *s = [LuaScript new];
        s.name = name;
        s.tasks = [NSMutableArray array];
        s.commands = [NSMutableDictionary dictionary];
        s.buttonRefs = [NSMutableDictionary dictionary];
        s.buttonLabels = [NSMutableDictionary dictionary];
        s->host = self;
        s->startedAt = nowSec();
        lua_State *L = lua_newstate(luaAlloc, (__bridge void *)s);
        if (!L) continue;
        s->L = L;
        *(void **)lua_getextraspace(L) = (__bridge void *)s;
        [_scripts addObject:s];
        lua_sethook(L, countHook, LUA_MASKCOUNT, 20000);
        s->sliceStart = nowSec();
        openSafe(L);
        installApi(L);
        NSData *bytes = [src dataUsingEncoding:NSUTF8StringEncoding] ?: [NSData data];
        NSString *chunkName = [@"@" stringByAppendingString:name];
        int st = luaL_loadbufferx(L, bytes.bytes, bytes.length, chunkName.UTF8String, "t");
        if (st != LUA_OK) {
            NSString *err = NS(L, -1);
            lua_pop(L, 1);
            [self kill:s reason:err];
            continue;
        }
        LuaTask *t = addTask(s, L, lua_gettop(L), 0);
        t->isChunk = YES;
        lua_pop(L, 1);
        if (self.log) self.log([NSString stringWithFormat:@"[%@] dimuat", name]);
    }
    [self tick];
}

- (void)resume:(LuaTask *)t in:(LuaScript *)s now:(double)now {
    lua_State *co = t->co;
    int nargs = t->pendingArgs;
    t->pendingArgs = 0;
    int nres = 0;
    s->sliceStart = nowSec();
    s->depth++;
    int st = lua_resume(co, NULL, nargs, &nres);
    s->depth--;
    if (st == LUA_YIELD) {
        double ms = 0;
        if (nres > 0 && lua_isnumber(co, -nres)) ms = lua_tonumber(co, -nres);
        lua_pop(co, nres);
        t->wakeAt = now + ms / 1000.0;
        return;
    }
    t->done = YES;
    if (st == LUA_OK) {
        lua_pop(co, nres);
        if (t->isChunk && !s->dead) {
            lua_State *L = s->L;
            lua_getglobal(L, "main");
            if (lua_isfunction(L, -1)) {
                LuaTask *m = addTask(s, L, lua_gettop(L), 0);
                m->isMain = YES;
            }
            lua_pop(L, 1);
        }
        return;
    }
    NSString *err = lua_isstring(co, -1) ? NS(co, -1) : @"galat tanpa pesan";
    lua_settop(co, 0);
    if (t->isChunk || t->isMain) [self kill:s reason:err];
    else [self report:s message:err];
}

- (void)tick {
    double now = nowSec();
    for (LuaScript *g in [_graveyard copy]) {
        if (g->depth == 0) { [self closeScript:g]; [_graveyard removeObject:g]; }
    }
    for (LuaScript *s in [_scripts copy]) {
        if (s->dead) {
            if (s->depth == 0 && s->L) [self closeScript:s];
            continue;
        }
        for (LuaTask *t in [s.tasks copy]) {
            if (s->dead) break;
            if (t->done || now < t->wakeAt) continue;
            [self resume:t in:s now:now];
        }
        if (!s->L) continue;
        NSMutableArray *alive = [NSMutableArray array];
        for (LuaTask *t in s.tasks) {
            if (t->done) luaL_unref(s->L, LUA_REGISTRYINDEX, t->ref);
            else [alive addObject:t];
        }
        s.tasks = alive;
    }
}

// Panggil fungsi on<name> di tabel samp.events setiap skrip.
// push mendorong argumen dan mengembalikan jumlahnya; take membaca tabel pengganti.
- (BOOL)dispatch:(const char *)event push:(int (^)(lua_State *L))push take:(void (^)(lua_State *L, int tableIndex))take {
    BOOL allow = YES;
    for (LuaScript *s in [_scripts copy]) {
        if (s->dead || !s->L) continue;
        lua_State *L = s->L;
        int top = lua_gettop(L);
        lua_getfield(L, LUA_REGISTRYINDEX, "clrp_events");
        if (!lua_istable(L, -1)) { lua_settop(L, top); continue; }
        lua_getfield(L, -1, event);
        if (!lua_isfunction(L, -1)) { lua_settop(L, top); continue; }
        int nargs = push(L);
        s->sliceStart = nowSec();
        s->depth++;
        int st = lua_pcall(L, nargs, 1, 0);
        s->depth--;
        if (st != LUA_OK) {
            NSString *err = NS(L, -1);
            lua_settop(L, top);
            [self report:s message:[NSString stringWithFormat:@"%s: %@", event, err]];
            continue;
        }
        if (lua_isboolean(L, -1) && !lua_toboolean(L, -1)) allow = NO;
        else if (lua_istable(L, -1) && take) take(L, lua_gettop(L));
        lua_settop(L, top);
        if (!allow) break;
    }
    return allow;
}

static NSString *fieldStr(lua_State *L, int t, int i, NSString *def) {
    lua_geti(L, t, i);
    NSString *r = lua_isnil(L, -1) ? def : NS(L, -1);
    lua_pop(L, 1);
    return r;
}

static lua_Integer fieldInt(lua_State *L, int t, int i, lua_Integer def) {
    lua_geti(L, t, i);
    lua_Integer r = lua_isinteger(L, -1) ? lua_tointeger(L, -1) : (lua_isnumber(L, -1) ? (lua_Integer)lua_tonumber(L, -1) : def);
    lua_pop(L, 1);
    return r;
}

- (BOOL)serverMessageColor:(uint32_t *)rgb text:(NSString **)text {
    __block uint32_t c = *rgb;
    __block NSString *s = *text;
    BOOL ok = [self dispatch:"onServerMessage" push:^int(lua_State *L) {
        // SAMP.Lua memberi warna dalam bentuk 0xRRGGBBAA
        lua_pushinteger(L, ((lua_Integer)(c & 0xFFFFFF) << 8) | 0xFF);
        pushNS(L, s);
        return 2;
    } take:^(lua_State *L, int t) {
        lua_Integer v = fieldInt(L, t, 1, -1);
        if (v >= 0) c = (uint32_t)((v >> 8) & 0xFFFFFF);
        s = fieldStr(L, t, 2, s);
    }];
    *rgb = c; *text = s;
    return ok;
}

- (BOOL)textEvent:(const char *)name text:(NSString **)text {
    __block NSString *s = *text;
    BOOL ok = [self dispatch:name push:^int(lua_State *L) { pushNS(L, s); return 1; }
                        take:^(lua_State *L, int t) { s = fieldStr(L, t, 1, s); }];
    *text = s;
    return ok;
}

- (BOOL)filterSendChat:(NSString **)text { return [self textEvent:"onSendChat" text:text]; }
- (BOOL)filterSendCommand:(NSString **)text { return [self textEvent:"onSendCommand" text:text]; }

- (BOOL)runLocalCommand:(NSString *)text {
    NSString *t = [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    if (![t hasPrefix:@"/"]) return NO;
    t = [t substringFromIndex:1];
    NSRange sp = [t rangeOfString:@" "];
    NSString *cmd = (sp.location == NSNotFound ? t : [t substringToIndex:sp.location]).lowercaseString;
    NSString *args = sp.location == NSNotFound ? @"" : [[t substringFromIndex:sp.location + 1]
                        stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    for (LuaScript *s in [_scripts copy]) {
        if (s->dead || !s->L) continue;
        NSNumber *ref = s.commands[cmd];
        if (!ref) continue;
        lua_State *L = s->L;
        int top = lua_gettop(L);
        lua_rawgeti(L, LUA_REGISTRYINDEX, ref.intValue);
        pushNS(L, args);
        s->sliceStart = nowSec();
        s->depth++;
        int st = lua_pcall(L, 1, 0, 0);
        s->depth--;
        if (st != LUA_OK) [self report:s message:[NSString stringWithFormat:@"/%@: %@", cmd, NS(L, -1)]];
        lua_settop(L, top);
        return YES;
    }
    return NO;
}

- (BOOL)showDialogId:(int)dialogId style:(int)style title:(NSString **)title
             button1:(NSString **)b1 button2:(NSString **)b2 text:(NSString **)text {
    __block int did = dialogId, st = style;
    __block NSString *ti = *title, *x1 = *b1, *x2 = *b2, *tx = *text;
    BOOL ok = [self dispatch:"onShowDialog" push:^int(lua_State *L) {
        lua_pushinteger(L, did); lua_pushinteger(L, st);
        pushNS(L, ti); pushNS(L, x1); pushNS(L, x2); pushNS(L, tx);
        return 6;
    } take:^(lua_State *L, int t) {
        st = (int)fieldInt(L, t, 2, st);
        ti = fieldStr(L, t, 3, ti); x1 = fieldStr(L, t, 4, x1);
        x2 = fieldStr(L, t, 5, x2); tx = fieldStr(L, t, 6, tx);
    }];
    *title = ti; *b1 = x1; *b2 = x2; *text = tx;
    (void)did;
    return ok;
}

- (BOOL)gameTextStyle:(int)style time:(int)ms text:(NSString **)text {
    __block NSString *s = *text;
    BOOL ok = [self dispatch:"onDisplayGameText" push:^int(lua_State *L) {
        lua_pushinteger(L, style); lua_pushinteger(L, ms); pushNS(L, s);
        return 3;
    } take:^(lua_State *L, int t) { s = fieldStr(L, t, 3, s); }];
    *text = s;
    return ok;
}

- (void)spawned {
    [self dispatch:"onSendSpawn" push:^int(lua_State *L) { (void)L; return 0; } take:nil];
}

- (void)joined {
    [self dispatch:"onConnectionAccepted" push:^int(lua_State *L) { (void)L; return 0; } take:nil];
}

- (void)pressButton:(NSString *)key {
    NSRange r = [key rangeOfString:@"#" options:NSBackwardsSearch];
    if (r.location == NSNotFound) return;
    NSString *name = [key substringToIndex:r.location];
    NSNumber *bid = @([key substringFromIndex:r.location + 1].intValue);
    for (LuaScript *s in [_scripts copy]) {
        if (s->dead || !s->L || ![s.name isEqualToString:name]) continue;
        NSNumber *ref = s.buttonRefs[bid];
        if (!ref) return;
        lua_State *L = s->L;
        int top = lua_gettop(L);
        lua_rawgeti(L, LUA_REGISTRYINDEX, ref.intValue);
        s->sliceStart = nowSec();
        s->depth++;
        int st = lua_pcall(L, 0, 0, 0);
        s->depth--;
        if (st != LUA_OK) [self report:s message:NS(L, -1)];
        lua_settop(L, top);
        return;
    }
}

@end
