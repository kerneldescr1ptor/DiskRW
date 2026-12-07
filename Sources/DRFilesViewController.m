//
//  DRFilesViewController.m
//  DiskR/W
//
//  A Filza-style file browser built with UIKit. The feature set is ported
//  from Lara's SwiftUI file manager: directory navigation, copy/paste,
//  rename, delete, new folder/file, info, share, QuickLook preview, text
//  editing, sorting, hidden files, app-name display and path jumping.
//

#import "DRFilesViewController.h"
#import "DRExploitManager.h"
#import "DRFileSystem.h"
#import "DRFileInfoViewController.h"
#import "DRPermissionsViewController.h"
#import "DRTextEditorViewController.h"

#import <QuickLook/QuickLook.h>

#include <sys/stat.h>
#include <errno.h>
#include <string.h>
#include <stdlib.h>
#include <unistd.h>

#pragma mark - Preview item

@interface DRPreviewItem : NSObject <QLPreviewItem>
@property (nonatomic, strong) NSURL *previewItemURL;
@property (nonatomic, copy) NSString *previewItemTitle;
@end

@implementation DRPreviewItem
@end

#pragma mark - Files view controller

@interface DRFilesViewController () <UISearchResultsUpdating, QLPreviewControllerDataSource>

@property (nonatomic, strong) NSArray<DRFileEntry *> *allItems;
@property (nonatomic, strong) NSArray<DRFileEntry *> *shownItems;
@property (nonatomic, copy) NSString *loadError;

@property (nonatomic, strong) UISearchController *searchController;
@property (nonatomic, strong) UIRefreshControl *refreshControl;
@property (nonatomic, strong) dispatch_queue_t loadQueue;
@property (nonatomic, assign) NSUInteger loadGeneration;

@property (nonatomic, assign) BOOL showHidden;
@property (nonatomic, assign) BOOL sortAscending;
@property (nonatomic, assign) BOOL didAutoSwitchToRoot;

@property (nonatomic, strong) UIView *lockedView;
@property (nonatomic, strong) UILabel *lockedLabel;
@property (nonatomic, strong) UIActivityIndicatorView *lockedSpinner;

@property (nonatomic, strong) DRPreviewItem *previewItem;

@end

@implementation DRFilesViewController

- (instancetype)initWithPath:(NSString *)path {
    self = [super initWithStyle:UITableViewStylePlain];
    if (self) {
        _currentPath = [path copy];
        _loadQueue = dispatch_queue_create("com.diskrw.files.browse", DISPATCH_QUEUE_SERIAL);
    }
    return self;
}

- (instancetype)init {
    return [self initWithPath:nil];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)viewDidLoad {
    [super viewDidLoad];

    DRExploitManager *manager = [DRExploitManager shared];
    if (self.currentPath.length == 0) {
        self.currentPath = manager.escalated ? @"/" : NSHomeDirectory();
        self.didAutoSwitchToRoot = manager.escalated;
    }

    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    self.showHidden = [defaults objectForKey:@"DRShowHidden"] ? [defaults boolForKey:@"DRShowHidden"] : YES;
    self.sortAscending = [defaults objectForKey:@"DRSortAscending"] ? [defaults boolForKey:@"DRSortAscending"] : YES;

    self.view.backgroundColor = [UIColor blackColor];
    self.tableView.backgroundColor = [UIColor blackColor];
    self.tableView.separatorColor = [UIColor colorWithWhite:0.16 alpha:1.0];
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 60.0;
    self.tableView.separatorInset = UIEdgeInsetsMake(0, 54, 0, 0);

    self.refreshControl = [[UIRefreshControl alloc] init];
    [self.refreshControl addTarget:self action:@selector(handleRefresh) forControlEvents:UIControlEventValueChanged];
    self.tableView.refreshControl = self.refreshControl;

    self.searchController = [[UISearchController alloc] initWithSearchResultsController:nil];
    self.searchController.searchResultsUpdater = self;
    self.searchController.obscuresBackgroundDuringPresentation = NO;
    self.searchController.searchBar.placeholder = @"Search this folder";
    self.navigationItem.searchController = self.searchController;
    self.navigationItem.hidesSearchBarWhenScrolling = NO;
    self.definesPresentationContext = YES;

    UIBarButtonItem *menu =
        [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"ellipsis.circle"]
                                         style:UIBarButtonItemStylePlain
                                        target:self
                                        action:@selector(showActions:)];
    self.navigationItem.rightBarButtonItem = menu;

    [self buildLockedView];
    [self updateAccessState];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(exploitStateChanged:)
                                                 name:DRExploitStateChangedNotification
                                               object:nil];

    [self updateTitle];
    [self reloadData];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self updateTitle];
    [self updateAccessState];
    [self reloadData];
}

#pragma mark - Locked (pre-exploit) state

