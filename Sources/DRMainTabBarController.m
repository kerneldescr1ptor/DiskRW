//
//  DRMainTabBarController.m
//  DiskR/W
//

#import "DRMainTabBarController.h"
#import "DRFilesViewController.h"
#import "DRRootViewController.h"
#import "DRExploitManager.h"

@interface DRMainTabBarController ()
@property (nonatomic, assign) BOOL didAutoSelectFiles;
@end

@implementation DRMainTabBarController

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)viewDidLoad {
    [super viewDidLoad];

    self.view.backgroundColor = [UIColor blackColor];

    // Monochrome navigation bar: black background, white text.
    UINavigationBarAppearance *navigationAppearance = [[UINavigationBarAppearance alloc] init];
    [navigationAppearance configureWithOpaqueBackground];
    navigationAppearance.backgroundColor = [UIColor blackColor];
    navigationAppearance.shadowColor = [UIColor colorWithWhite:0.16 alpha:1.0];
    navigationAppearance.titleTextAttributes = @{NSForegroundColorAttributeName: [UIColor whiteColor]};
    navigationAppearance.largeTitleTextAttributes = @{NSForegroundColorAttributeName: [UIColor whiteColor]};

    UINavigationBar *navigationBar = [UINavigationBar appearance];
    navigationBar.standardAppearance = navigationAppearance;
    navigationBar.scrollEdgeAppearance = navigationAppearance;
    navigationBar.compactAppearance = navigationAppearance;
    navigationBar.tintColor = [UIColor whiteColor];

    DRFilesViewController *files = [[DRFilesViewController alloc] init];
    UINavigationController *filesNavigation =
        [[UINavigationController alloc] initWithRootViewController:files];
    filesNavigation.navigationBar.prefersLargeTitles = NO;
    filesNavigation.tabBarItem =
        [[UITabBarItem alloc] initWithTitle:@"File Manager"
                                     image:[UIImage systemImageNamed:@"folder"]
                             selectedImage:[UIImage systemImageNamed:@"folder.fill"]];

    DRRootViewController *kernel = [[DRRootViewController alloc] init];
    UINavigationController *kernelNavigation =
        [[UINavigationController alloc] initWithRootViewController:kernel];
    kernelNavigation.navigationBar.prefersLargeTitles = NO;
    kernelNavigation.tabBarItem =
        [[UITabBarItem alloc] initWithTitle:@"Kernel"
                                     image:[UIImage systemImageNamed:@"memorychip"]
                             selectedImage:[UIImage systemImageNamed:@"memorychip"]];

    self.viewControllers = @[filesNavigation, kernelNavigation];
    self.selectedIndex = 1; // show the exploit log first

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(exploitStateChanged:)
                                                 name:DRExploitStateChangedNotification
                                               object:nil];

    // Monochrome tab bar: black background, gray inactive, white active.
    UITabBarAppearance *appearance = [[UITabBarAppearance alloc] init];
    [appearance configureWithOpaqueBackground];
    appearance.backgroundColor = [UIColor blackColor];
    appearance.shadowColor = [UIColor colorWithWhite:0.16 alpha:1.0];

    UITabBarItemAppearance *itemAppearance = [[UITabBarItemAppearance alloc] init];
    itemAppearance.normal.iconColor = [UIColor colorWithWhite:0.50 alpha:1.0];
    itemAppearance.normal.titleTextAttributes =
        @{NSForegroundColorAttributeName: [UIColor colorWithWhite:0.50 alpha:1.0]};
    itemAppearance.selected.iconColor = [UIColor whiteColor];
    itemAppearance.selected.titleTextAttributes =
        @{NSForegroundColorAttributeName: [UIColor whiteColor]};
    appearance.stackedLayoutAppearance = itemAppearance;
    appearance.inlineLayoutAppearance = itemAppearance;
    appearance.compactInlineLayoutAppearance = itemAppearance;

    self.tabBar.standardAppearance = appearance;
    self.tabBar.scrollEdgeAppearance = appearance;
    self.tabBar.tintColor = [UIColor whiteColor];
    self.tabBar.unselectedItemTintColor = [UIColor colorWithWhite:0.50 alpha:1.0];

    [[DRExploitManager shared] start];
}

- (void)exploitStateChanged:(NSNotification *)notification {
    if (self.didAutoSelectFiles) return;
    if ([DRExploitManager shared].escalated) {
        self.didAutoSelectFiles = YES;
        self.selectedIndex = 0; // reveal the File Manager once access is ready
    }
}

@end
