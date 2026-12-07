//
//  DRPermissionsViewController.h
//  DiskR/W
//
//  Read/write/execute permission editor (chmod) for files and folders.
//

#import <UIKit/UIKit.h>

@interface DRPermissionsViewController : UITableViewController

- (instancetype)initWithPath:(NSString *)path title:(NSString *)title;

@end