- (void)buildLockedView {
    UIView *host = self.navigationController.view ?: self.view;

    UIView *locked = [[UIView alloc] initWithFrame:CGRectZero];
    locked.translatesAutoresizingMaskIntoConstraints = NO;
    locked.backgroundColor = [UIColor blackColor];
    [host addSubview:locked];

    UIActivityIndicatorView *spinner =
        [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    spinner.translatesAutoresizingMaskIntoConstraints = NO;
    spinner.color = [UIColor colorWithWhite:0.60 alpha:1.0];
    spinner.hidesWhenStopped = NO;
    [locked addSubview:spinner];

    UILabel *label = [[UILabel alloc] initWithFrame:CGRectZero];
    label.translatesAutoresizingMaskIntoConstraints = NO;
    label.numberOfLines = 0;
    label.textAlignment = NSTextAlignmentCenter;
    label.textColor = [UIColor colorWithWhite:0.55 alpha:1.0];
    label.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    label.text = @"Waiting for the kernel exploit…";
    [locked addSubview:label];

    [NSLayoutConstraint activateConstraints:@[
        [locked.topAnchor constraintEqualToAnchor:host.topAnchor],
        [locked.leadingAnchor constraintEqualToAnchor:host.leadingAnchor],
        [locked.trailingAnchor constraintEqualToAnchor:host.trailingAnchor],
        [locked.bottomAnchor constraintEqualToAnchor:host.bottomAnchor],

        [spinner.centerXAnchor constraintEqualToAnchor:locked.centerXAnchor],
        [spinner.centerYAnchor constraintEqualToAnchor:locked.centerYAnchor constant:-18],

        [label.topAnchor constraintEqualToAnchor:spinner.bottomAnchor constant:14],
        [label.leadingAnchor constraintEqualToAnchor:locked.leadingAnchor constant:32],
        [label.trailingAnchor constraintEqualToAnchor:locked.trailingAnchor constant:-32],
    ]];

    self.lockedView = locked;
    self.lockedLabel = label;
    self.lockedSpinner = spinner;
}

- (void)updateAccessState {
    DRExploitManager *manager = [DRExploitManager shared];
    BOOL unlocked = manager.escalated;

    self.tableView.userInteractionEnabled = unlocked;
    self.navigationItem.rightBarButtonItem.enabled = unlocked;
    self.navigationItem.searchController = unlocked ? self.searchController : nil;

    if (self.lockedView == nil) {
        [self buildLockedView];
    }

    if (unlocked) {
        [self.lockedSpinner stopAnimating];
        self.lockedView.hidden = YES;
        return;
    }

    self.lockedView.hidden = NO;
    [self.lockedView.superview bringSubviewToFront:self.lockedView];

    if (manager.running) {
        self.lockedLabel.text = @"Waiting for the kernel exploit…";
        [self.lockedSpinner startAnimating];
    } else if (!manager.ready) {
        self.lockedLabel.text = @"The kernel exploit did not complete.\nFile Manager is unavailable.";
        [self.lockedSpinner stopAnimating];
    } else {
        self.lockedLabel.text = @"Enabling filesystem access…";
        [self.lockedSpinner startAnimating];
    }
}

- (void)exploitStateChanged:(NSNotification *)notification {
    DRExploitManager *manager = [DRExploitManager shared];
    [self updateAccessState];

    if (manager.escalated && !self.didAutoSwitchToRoot &&
        [self.currentPath isEqualToString:NSHomeDirectory()]) {
        self.didAutoSwitchToRoot = YES;
        self.currentPath = @"/";
        [self reloadData];
    }
}

#pragma mark - Loading

- (NSString *)trimmedQuery {
    NSString *text = self.searchController.searchBar.text ?: @"";
    return [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

- (void)handleRefresh {
    [self reloadData];
}

- (void)reloadData {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self reloadData];
        });
        return;
    }

    if (self.currentPath.length == 0) {
        self.currentPath = [DRExploitManager shared].escalated ? @"/" : NSHomeDirectory();
    }

    self.loadGeneration++;
    NSUInteger generation = self.loadGeneration;
    NSString *path = [self.currentPath copy];

    dispatch_async(self.loadQueue, ^{
        NSString *error = nil;
        NSArray<DRFileEntry *> *items = DRListDirectory(path, &error);

        dispatch_async(dispatch_get_main_queue(), ^{
            if (generation != self.loadGeneration) return;
            self.allItems = items;
            self.loadError = error;
            [self applyFilter];
            [self updateTitle];
            [self.refreshControl endRefreshing];
        });
    });
}

- (void)applyFilter {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self applyFilter];
        });
        return;
    }

    NSString *query = [self trimmedQuery];
    BOOL showHidden = self.showHidden;
    BOOL ascending = self.sortAscending;

    NSMutableArray<DRFileEntry *> *shown = [NSMutableArray array];
    for (DRFileEntry *entry in self.allItems) {
        if (!showHidden && [entry.name hasPrefix:@"."]) continue;
        if (query.length > 0) {
            BOOL match = [entry.displayName localizedCaseInsensitiveContainsString:query] ||
                         [entry.path localizedCaseInsensitiveContainsString:query];
            if (!match) continue;
        }
        [shown addObject:entry];
    }

    [shown sortUsingComparator:^NSComparisonResult(DRFileEntry *a, DRFileEntry *b) {
        if (a.isDirectory != b.isDirectory) {
            return a.isDirectory ? NSOrderedAscending : NSOrderedDescending;
        }
        NSComparisonResult result = [a.displayName localizedCaseInsensitiveCompare:b.displayName];
        if (!ascending) {
            if (result == NSOrderedAscending) return NSOrderedDescending;
            if (result == NSOrderedDescending) return NSOrderedAscending;
        }
        return result;
    }];

    self.shownItems = shown;
    [self.tableView reloadData];
    [self updateEmptyView];
}

- (void)updateEmptyView {
    if (self.loadError.length > 0) {
        [self setBackgroundMessage:self.loadError];
        return;
    }
    if (self.shownItems.count > 0) {
        self.tableView.backgroundView = nil;
        return;
    }
    if ([self trimmedQuery].length > 0) {
        [self setBackgroundMessage:@"No matching items."];
    } else if (!self.showHidden && self.allItems.count > 0) {
        [self setBackgroundMessage:@"No visible items. Enable hidden files to show dotfiles."];
    } else {
        [self setBackgroundMessage:@"Directory is empty."];
    }
}

