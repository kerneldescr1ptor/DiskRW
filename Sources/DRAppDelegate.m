//
//  DRAppDelegate.m
//  DiskR/W
//

#import "DRAppDelegate.h"
#import "DRMainTabBarController.h"

@implementation DRAppDelegate

- (BOOL)application:(UIApplication *)application
        didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    self.window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    self.window.backgroundColor = [UIColor blackColor];
    self.window.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.window.tintColor = [UIColor whiteColor];
    self.window.rootViewController = [[DRMainTabBarController alloc] init];
    [self.window makeKeyAndVisible];
    return YES;
}

@end
