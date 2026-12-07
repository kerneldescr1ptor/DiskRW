//
//  DRFilesViewController.h
//  DiskR/W
//

#import <UIKit/UIKit.h>

@interface DRFilesViewController : UITableViewController

/// Pass nil to start at "/" when the exploit has escalated, or at the app
/// home directory otherwise.
- (instancetype)initWithPath:(NSString *)path;

@property (nonatomic, copy) NSString *currentPath;

@end