- (void)setBackgroundMessage:(NSString *)message {
    UILabel *label = [[UILabel alloc] initWithFrame:CGRectZero];
    label.text = message;
    label.textColor = [UIColor secondaryLabelColor];
    label.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    label.textAlignment = NSTextAlignmentCenter;
    label.numberOfLines = 0;
    self.tableView.backgroundView = label;
}

- (void)updateTitle {
    if ([self.currentPath isEqualToString:@"/"]) {
        self.title = @"/";
    } else {
        self.title = [self.currentPath lastPathComponent];
    }
    self.navigationItem.prompt = self.currentPath;
}

#pragma mark - Table data source

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return 1;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.shownItems.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    DRFileEntry *entry = self.shownItems[indexPath.row];

    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"DRFileCell"];
    if (cell == nil) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle
                                      reuseIdentifier:@"DRFileCell"];
    }

    cell.textLabel.text = entry.displayName;
    cell.textLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    cell.textLabel.textColor = [entry.name hasPrefix:@"."] ? [UIColor secondaryLabelColor] : [UIColor labelColor];

    NSString *detail = nil;
    if ([self trimmedQuery].length > 0) {
        detail = entry.path;
    } else if (entry.isApp && entry.appUDID.length > 0) {
        detail = entry.appUDID;
    } else if (entry.isSymlink) {
        detail = entry.symlinkTarget.length > 0
               ? [NSString stringWithFormat:@"→ %@", entry.symlinkTarget]
               : @"Symbolic link";
    } else if (entry.isDirectory) {
        detail = @"Folder";
    } else {
        detail = DRHumanSize(entry.fileSize);
    }

    cell.detailTextLabel.text = detail;
    cell.detailTextLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleCaption1];
    cell.detailTextLabel.textColor = [UIColor secondaryLabelColor];
    cell.detailTextLabel.lineBreakMode = NSLineBreakByTruncatingMiddle;

    cell.imageView.image = [UIImage systemImageNamed:DRFileIconName(entry.path, entry.isDirectory)];
    cell.backgroundColor = [UIColor blackColor];
    cell.imageView.tintColor = entry.isDirectory ? [UIColor colorWithWhite:0.85 alpha:1.0]
                                                 : [UIColor colorWithWhite:0.60 alpha:1.0];
    cell.imageView.preferredSymbolConfiguration =
        [UIImageSymbolConfiguration configurationWithPointSize:22 weight:UIImageSymbolWeightRegular];

    cell.accessoryType = entry.isDirectory ? UITableViewCellAccessoryDisclosureIndicator
                                           : UITableViewCellAccessoryNone;

    return cell;
}

#pragma mark - Table delegate

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.row >= (NSInteger)self.shownItems.count) return;
    DRFileEntry *entry = self.shownItems[indexPath.row];

    if (entry.isDirectory) {
        DRFilesViewController *controller = [[DRFilesViewController alloc] initWithPath:entry.path];
        [self.navigationController pushViewController:controller animated:YES];
    } else {
        [self openEntry:entry];
    }
}

- (UIContextMenuConfiguration *)tableView:(UITableView *)tableView
    contextMenuConfigurationForRowAtIndexPath:(NSIndexPath *)indexPath
                                        point:(CGPoint)point {
    if (indexPath.row >= (NSInteger)self.shownItems.count) return nil;
    DRFileEntry *entry = self.shownItems[indexPath.row];

    __weak typeof(self) weakSelf = self;
    return [UIContextMenuConfiguration configurationWithIdentifier:nil
                                                    previewProvider:nil
                                                     actionProvider:^UIMenu *(NSArray<UIMenuElement *> *suggestedActions) {
        __strong typeof(weakSelf) self = weakSelf;
        if (self == nil) return nil;

        NSMutableArray<UIMenuElement *> *actions = [NSMutableArray array];

        [actions addObject:[UIAction actionWithTitle:@"Copy"
                                               image:[UIImage systemImageNamed:@"doc.on.doc"]
                                          identifier:nil
                                             handler:^(UIAction *action) {
            [self copyEntry:entry];
        }]];

        [actions addObject:[UIAction actionWithTitle:@"Get Info"
                                               image:[UIImage systemImageNamed:@"info.circle"]
                                          identifier:nil
                                             handler:^(UIAction *action) {
            [self presentInfoForEntry:entry];
        }]];

        [actions addObject:[UIAction actionWithTitle:@"Share"
                                               image:[UIImage systemImageNamed:@"square.and.arrow.up"]
                                          identifier:nil
                                             handler:^(UIAction *action) {
            [self shareEntry:entry];
        }]];

        [actions addObject:[UIAction actionWithTitle:@"Rename"
                                               image:[UIImage systemImageNamed:@"pencil"]
                                          identifier:nil
                                             handler:^(UIAction *action) {
            [self renameEntry:entry];
        }]];

        UIAction *replace = [UIAction actionWithTitle:@"Replace With Clipboard"
                                                image:[UIImage systemImageNamed:@"doc.on.clipboard"]
                                           identifier:nil
                                              handler:^(UIAction *action) {
            [self replaceEntryWithClipboard:entry];
        }];
        replace.attributes = [DRFileClipboard shared].hasItem ? 0 : UIMenuElementAttributesDisabled;
        [actions addObject:replace];

        [actions addObject:[UIAction actionWithTitle:@"Permissions (read/write)"
                                               image:[UIImage systemImageNamed:@"lock.open"]
                                          identifier:nil
                                             handler:^(UIAction *action) {
            [self permissionsEntry:entry];
        }]];

        [actions addObject:[UIAction actionWithTitle:@"Make Writable"
                                               image:[UIImage systemImageNamed:@"pencil.and.outline"]
                                          identifier:nil
                                             handler:^(UIAction *action) {
            [self makeWritableEntry:entry];
        }]];

        [actions addObject:[UIAction actionWithTitle:@"Chmod (octal)"
                                               image:[UIImage systemImageNamed:@"number"]
                                          identifier:nil
                                             handler:^(UIAction *action) {
            [self chmodEntry:entry];
        }]];

        [actions addObject:[UIAction actionWithTitle:@"Chown"
                                               image:[UIImage systemImageNamed:@"person.crop.circle"]
                                          identifier:nil
                                             handler:^(UIAction *action) {
            [self chownEntry:entry];
        }]];

        UIAction *deleteAction = [UIAction actionWithTitle:@"Delete"
                                                     image:[UIImage systemImageNamed:@"trash"]
                                                identifier:nil
                                                   handler:^(UIAction *action) {
            [self confirmDeleteEntry:entry];
        }];
        deleteAction.attributes = UIMenuElementAttributesDestructive;
        [actions addObject:deleteAction];

        return [UIMenu menuWithTitle:entry.displayName children:actions];
    }];
}

