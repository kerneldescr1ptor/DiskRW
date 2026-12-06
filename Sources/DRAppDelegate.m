//
//  DRAppDelegate.m
//  DiskR/W
//

#import "DRAppDelegate.h"
#import "DRRootViewController.h"

@implementation DRAppDelegate

- (BOOL)application:(UIApplication *)application
        didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    self.window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    self.window.backgroundColor = [UIColor blackColor];
    self.window.rootViewController = [[DRRootViewController alloc] init];
    [self.window makeKeyAndVisible];
    return YES;
}

@end
