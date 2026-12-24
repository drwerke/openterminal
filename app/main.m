// SPDX-License-Identifier: GPL-3.0-or-later
// OpenTerminal: nessuna rete, nessun registro, il contenuto del terminale non va su disco.
#import "OTCommon.h"
#import "OTDiagnose.h"
#import "OTRootViewController.h"
#import "OTSettings.h"
#include <signal.h>

@interface OTAppDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end

@implementation OTAppDelegate {
    UIView *_cover;
    UIBackgroundTaskIdentifier _task;   // 0 = UIBackgroundTaskInvalid
}

- (BOOL)application:(UIApplication *)app didFinishLaunchingWithOptions:(NSDictionary *)options
{
    [OTSettings registerDefaults];
    [app setStatusBarStyle:UIStatusBarStyleBlackOpaque];
    self.window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    self.window.rootViewController = [[OTRootViewController alloc] init];
    [self.window makeKeyAndVisible];
    return YES;
}

// iOS salva un'immagine dello schermo dopo questa chiamata: il terminale viene coperto prima
- (void)applicationDidEnterBackground:(UIApplication *)app
{
    [[UIMenuController sharedMenuController] setMenuVisible:NO];
    if (!_cover) {
        UILabel *l = [[UILabel alloc] initWithFrame:self.window.bounds];
        l.text = @"OpenTerminal";
        l.textAlignment = NSTextAlignmentCenter;
        l.textColor = [UIColor grayColor];
        l.backgroundColor = [UIColor blackColor];
        l.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        _cover = l;
    }
    _cover.frame = self.window.bounds;
    [self.window addSubview:_cover];
    _task = [app beginBackgroundTaskWithExpirationHandler:^{ [self endTask]; }];
}

- (void)endTask
{
    if (_task != UIBackgroundTaskInvalid) [[UIApplication sharedApplication] endBackgroundTask:_task];
    _task = UIBackgroundTaskInvalid;
}

- (void)applicationWillEnterForeground:(UIApplication *)app
{
    [_cover removeFromSuperview];
    [self endTask];
}
@end

int main(int argc, char **argv)
{
    signal(SIGPIPE, SIG_IGN);
    @autoreleasepool {
        if (argc > 1 && !strcmp(argv[1], "--diagnose")) {
            [OTSettings registerDefaults];
            return OTRunDiagnose();
        }
        return UIApplicationMain(argc, argv, nil, NSStringFromClass([OTAppDelegate class]));
    }
}