- (UISwipeActionsConfiguration *)tableView:(UITableView *)tableView
    trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.row >= (NSInteger)self.shownItems.count) return nil;
    DRFileEntry *entry = self.shownItems[indexPath.row];
    __weak typeof(self) weakSelf = self;

    UIContextualAction *deleteAction =
        [UIContextualAction contextualActionWithStyle:UIContextualActionStyleDestructive
                                                title:@"Delete"
                                              handler:^(UIContextualAction *action, UIView *sourceView, void (^completionHandler)(BOOL)) {
        __strong typeof(weakSelf) self = weakSelf;
        if (self) [self confirmDeleteEntry:entry];
        completionHandler(YES);
    }];
    deleteAction.image = [UIImage systemImageNamed:@"trash"];

    UIContextualAction *infoAction =
        [UIContextualAction contextualActionWithStyle:UIContextualActionStyleNormal
                                                title:@"Info"
                                              handler:^(UIContextualAction *action, UIView *sourceView, void (^completionHandler)(BOOL)) {
        __strong typeof(weakSelf) self = weakSelf;
        if (self) [self presentInfoForEntry:entry];
        completionHandler(YES);
    }];
    infoAction.backgroundColor = [UIColor colorWithWhite:0.25 alpha:1.0];
    infoAction.image = [UIImage systemImageNamed:@"info.circle"];

    return [UISwipeActionsConfiguration configurationWithActions:@[deleteAction, infoAction]];
}

- (UISwipeActionsConfiguration *)tableView:(UITableView *)tableView
    leadingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.row >= (NSInteger)self.shownItems.count) return nil;
    DRFileEntry *entry = self.shownItems[indexPath.row];
    __weak typeof(self) weakSelf = self;

    UIContextualAction *copyAction =
        [UIContextualAction contextualActionWithStyle:UIContextualActionStyleNormal
                                                title:@"Copy"
                                              handler:^(UIContextualAction *action, UIView *sourceView, void (^completionHandler)(BOOL)) {
        __strong typeof(weakSelf) self = weakSelf;
        if (self) [self copyEntry:entry];
        completionHandler(YES);
    }];
    copyAction.backgroundColor = [UIColor colorWithWhite:0.30 alpha:1.0];
    copyAction.image = [UIImage systemImageNamed:@"doc.on.doc"];

    return [UISwipeActionsConfiguration configurationWithActions:@[copyAction]];
}

#pragma mark - Opening files

- (void)openEntry:(DRFileEntry *)entry {
    unsigned long long size = entry.fileSize;
    if (entry.isSymlink || size > (4ULL * 1024ULL * 1024ULL)) {
        [self presentPreviewForPath:entry.path];
        return;
    }

    __weak typeof(self) weakSelf = self;
    dispatch_async(self.loadQueue, ^{
        NSError *error = nil;
        NSData *data = [NSData dataWithContentsOfFile:entry.path options:0 error:&error];

        if (data == nil) {
            dispatch_async(dispatch_get_main_queue(), ^{
                __strong typeof(weakSelf) self = weakSelf;
                [self showAlert:@"Unable to Open" message:error.localizedDescription ?: @"Read failed."];
            });
            return;
        }

        if (DRIsTextData(data)) {
            NSString *text = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
            if (text == nil) {
                text = [[NSString alloc] initWithData:data encoding:NSUTF16StringEncoding];
            }
            dispatch_async(dispatch_get_main_queue(), ^{
                __strong typeof(weakSelf) self = weakSelf;
                if (self == nil) return;
                DRTextEditorViewController *editor =
                    [[DRTextEditorViewController alloc] initWithPath:entry.path initialText:text ?: @""];
                [self.navigationController pushViewController:editor animated:YES];
            });
        } else {
            dispatch_async(dispatch_get_main_queue(), ^{
                __strong typeof(weakSelf) self = weakSelf;
                if (self == nil) return;
                [self presentPreviewForPath:entry.path];
            });
        }
    });
}

- (void)presentPreviewForPath:(NSString *)path {
    DRPreviewItem *item = [[DRPreviewItem alloc] init];
    item.previewItemURL = [NSURL fileURLWithPath:path];
    item.previewItemTitle = [path lastPathComponent];
    self.previewItem = item;

    QLPreviewController *preview = [[QLPreviewController alloc] init];
    preview.dataSource = self;
    [self presentViewController:preview animated:YES completion:nil];
}

- (NSInteger)numberOfPreviewItemsInPreviewController:(QLPreviewController *)controller {
    return self.previewItem ? 1 : 0;
}

