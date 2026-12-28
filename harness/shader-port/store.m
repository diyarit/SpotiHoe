#import "Shared/ShaderPort/SGPortRenderer.h"
#import "Shared/AnimatedArtwork/AnimatedArtwork.h"
#import "../harness-wait.h"

static NSURL *root;
#define NSSearchPathForDirectoriesInDomains(directory, domain, expand) @[root.path]
#import "Shared/ShaderPort/SGShaderPortStore.m"
#undef NSSearchPathForDirectoriesInDomains
#import "Shared/ShaderPort/SGPortImport.m"
NSData *CloverDraftPackage(NSData *zip, NSString **problem) { HARNESS_FAIL(@"unexpected draft"); }
void SGPresentDark(UIViewController *controller) { HARNESS_FAIL(@"unexpected presentation"); }
UIViewController *SGTopController(void) { HARNESS_FAIL(@"unexpected presentation"); }
void SGShaderPortPrepare(SGShaderPortSpot spot, SGPortShader *shader) { HARNESS_FAIL(@"unexpected warmup"); }
NSURL *SGDataRoot(NSSearchPathDirectory directory) { return root; }
BOOL SGFlag(NSString *key, BOOL fallback) { return fallback; }
void SGPrefsChanged(void) {}
NSString *SGL(NSString *key, NSString *english) { return english; }
SGPortFrame SGPortSnapshot(CGSize size, CGFloat scale) {
    return (SGPortFrame){.size = size, .scale = scale};
}

int main(int argc, char **argv) { @autoreleasepool {
    if (argc != 3) return 2;
    root = [NSURL fileURLWithPath:@(argv[1]) isDirectory:YES];
    NSFileManager *manager = NSFileManager.defaultManager;
    NSURL *folder = [[NSURL fileURLWithPath:SGShaderPortImportDir()] URLByAppendingPathComponent:@"Player/Companion" isDirectory:YES];
    HARNESS_CHECK([manager createDirectoryAtURL:folder withIntermediateDirectories:YES attributes:nil error:nil]);
    SGShaderPortFeed *feed = [SGShaderPortFeed new];
    feed.trackURI = @"fresh";
    NSURL *asset = [folder URLByAppendingPathComponent:@"image.png"];
    UIGraphicsImageRenderer *image = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(4, 4)];
    feed.artwork = [image imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        [UIColor.redColor setFill]; UIRectFill(CGRectMake(0, 0, 4, 4));
    }];
    HARNESS_CHECK([UIImagePNGRepresentation(feed.artwork) writeToURL:asset atomically:YES]);
    feed.artworkID = @"old";
    feed.color0 = UIColor.redColor;
    NSMutableDictionary *package = [NSJSONSerialization JSONObjectWithData:[NSData dataWithContentsOfFile:@(argv[2])]
        options:NSJSONReadingMutableContainers error:nil];
    package[@"shader"][@"manifest"][@"kind"] = @"lock_screen";
    package[@"shader"][@"manifest"][@"images"] = @[@{@"slot":@0, @"file":@"image.png"}];
    NSURL *source = [root URLByAppendingPathComponent:@"Companion.json"];
    HARNESS_CHECK([[NSJSONSerialization dataWithJSONObject:package options:0 error:nil] writeToURL:source atomically:YES]);
    NSString *problem = nil;
    SGPortShader *installed = installFile(source, &problem);
    if (!installed) HARNESS_FAIL(@"install: %@", problem);
    SGShaderPortReloadLibrary();
    SGShaderPortSetPick(SGShaderPortSpotLockScreen, installed.identifier);
    SGPortShader *shader = SGShaderPortPick(SGShaderPortSpotLockScreen);
    HARNESS_CHECK([shader.imageFiles[@0] isEqual:asset]);
    HARNESS_CHECK(![manager fileExistsAtPath:SGMotionMadeFile(@"fresh").URLByDeletingLastPathComponent.path]);
    __block NSURL *leased;
    __block BOOL finished = NO;
    SGShaderPortLockClip(shader, feed, ^(NSURL *file) { leased = file; finished = YES; });
    HARNESS_AWAIT(finished);
    HARNESS_CHECK(leased && [manager fileExistsAtPath:leased.path]);
    SGShaderPortFeed *snapshot = [feed movieSnapshotForURI:@"fresh" labels:@[] replacing:nil];
    HARNESS_CHECK(![feed movieSnapshotForURI:@"fresh" labels:@[] replacing:snapshot]);
    UIImage *replacement = [image imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        [UIColor.blueColor setFill]; UIRectFill(CGRectMake(0, 0, 4, 4));
    }];
    HARNESS_CHECK([UIImagePNGRepresentation(replacement) writeToURL:asset atomically:YES]);
    finished = NO;
    SGShaderPortLockClip(shader, feed, ^(NSURL *file) {
        HARNESS_CHECK(file && ![file isEqual:leased]);
        finished = YES;
    });
    HARNESS_AWAIT(finished);
    feed.artwork = replacement;
    feed.artworkID = @"new";
    HARNESS_CHECK([feed movieSnapshotForURI:@"fresh" labels:@[] replacing:snapshot].artwork == replacement);

    NSURL *late = SGMotionMadeFile(@"in-flight");
    dispatch_semaphore_t resume = dispatch_semaphore_create(0);
    __block BOOL cleared = NO, started = NO;
    SGMotionMakeFile(late, ^BOOL {
        dispatch_async(dispatch_get_main_queue(), ^{ started = YES; });
        HARNESS_CHECK(!dispatch_semaphore_wait(resume, dispatch_time(DISPATCH_TIME_NOW, HarnessWaitSeconds * NSEC_PER_SEC)));
        return [@"movie" writeToURL:late atomically:YES encoding:NSUTF8StringEncoding error:nil];
    }, ^(BOOL ok) { HARNESS_CHECK(!ok); });
    HARNESS_AWAIT(started);
    SGMotionStoreClear(^(BOOL ok) { HARNESS_CHECK(ok); cleared = YES; });
    dispatch_semaphore_signal(resume);
    HARNESS_AWAIT(cleared);
    HARNESS_CHECK([manager fileExistsAtPath:leased.path] && ![manager fileExistsAtPath:late.path]);
    NSLog(@"Fresh motion store, active lease and clear during encode passed");
    return 0;
} }
