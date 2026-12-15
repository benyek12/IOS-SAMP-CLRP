// Mesin skrip Lua untuk SAMP CLRP iOS.
// Skrip .lua dijalankan oleh interpreter Lua 5.4 (lisensi MIT) yang ikut di dalam app,
// jadi tidak ada kode mesin baru yang dimuat saat berjalan. API-nya meniru sebagian
// MoonLoader / SAMP.Lua supaya skrip sederhana dari Android bisa dipakai.
// Semua method dipanggil dari main thread.

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface LuaButton : NSObject
@property (nonatomic, readonly) NSString *key;    // "skrip#id"
@property (nonatomic, readonly) NSString *label;
@end

@interface LuaHost : NSObject

// --- jembatan ke app (diisi dari Swift) ---
@property (nonatomic, copy, nullable) void (^addChat)(NSString *text, uint32_t rgb);
@property (nonatomic, copy, nullable) void (^sendChat)(NSString *text);
@property (nonatomic, copy, nullable) void (^dialogResponse)(int dialogId, int button, int listItem, NSString *input);
@property (nonatomic, copy, nullable) NSString *_Nullable (^playerName)(int playerId);
@property (nonatomic, copy, nullable) int (^localId)(void);
@property (nonatomic, copy, nullable) NSArray<NSNumber *> * (^localPos)(void);   // x, y, z, angle
@property (nonatomic, copy, nullable) NSArray<NSNumber *> * (^localStats)(void); // health, armour, money
@property (nonatomic, copy, nullable) BOOL (^connected)(void);
@property (nonatomic, copy, nullable) void (^gameText)(NSString *text, int ms, int style);
@property (nonatomic, copy, nullable) void (^log)(NSString *line);
@property (nonatomic, copy, nullable) void (^buttonsChanged)(void);

@property (nonatomic, readonly) NSArray<LuaButton *> *buttons;
@property (nonatomic, readonly) NSArray<NSString *> *runningScripts;

/// Memuat ulang semua skrip. Tiap entri: @{@"name": nama berkas, @"source": isi skrip}.
- (void)startScripts:(NSArray<NSDictionary<NSString *, NSString *> *> *)scripts;
- (void)stopAll;
/// Dipanggil berkala (sekitar 20 kali per detik) untuk menjalankan wait() dan lua_thread.
- (void)tick;

// --- kejadian; nilai NO berarti skrip memblokirnya ---
/// Pesan dari server. Skrip boleh mengubah warna dan teks.
- (BOOL)serverMessageColor:(uint32_t *)rgb text:(NSString *_Nonnull *_Nonnull)text;
/// Teks chat biasa yang akan dikirim pemain.
- (BOOL)filterSendChat:(NSString *_Nonnull *_Nonnull)text;
/// Perintah "/..." yang akan dikirim pemain.
- (BOOL)filterSendCommand:(NSString *_Nonnull *_Nonnull)text;
/// Perintah lokal yang didaftarkan skrip (sampRegisterChatCommand). YES kalau sudah ditangani.
- (BOOL)runLocalCommand:(NSString *)text;
- (BOOL)showDialogId:(int)dialogId style:(int)style title:(NSString *_Nonnull *_Nonnull)title
             button1:(NSString *_Nonnull *_Nonnull)b1 button2:(NSString *_Nonnull *_Nonnull)b2
                text:(NSString *_Nonnull *_Nonnull)text;
- (BOOL)gameTextStyle:(int)style time:(int)ms text:(NSString *_Nonnull *_Nonnull)text;
- (void)spawned;
- (void)joined;
- (void)pressButton:(NSString *)key;

@end

NS_ASSUME_NONNULL_END