- (id<QLPreviewItem>)previewController:(QLPreviewController *)controller
                    previewItemAtIndex:(NSInteger)index {
    return self.previewItem;
}

#pragma mark - File actions

- (void)copyEntry:(DRFileEntry *)entry {
    DRFileClipboard *clipboard = [DRFileClipboard shared];
    clipboard.path = entry.path;
    clipboard.name = entry.name;
    clipboard.isDirectory = entry.isDirectory;
    [self showToast:[NSString stringWithFormat:@"Copied %@", entry.displayName]];
}

- (void)presentInfoForEntry:(DRFileEntry *)entry {
    DRFileInfoViewController *info = [[DRFileInfoViewController alloc] initWithPath:entry.path
                                                                            title:entry.displayName];
    UINavigationController *navigation =
        [[UINavigationController alloc] initWithRootViewController:info];
    [self presentViewController:navigation animated:YES completion:nil];
}

- (void)shareEntry:(DRFileEntry *)entry {
    if (entry.isDirectory) {
        [self showAlert:@"Share Unavailable" message:@"Sharing folders is not supported."];
        return;
    }

    NSURL *url = [NSURL fileURLWithPath:entry.path];
    UIActivityViewController *activity =
        [[UIActivityViewController alloc] initWithActivityItems:@[url]
                                          applicationActivities:nil];

    if (UI_USER_INTERFACE_IDIOM() == UIUserInterfaceIdiomPad) {
        activity.popoverPresentationController.sourceView = self.view;
        activity.popoverPresentationController.sourceRect = self.view.bounds;
    }

    [self presentViewController:activity animated:YES completion:nil];
}

- (void)renameEntry:(DRFileEntry *)entry {
    __weak typeof(self) weakSelf = self;
    [self promptForNameWithTitle:@"Rename"
                         message:entry.displayName
                     placeholder:entry.name
                     actionTitle:@"Rename"
                      completion:^(NSString *name) {
        __strong typeof(weakSelf) self = weakSelf;
        if (self == nil) return;
        if (![self validateName:name title:@"Rename Failed"]) return;
        if ([name isEqualToString:entry.name]) return;

        NSString *destination = DRJoinPath(self.currentPath, name);
        if ([[NSFileManager defaultManager] fileExistsAtPath:destination]) {
            [self showAlert:@"Rename Failed" message:@"A file with that name already exists."];
            return;
        }

        DRClearImmutable(entry.path);
        NSError *error = nil;
        if ([[NSFileManager defaultManager] moveItemAtPath:entry.path
                                                   toPath:destination
                                                    error:&error]) {
            [self reloadData];
            [self showToast:@"Renamed"];
        } else {
            [self showAlert:@"Rename Failed" message:error.localizedDescription ?: @"Move failed."];
        }
    }];
}

