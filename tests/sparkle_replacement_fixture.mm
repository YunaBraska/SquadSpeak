#import <Cocoa/Cocoa.h>
#import <Sparkle/Sparkle.h>

static NSString *resultPath;

static void record(NSDictionary *proof) {
    NSData *data = [NSJSONSerialization dataWithJSONObject:proof options:0 error:nil];
    [data writeToFile:resultPath atomically:YES];
}

static void rejected(NSError *error) {
    NSMutableArray *codes = [NSMutableArray array];
    for (NSError *current = error; current; current = current.userInfo[NSUnderlyingErrorKey]) {
        if ([current.domain isEqualToString:SUSparkleErrorDomain]) [codes addObject:@(current.code)];
    }
    NSLog(@"Update rejected: %@", error);
    record(@{@"event": @"rejected", @"codes": codes});
    dispatch_async(dispatch_get_main_queue(), ^{ [NSApp terminate:nil]; });
}

@interface FixtureDriver : NSObject <SPUUserDriver>
@property BOOL externalUpdate;
@end
@implementation FixtureDriver
- (void)showUpdatePermissionRequest:(SPUUpdatePermissionRequest *)request reply:(void (^)(SUUpdatePermissionResponse *))reply { reply([[SUUpdatePermissionResponse alloc] initWithAutomaticUpdateChecks:YES sendSystemProfile:NO]); }
- (void)showUserInitiatedUpdateCheckWithCancellation:(void (^)(void))cancellation {}
- (void)showUpdateFoundWithAppcastItem:(SUAppcastItem *)item state:(SPUUserUpdateState *)state reply:(void (^)(SPUUserUpdateChoice))reply { reply(SPUUserUpdateChoiceInstall); }
- (void)showUpdateReleaseNotesWithDownloadData:(SPUDownloadData *)data {}
- (void)showUpdateReleaseNotesFailedToDownloadWithError:(NSError *)error { rejected(error); }
- (void)showUpdateNotFoundWithError:(NSError *)error acknowledgement:(void (^)(void))acknowledgement { acknowledgement(); rejected(error); }
- (void)showUpdaterError:(NSError *)error acknowledgement:(void (^)(void))acknowledgement { acknowledgement(); rejected(error); }
- (void)showDownloadInitiatedWithCancellation:(void (^)(void))cancellation {}
- (void)showDownloadDidReceiveExpectedContentLength:(uint64_t)length {}
- (void)showDownloadDidReceiveDataOfLength:(uint64_t)length {}
- (void)showDownloadDidStartExtractingUpdate {}
- (void)showExtractionReceivedProgress:(double)progress {}
- (void)showReadyToInstallAndRelaunch:(void (^)(SPUUserUpdateChoice))reply { reply(SPUUserUpdateChoiceInstall); }
- (void)showInstallingUpdateWithApplicationTerminated:(BOOL)terminated retryTerminatingApplication:(void (^)(void))retry { if (!terminated) retry(); }
- (void)showUpdateInstalledAndRelaunched:(BOOL)relaunched acknowledgement:(void (^)(void))acknowledgement {
    acknowledgement();
    if (self.externalUpdate) {
        record(@{@"event": @"installed"});
        dispatch_async(dispatch_get_main_queue(), ^{ [NSApp terminate:nil]; });
    }
}
- (void)dismissUpdateInstallation {}
- (void)showUpdateInFocus {}
@end

@interface FixtureFeed : NSObject <SPUUpdaterDelegate>
@property(copy) NSString *url;
@end
@implementation FixtureFeed
- (NSString *)feedURLStringForUpdater:(SPUUpdater *)updater { return self.url; }
@end

int main(int argc, const char* argv[]) {
    @autoreleasepool {
        if (argc != 1 && argc != 4) return 2;
        NSApplication *application = NSApplication.sharedApplication;
        application.activationPolicy = NSApplicationActivationPolicyProhibited;
        const BOOL external = argc == 4;
        // Exercise the real installed app's framework and signing policy. This
        // driver only replaces user interaction and chooses the loopback feed.
        NSBundle *bundle = external ? [NSBundle bundleWithPath:@(argv[1])] : NSBundle.mainBundle;
        resultPath = external ? @(argv[3]) : [bundle objectForInfoDictionaryKey:@"FixtureResult"];
        if (!bundle || !resultPath) return 2;
        NSString *markerPath = [bundle pathForResource:@"replacement-proof" ofType:@"txt"];
        if (!external && markerPath) {
            NSString *marker = [NSString stringWithContentsOfFile:markerPath encoding:NSUTF8StringEncoding error:nil];
            record(@{@"event": @"relaunched", @"version": [bundle objectForInfoDictionaryKey:@"CFBundleVersion"], @"marker": marker});
            return 0;
        }
        FixtureDriver *driver = [FixtureDriver new];
        driver.externalUpdate = external;
        __attribute__((objc_precise_lifetime)) FixtureFeed *feed = external ? [FixtureFeed new] : nil;
        if (external) feed.url = @(argv[2]);
        SPUUpdater *updater = [[SPUUpdater alloc] initWithHostBundle:bundle applicationBundle:bundle userDriver:driver delegate:feed];
        NSError *error = nil;
        if (![updater startUpdater:&error]) { rejected(error); return 2; }
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (external ? 120 : 40) * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            record(@{@"event": @"timeout"});
            [application terminate:nil];
        });
        [updater checkForUpdates];
        [application run];
    }
    return 0;
}
