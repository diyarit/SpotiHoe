// Portions adapted from SpyGdev/Clover, commit 3c1fc529d5a4b653ba562360229e7c3407057da1 (GPL-3.0).
// Workshop JSON packages (manifest and generated MSL) and standalone .metal files.
// The renderer receives host-independent frames and line geometry from the live view.
//
// A standalone .metal file is a player shader; a sidecar
// .json next to it names it and picks the spot:
//
//     { "name": "Aurora", "kind": "player" | "tabbar" | "lyrics" | "lock_screen",
//       "params": [ { "id": "backdrop", "label": "Print strength", "type": "float",
//                     "min": 0, "max": 1, "default": 0.6, "step": 0.05 } ] }
//
// Subfolders Player/, TabBar/, Lyrics/ and LockScreen/ pick the spot without a sidecar.
#import <UIKit/UIKit.h>

// The master switch and one key per spot, holding the picked shader's identifier ("off" when unset).
#define SGKeyShaderPort       @"spotihoe.shaderport"
#define SGKeyShaderPortPlayer @"spotihoe.shaderport.player"
#define SGKeyShaderPortTabBar @"spotihoe.shaderport.tabbar"
#define SGKeyShaderPortLyrics @"spotihoe.shaderport.lyrics"
#define SGKeyShaderPortLockScreen @"spotihoe.shaderport.lockscreen"

typedef NS_ENUM(NSInteger, SGShaderPortSpot) {
    SGShaderPortSpotPlayer = 0,
    SGShaderPortSpotTabBar = 1,
    SGShaderPortSpotLyrics = 2,
    SGShaderPortSpotLockScreen = 3,
};

@class SGModSection;
#define SGCloverVersion @"0.0.1"
#define SGCloverSymbol @"suit.club.fill"
UIImage *SGCloverTile(void);
NSArray<SGModSection *> *SGShaderPortSections(void);
extern NSNotificationName const SGShaderPortDidChangeNotification;
extern NSNotificationName const SGShaderPortPaletteReadyNotification;
void SGShaderPortChanged(void);

// One declared parameter of one shader, straight out of the sidecar's schema.
@interface SGPortShaderParam : NSObject
@property (nonatomic, copy) NSString *identifier;
@property (nonatomic, copy) NSString *label;
@property (nonatomic) float minimum, maximum, value, initial, step;
@property (nonatomic) NSUInteger slot;
@property (nonatomic) BOOL color, toggle;
@property (nonatomic, copy) NSString *preference;
@property (nonatomic, copy) NSArray<NSString *> *options;   // set: the values are the index
@end

// One imported shader file, as the library holds it.
@interface SGPortShader : NSObject
@property (nonatomic, copy) NSString *identifier;   // package id, or standalone file stem
@property (nonatomic, copy) NSString *name;         // shown in the pickers
@property (nonatomic) SGShaderPortSpot spot;
@property (nonatomic, copy) NSString *source;       // the MSL text, loaded lazily for file-backed shaders
@property (nonatomic, copy) NSURL *sourceURL;
@property (nonatomic, copy) NSArray<SGPortShaderParam *> *params;
@property (nonatomic, copy) NSDictionary *manifest;
@property (nonatomic, copy) NSDictionary *lockStyle;
@property (nonatomic) BOOL workshop;
@property (nonatomic, copy) NSDictionary<NSNumber *, NSURL *> *imageFiles;
@property (nonatomic) BOOL linePass, backgroundPass;
@property (nonatomic, readonly) BOOL drawsBackground;
@property (nonatomic) float fps, scale, backgroundScale;
@property (nonatomic, copy) NSString *problem;      // nil while the file is whole
@property (nonatomic, copy) NSString *clipStatus;   // Lock Screen picker, main thread only
@end

// What the higher look hands the engine: the accent and the cover, refreshed as they change.
// A registry the layer rules allow: declared here, filled from Redesigned/ShaderPort.
@class SPTPlayerTrack;
@interface SGShaderPortFeed : NSObject
@property (nonatomic, strong) UIColor *accent;      // nil: the engine's neutral
@property (nonatomic, strong) UIColor *color0, *color1, *color2;
@property (nonatomic, strong) UIImage *artwork;
@property (nonatomic, copy) NSString *trackURI;
@property (nonatomic, copy) NSString *artworkID;
@property (nonatomic, copy) NSArray<NSString *> *labels;
+ (NSArray<NSString *> *)labelsForTrack:(SPTPlayerTrack *)track;
- (SGShaderPortFeed *)movieSnapshotForURI:(NSString *)uri labels:(NSArray<NSString *> *)labels
                                replacing:(SGShaderPortFeed *)previous;
@end

BOOL SGShaderPortOn(void);
SGPortShader *SGShaderPortLockPick(void);
void SGShaderPortSetPick(SGShaderPortSpot spot, NSString *identifier);

// The folder the files import into, created on first scan.
NSString *SGShaderPortImportDir(void);
// The imported shaders, scanned once and kept; rescan after files change.
NSArray<SGPortShader *> *SGShaderPortLibrary(void);
void SGShaderPortReloadLibrary(void);
SGPortShader *SGShaderPortRead(NSURL *url, SGShaderPortSpot folderSpot);
void SGShaderPortImport(void);
// The library of one spot, in file-name order.
NSArray<SGPortShader *> *SGShaderPortShadersForSpot(SGShaderPortSpot spot);
// The picked shader of a spot: the SGPortShader for the stored identifier, nil for off or gone.
SGPortShader *SGShaderPortPick(SGShaderPortSpot spot);
NSString *SGShaderPortPickIdentifier(SGShaderPortSpot spot);
NSString *SGShaderPortPickName(SGShaderPortSpot spot);

// Each host owns its own view. Layout and preference changes are handled on main.
void SGShaderPortAttach(UIView *host, SGShaderPortSpot spot, BOOL onTop);
void SGShaderPortPrepare(SGShaderPortSpot spot, SGPortShader *shader);
BOOL SGShaderPortReplacesCover(UIView *host);
// The shader view on `host` while it is drawing, otherwise nil. Ink reads the shader's own frame.
UIView *SGShaderPortInkView(UIView *host);
// `rect` is in `host` coordinates. On YES, completes on main with top-down sRGB RGBA8 of
// `columns` by `rows` cells, valid during the call, or NULL on failure.
BOOL SGShaderPortReadInk(UIView *host, CGRect rect, NSUInteger columns, NSUInteger rows,
                         void (^completion)(const uint8_t *pixels));
SGShaderPortFeed *SGShaderPortCurrentFeed(void);
// Called on main. A clip is rendered only in the foreground, then reused by MediaPlayer.
void SGShaderPortLockClip(SGPortShader *shader, SGShaderPortFeed *feed, void (^done)(NSURL *file));
void SGShaderPortCancelLockClip(void);