- (void)confirmDeleteEntry:(DRFileEntry *)entry {
    UIAlertController *alert =
        [UIAlertController alertControllerWithTitle:@"Delete"
                                            message:[NSString stringWithFormat:@"Delete “%@”?", entry.displayName]
                                     preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Delete" style:UIAlertActionStyleDestructive
                                            handler:^(UIAlertAction *action) {
        DRClearImmutable(entry.path);
        NSError *error = nil;
        if ([[NSFileManager defaultManager] removeItemAtPath:entry.path error:&error]) {
            DRInvalidateAppNameCache();
            [self reloadData];
            [self showToast:@"Deleted"];
        } else {
            [self showAlert:@"Delete Failed" message:error.localizedDescription ?: @"Remove failed."];
        }
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)newFolder {
    __weak typeof(self) weakSelf = self;
    [self promptForNameWithTitle:@"New Folder"
                         message:self.currentPath
                     placeholder:@"New Folder"
                     actionTitle:@"Create"
                      completion:^(NSString *name) {
        __strong typeof(weakSelf) self = weakSelf;
        if (self == nil) return;
        if (![self validateName:name title:@"New Folder Failed"]) return;

        NSString *destination = DRJoinPath(self.currentPath, name);
        if ([[NSFileManager defaultManager] fileExistsAtPath:destination]) {
            [self showAlert:@"New Folder Failed" message:@"A file with that name already exists."];
            return;
        }

        NSError *error = nil;
        if ([[NSFileManager defaultManager] createDirectoryAtPath:destination
                                      withIntermediateDirectories:NO
                                                       attributes:nil
                                                            error:&error]) {
            [self reloadData];
            [self showToast:@"Folder Created"];
        } else {
            [self showAlert:@"New Folder Failed" message:error.localizedDescription ?: @"Create failed."];
        }
    }];
}

- (void)createFile {
    __weak typeof(self) weakSelf = self;
    [self promptForNameWithTitle:@"Create File"
                         message:self.currentPath
                     placeholder:@"untitled.txt"
                     actionTitle:@"Create"
                      completion:^(NSString *name) {
        __strong typeof(weakSelf) self = weakSelf;
        if (self == nil) return;
        if (![self validateName:name title:@"Create File Failed"]) return;

        NSString *destination = DRJoinPath(self.currentPath, name);
        if ([[NSFileManager defaultManager] fileExistsAtPath:destination]) {
            [self showAlert:@"Create File Failed" message:@"A file with that name already exists."];
            return;
        }

        NSError *error = nil;
        if ([@"" writeToFile:destination atomically:YES encoding:NSUTF8StringEncoding error:&error]) {
            [self reloadData];
            [self showToast:@"File Created"];
        } else {
            [self showAlert:@"Create File Failed" message:error.localizedDescription ?: @"Write failed."];
        }
    }];
}

- (void)pasteWithReplace:(BOOL)replace {
    DRFileClipboard *clipboard = [DRFileClipboard shared];
    if (!clipboard.hasItem) {
        [self showAlert:@"Paste Unavailable" message:@"The clipboard is empty."];
        return;
    }

    NSString *clipPath = clipboard.path;
    if (clipboard.isDirectory &&
        ([self.currentPath isEqualToString:clipPath] ||
         [self.currentPath hasPrefix:[clipPath stringByAppendingString:@"/"]])) {
        [self showAlert:@"Paste Failed" message:@"Cannot paste a folder into itself."];
        return;
    }

    NSString *base = DRJoinPath(self.currentPath, clipboard.name);
    NSString *destination = replace ? base : DRUniqueDestinationPath(base);

    NSError *error = nil;
    NSFileManager *fm = [NSFileManager defaultManager];

    if (replace && [fm fileExistsAtPath:destination]) {
        DRClearImmutable(destination);
        if (![fm removeItemAtPath:destination error:&error]) {
            [self showAlert:@"Paste Failed" message:error.localizedDescription ?: @"Could not replace."];
            return;
        }
        error = nil;
    }

    if (![fm copyItemAtPath:clipPath toPath:destination error:&error]) {
        [self showAlert:@"Paste Failed" message:error.localizedDescription ?: @"Copy failed."];
        return;
    }

    DRInvalidateAppNameCache();
    [self reloadData];
    [self showToast:replace ? @"Replaced" : @"Pasted"];
}

- (void)replaceEntryWithClipboard:(DRFileEntry *)entry {
    DRFileClipboard *clipboard = [DRFileClipboard shared];
    if (!clipboard.hasItem) {
        [self showAlert:@"Replace Unavailable" message:@"The clipboard is empty."];
        return;
    }
    if (clipboard.isDirectory &&
        ([entry.path isEqualToString:clipboard.path] ||
         [entry.path hasPrefix:[clipboard.path stringByAppendingString:@"/"]])) {
        [self showAlert:@"Replace Failed" message:@"Cannot replace a folder with itself."];
        return;
    }

    NSFileManager *fm = [NSFileManager defaultManager];
    NSError *error = nil;
    if ([fm fileExistsAtPath:entry.path]) {
        DRClearImmutable(entry.path);
        if (![fm removeItemAtPath:entry.path error:&error]) {
            [self showAlert:@"Replace Failed" message:error.localizedDescription ?: @"Could not remove target."];
            return;
        }
        error = nil;
    }

    if (![fm copyItemAtPath:clipboard.path toPath:entry.path error:&error]) {
        [self showAlert:@"Replace Failed" message:error.localizedDescription ?: @"Copy failed."];
        return;
    }

    DRInvalidateAppNameCache();
    [self reloadData];
    [self showToast:@"Replaced"];
}

- (void)permissionsEntry:(DRFileEntry *)entry {
    DRPermissionsViewController *editor =
        [[DRPermissionsViewController alloc] initWithPath:entry.path
                                                    title:entry.displayName];
    UINavigationController *navigation =
        [[UINavigationController alloc] initWithRootViewController:editor];

    if (UI_USER_INTERFACE_IDIOM() == UIUserInterfaceIdiomPad) {
        navigation.modalPresentationStyle = UIModalPresentationFormSheet;
    }

    [self presentViewController:navigation animated:YES completion:nil];
}

- (void)makeWritableEntry:(DRFileEntry *)entry {
    NSString *path = entry.path;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        BOOL ok = DRMakePathWritable(path);
        NSString *detail = ok ? @"The item is now writable by DiskR/W."
                              : DRWriteAccessDescription(path);

        dispatch_async(dispatch_get_main_queue(), ^{
            if (ok) {
                [self showToast:@"Writable"];
            } else {
                [self showAlert:@"Make Writable Failed" message:detail];
            }
            [self reloadData];
        });
    });
}

- (void)chmodEntry:(DRFileEntry *)entry {
    NSDictionary *attributes = [[NSFileManager defaultManager] attributesOfItemAtPath:entry.path error:NULL];
    unsigned short mode = 0;
    id permissions = attributes[NSFilePosixPermissions];
    if ([permissions respondsToSelector:@selector(unsignedShortValue)]) {
        mode = [permissions unsignedShortValue];
    }

    UIAlertController *alert =
        [UIAlertController alertControllerWithTitle:@"Chmod"
                                            message:entry.displayName
                                     preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.text = [NSString stringWithFormat:@"%o", mode];
        field.placeholder = @"755";
        field.keyboardType = UIKeyboardTypeNumbersAndPunctuation;
        field.autocorrectionType = UITextAutocorrectionTypeNo;
        field.autocapitalizationType = UITextAutocapitalizationTypeNone;
    }];
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Apply" style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction *action) {
        NSString *text = alert.textFields.firstObject.text ?: @"";
        const char *cstring = text.UTF8String;
        char *end = NULL;
        unsigned long value = strtoul(cstring, &end, 8);
        if (end == cstring || value > 07777UL) {
            [self showAlert:@"Chmod Failed" message:@"Enter an octal mode such as 755."];
            return;
        }

        BOOL ok = DRSetPosixPermissions(entry.path, (unsigned short)value, NO);
        if (ok) {
            [self showToast:[NSString stringWithFormat:@"chmod %lo", value]];
            [self reloadData];
        } else {
            [self showAlert:@"Chmod Failed" message:DRWriteAccessDescription(entry.path)];
        }
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)chownEntry:(DRFileEntry *)entry {
    NSDictionary *attributes = [[NSFileManager defaultManager] attributesOfItemAtPath:entry.path error:NULL];
    id owner = attributes[NSFileOwnerAccountID];
    id group = attributes[NSFileGroupOwnerAccountID];

    UIAlertController *alert =
        [UIAlertController alertControllerWithTitle:@"Chown"
                                            message:entry.displayName
                                     preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.text = owner ? [NSString stringWithFormat:@"%@", owner] : @"0";
        field.placeholder = @"UID";
        field.keyboardType = UIKeyboardTypeNumberPad;
    }];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.text = group ? [NSString stringWithFormat:@"%@", group] : @"0";
        field.placeholder = @"GID";
        field.keyboardType = UIKeyboardTypeNumberPad;
    }];
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Apply" style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction *action) {
        NSString *uidText = alert.textFields[0].text ?: @"";
        NSString *gidText = alert.textFields[1].text ?: @"";
        const char *uidCString = uidText.UTF8String;
        const char *gidCString = gidText.UTF8String;
        char *uidEnd = NULL;
        char *gidEnd = NULL;
        unsigned long uid = strtoul(uidCString, &uidEnd, 10);
        unsigned long gid = strtoul(gidCString, &gidEnd, 10);
        if (uidEnd == uidCString || gidEnd == gidCString) {
            [self showAlert:@"Chown Failed" message:@"Enter numeric UID and GID values."];
            return;
        }

        DRClearImmutable(entry.path);
        errno = 0;
        int result = chown(entry.path.fileSystemRepresentation, (uid_t)uid, (gid_t)gid);
        int savedErrno = errno;
        if (result == 0) {
            [self showToast:[NSString stringWithFormat:@"chown %lu:%lu", uid, gid]];
        } else {
            [self showAlert:@"Chown Failed"
                    message:[NSString stringWithFormat:@"%s (%d)", strerror(savedErrno), savedErrno]];
        }
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

#pragma mark - Navigation

- (void)goToRoot {
    if ([self.currentPath isEqualToString:@"/"]) {
        [self reloadData];
        return;
    }
    DRFilesViewController *controller = [[DRFilesViewController alloc] initWithPath:@"/"];
    [self.navigationController pushViewController:controller animated:YES];
}

- (void)goToHome {
    NSString *home = NSHomeDirectory();
    if ([self.currentPath isEqualToString:home]) {
        [self reloadData];
        return;
    }
    DRFilesViewController *controller = [[DRFilesViewController alloc] initWithPath:home];
    [self.navigationController pushViewController:controller animated:YES];
}

- (void)goToPath {
    __weak typeof(self) weakSelf = self;
    [self promptForNameWithTitle:@"Go to Path"
                         message:@"Absolute path or ~ for home"
                     placeholder:self.currentPath
                     actionTitle:@"Go"
                      completion:^(NSString *name) {
        __strong typeof(weakSelf) self = weakSelf;
        if (self == nil) return;
        NSString *path = name;
        if ([path hasPrefix:@"~"]) {
            path = [NSHomeDirectory() stringByAppendingString:[path substringFromIndex:1]];
        }
        if (![path hasPrefix:@"/"]) {
            path = DRJoinPath(self.currentPath, path);
        }
        path = [path stringByStandardizingPath];
        if (path.length == 0 || [path isEqualToString:self.currentPath]) return;

        DRFilesViewController *controller = [[DRFilesViewController alloc] initWithPath:path];
        [self.navigationController pushViewController:controller animated:YES];
    }];
}

- (void)showQuickPaths:(UIBarButtonItem *)sender {
    UIAlertController *sheet =
        [UIAlertController alertControllerWithTitle:@"Quick Paths"
                                            message:nil
                                     preferredStyle:UIAlertControllerStyleActionSheet];

    NSArray<NSArray<NSString *> *> *paths = @[
        @[@"/", @"Filesystem root"],
        @[@"/var/mobile", @"User home (/var/mobile)"],
        @[@"/var/containers/Bundle/Application", @"Installed app bundles (.app)"],
        @[@"/var/containers/Data/Application", @"App data containers"],
        @[@"/var/mobile/Containers/Data/Application", @"Legacy app data"],
        @[@"/private/var", @"/private/var"],
        @[@"/var/jb", @"Jailbreak root (if present)"],
        @[@"/Applications", @"System applications"],
        @[@"/System/Library", @"System library (read-only)"],
        @[@"/var/mobile/Documents", @"App Documents"],
    ];

    __weak typeof(self) weakSelf = self;
    for (NSArray<NSString *> *info in paths) {
        NSString *path = info[0];
        NSString *title = info[1];
        [sheet addAction:[UIAlertAction actionWithTitle:title
                                                  style:UIAlertActionStyleDefault
                                                handler:^(UIAlertAction *action) {
            __strong typeof(weakSelf) self = weakSelf;
            if (self == nil) return;

            DRFilesViewController *controller =
                [[DRFilesViewController alloc] initWithPath:path];
            [self.navigationController pushViewController:controller animated:YES];
        }]];
    }

    [sheet addAction:[UIAlertAction actionWithTitle:@"Cancel"
                                              style:UIAlertActionStyleCancel
                                            handler:nil]];

    if (UI_USER_INTERFACE_IDIOM() == UIUserInterfaceIdiomPad) {
        sheet.popoverPresentationController.barButtonItem = sender;
    }

    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)toggleHidden {
    self.showHidden = !self.showHidden;
    [[NSUserDefaults standardUserDefaults] setBool:self.showHidden forKey:@"DRShowHidden"];
    [self applyFilter];
}

- (void)toggleSort {
    self.sortAscending = !self.sortAscending;
    [[NSUserDefaults standardUserDefaults] setBool:self.sortAscending forKey:@"DRSortAscending"];
    [self applyFilter];
}

#pragma mark - Actions menu

- (void)showActions:(UIBarButtonItem *)sender {
    DRFileClipboard *clipboard = [DRFileClipboard shared];

    UIAlertController *sheet =
        [UIAlertController alertControllerWithTitle:nil
                                            message:self.currentPath
                                     preferredStyle:UIAlertControllerStyleActionSheet];

    [sheet addAction:[UIAlertAction actionWithTitle:@"New Folder" style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction *action) {
        [self newFolder];
    }]];

    [sheet addAction:[UIAlertAction actionWithTitle:@"Create File" style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction *action) {
        [self createFile];
    }]];

    UIAlertAction *paste = [UIAlertAction actionWithTitle:@"Paste" style:UIAlertActionStyleDefault
                                                 handler:^(UIAlertAction *action) {
        [self pasteWithReplace:NO];
    }];
    paste.enabled = clipboard.hasItem;
    [sheet addAction:paste];

    UIAlertAction *replace = [UIAlertAction actionWithTitle:@"Paste (Replace)"
                                                      style:UIAlertActionStyleDefault
                                                    handler:^(UIAlertAction *action) {
        [self pasteWithReplace:YES];
    }];
    replace.enabled = clipboard.hasItem;
    [sheet addAction:replace];

    [sheet addAction:[UIAlertAction actionWithTitle:(self.sortAscending ? @"Sort Z–A" : @"Sort A–Z")
                                              style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction *action) {
        [self toggleSort];
    }]];

    [sheet addAction:[UIAlertAction actionWithTitle:(self.showHidden ? @"Hide Hidden Files" : @"Show Hidden Files")
                                              style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction *action) {
        [self toggleHidden];
    }]];

    [sheet addAction:[UIAlertAction actionWithTitle:@"Go to Root" style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction *action) {
        [self goToRoot];
    }]];

    [sheet addAction:[UIAlertAction actionWithTitle:@"Go to Home" style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction *action) {
        [self goToHome];
    }]];

    [sheet addAction:[UIAlertAction actionWithTitle:@"Go to Path…" style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction *action) {
        [self goToPath];
    }]];

    [sheet addAction:[UIAlertAction actionWithTitle:@"Quick Paths…" style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction *action) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self showQuickPaths:sender];
        });
    }]];

    [sheet addAction:[UIAlertAction actionWithTitle:@"Refresh" style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction *action) {
        [self reloadData];
    }]];

    [sheet addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];

    if (UI_USER_INTERFACE_IDIOM() == UIUserInterfaceIdiomPad) {
        sheet.popoverPresentationController.barButtonItem = sender;
    }

    [self presentViewController:sheet animated:YES completion:nil];
}

#pragma mark - Alerts and toasts

- (BOOL)validateName:(NSString *)name title:(NSString *)title {
    if (name.length == 0) {
        [self showAlert:title message:@"Name cannot be empty."];
        return NO;
    }
    if ([name containsString:@"/"]) {
        [self showAlert:title message:@"Name cannot contain '/'."];
        return NO;
    }
    return YES;
}

- (void)promptForNameWithTitle:(NSString *)title
                       message:(NSString *)message
                   placeholder:(NSString *)placeholder
                   actionTitle:(NSString *)actionTitle
                    completion:(void (^)(NSString *name))completion {
    UIAlertController *alert =
        [UIAlertController alertControllerWithTitle:title
                                            message:message
                                     preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.text = placeholder;
        field.autocorrectionType = UITextAutocorrectionTypeNo;
        field.autocapitalizationType = UITextAutocapitalizationTypeNone;
        field.clearButtonMode = UITextFieldViewModeWhileEditing;
    }];
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:actionTitle style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction *action) {
        UITextField *field = alert.textFields.firstObject;
        NSString *name = [field.text stringByTrimmingCharactersInSet:
                          [NSCharacterSet whitespaceAndNewlineCharacterSet]];
        completion(name ?: @"");
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)showAlert:(NSString *)title message:(NSString *)message {
    UIAlertController *alert =
        [UIAlertController alertControllerWithTitle:title
                                            message:message
                                     preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)showToast:(NSString *)message {
    UILabel *toast = [[UILabel alloc] initWithFrame:CGRectZero];
    toast.translatesAutoresizingMaskIntoConstraints = NO;
    toast.text = message;
    toast.textColor = [UIColor whiteColor];
    toast.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
    toast.textAlignment = NSTextAlignmentCenter;
    toast.backgroundColor = [[UIColor blackColor] colorWithAlphaComponent:0.78];
    toast.layer.cornerRadius = 14.0;
    toast.clipsToBounds = YES;
    toast.alpha = 0.0;
    [self.view addSubview:toast];

    [NSLayoutConstraint activateConstraints:@[
        [toast.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [toast.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor constant:-24],
        [toast.heightAnchor constraintEqualToConstant:40],
        [toast.widthAnchor constraintGreaterThanOrEqualToConstant:110],
    ]];

    [UIView animateWithDuration:0.18 animations:^{
        toast.alpha = 1.0;
    } completion:^(BOOL finished) {
        [UIView animateWithDuration:0.25
                              delay:1.0
                            options:UIViewAnimationOptionCurveEaseIn
                         animations:^{
            toast.alpha = 0.0;
        } completion:^(BOOL done) {
            [toast removeFromSuperview];
        }];
    }];
}

#pragma mark - Search

- (void)updateSearchResultsForSearchController:(UISearchController *)searchController {
    [self applyFilter];
}

@end
