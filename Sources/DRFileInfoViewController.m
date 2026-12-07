//
//  DRFileInfoViewController.m
//  DiskR/W
//

#import "DRFileInfoViewController.h"
#import "DRFileSystem.h"
#import "DRPermissionsViewController.h"
#import <MobileCoreServices/MobileCoreServices.h>

@interface DRFileInfoViewController ()

@property (nonatomic, copy) NSString *path;
@property (nonatomic, copy) NSString *displayTitle;
@property (nonatomic, strong) NSArray<NSArray<NSArray<NSString *> *> *> *sections;
@property (nonatomic, strong) NSArray<NSString *> *sectionTitles;
@property (nonatomic, assign) BOOL isDirectory;
@property (nonatomic, assign) unsigned long long fileSize;
@property (nonatomic, copy) NSString *kind;

@end

@implementation DRFileInfoViewController

- (instancetype)initWithPath:(NSString *)path title:(NSString *)title {
    self = [super initWithStyle:UITableViewStyleInsetGrouped];
    if (self) {
        _path = [path copy];
        _displayTitle = [title copy] ?: [path lastPathComponent];
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];

    self.title = @"File Info";
    self.view.backgroundColor = [UIColor blackColor];
    self.tableView.backgroundColor = [UIColor blackColor];
    self.tableView.separatorColor = [UIColor colorWithWhite:0.16 alpha:1.0];
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 44.0;

    UIBarButtonItem *done = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone
                                                                          target:self
                                                                          action:@selector(dismissSelf)];
    self.navigationItem.rightBarButtonItem = done;

    [self buildSections];
}

- (void)dismissSelf {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (NSString *)formattedDate:(NSDate *)date {
    if (![date isKindOfClass:[NSDate class]]) return @"—";
    static NSDateFormatter *formatter = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        formatter = [[NSDateFormatter alloc] init];
        formatter.dateStyle = NSDateFormatterMediumStyle;
        formatter.timeStyle = NSDateFormatterMediumStyle;
    });
    return [formatter stringFromDate:date];
}

- (NSString *)utiForPath:(NSString *)path isDirectory:(BOOL)isDirectory {
    if (isDirectory) return @"public.folder";
    NSString *ext = [path pathExtension];
    if (ext.length == 0) return @"public.data";

    CFStringRef uti = UTTypeCreatePreferredIdentifierForTag(CFSTR("public.filename-extension"),
                                                            (__bridge CFStringRef)ext,
                                                            NULL);
    if (uti) return (__bridge_transfer NSString *)uti;
    return @"public.data";
}

- (void)buildSections {
    NSFileManager *fm = [NSFileManager defaultManager];
    BOOL isDir = NO;
    BOOL exists = [fm fileExistsAtPath:self.path isDirectory:&isDir];
    self.isDirectory = isDir;

    NSError *attrError = nil;
    NSDictionary *attrs = [fm attributesOfItemAtPath:self.path error:&attrError];

    NSString *fileType = attrs[NSFileType];
    BOOL isSymlink = [fileType isEqualToString:NSFileTypeSymbolicLink];

    unsigned long long size = 0;
    id sizeValue = attrs[NSFileSize];
    if ([sizeValue respondsToSelector:@selector(unsignedLongLongValue)]) {
        size = [sizeValue unsignedLongLongValue];
    }
    self.fileSize = size;

    if (!exists) {
        self.kind = @"Missing";
    } else if (isDir) {
        self.kind = @"Directory";
    } else if (isSymlink) {
        self.kind = @"Symbolic link";
    } else {
        self.kind = @"File";
    }

    NSMutableArray *sections = [NSMutableArray array];
    NSMutableArray *titles = [NSMutableArray array];

    // File information
    NSMutableArray *info = [NSMutableArray array];
    [info addObject:@[@"Kind", self.kind]];
    [info addObject:@[@"UTType", [self utiForPath:self.path isDirectory:isDir]]];
    if (!isDir && exists) {
        [info addObject:@[@"Size", [NSString stringWithFormat:@"%@ (%llu bytes)",
                             DRHumanSize(size), size]]];
    }
    [info addObject:@[@"Created", [self formattedDate:attrs[NSFileCreationDate]]]];
    [info addObject:@[@"Modified", [self formattedDate:attrs[NSFileModificationDate]]]];
    [info addObject:@[@"Symlink", isSymlink ? @"Yes" : @"No"]];
    if (isSymlink) {
        NSString *target = [fm destinationOfSymbolicLinkAtPath:self.path error:NULL];
        [info addObject:@[@"Symlink Target", target ?: @"—"]];
    }
    [sections addObject:info];
    [titles addObject:@"File Information"];

    // Permissions
    NSMutableArray *perms = [NSMutableArray array];
    unsigned short mode = 0;
    id permValue = attrs[NSFilePosixPermissions];
    if ([permValue respondsToSelector:@selector(unsignedShortValue)]) {
        mode = [permValue unsignedShortValue];
    }
    [perms addObject:@[@"POSIX", [NSString stringWithFormat:@"%@ (%@)",
                        DRPosixPermissions(mode), DRSymbolicPermissions(mode)]]];

    NSString *owner = attrs[NSFileOwnerAccountName];
    if (![owner isKindOfClass:[NSString class]] || owner.length == 0) {
        id ownerID = attrs[NSFileOwnerAccountID];
        owner = ownerID ? [NSString stringWithFormat:@"uid %@", ownerID] : @"—";
    }
    [perms addObject:@[@"Owner", owner]];

    NSString *group = attrs[NSFileGroupOwnerAccountName];
    if (![group isKindOfClass:[NSString class]] || group.length == 0) {
        id groupID = attrs[NSFileGroupOwnerAccountID];
        group = groupID ? [NSString stringWithFormat:@"gid %@", groupID] : @"—";
    }
    [perms addObject:@[@"Group", group]];

    [perms addObject:@[@"Readable", [fm isReadableFileAtPath:self.path] ? @"Yes" : @"No"]];
    [perms addObject:@[@"Writable", [fm isWritableFileAtPath:self.path] ? @"Yes" : @"No"]];
    [perms addObject:@[@"Executable", [fm isExecutableFileAtPath:self.path] ? @"Yes" : @"No"]];
    [perms addObject:@[@"Edit Permissions…", @""]];
    [sections addObject:perms];
    [titles addObject:@"Permissions"];

    // Path
    [sections addObject:@[@[@"Full Path", self.path]]];
    [titles addObject:@"Location"];

    if (!exists && attrError) {
        [sections addObject:@[@[@"Error", attrError.localizedDescription ?: @"Unknown error"]]];
        [titles addObject:@"Error"];
    }

    self.sections = sections;
    self.sectionTitles = titles;
}

#pragma mark - Table

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return self.sections.count;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.sections[section].count;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return self.sectionTitles[section];
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    NSArray<NSString *> *row = self.sections[indexPath.section][indexPath.row];

    NSString *key = row[0];
    NSString *value = row.count > 1 ? row[1] : @"";

    BOOL isEditRow = [key isEqualToString:@"Edit Permissions…"];
    BOOL isPathRow = [key isEqualToString:@"Full Path"] || [key isEqualToString:@"Symlink Target"];

    NSString *identifier = isPathRow ? @"pathCell" : @"valueCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:identifier];
    if (cell == nil) {
        UITableViewCellStyle style = isPathRow ? UITableViewCellStyleSubtitle
                                               : UITableViewCellStyleValue1;
        cell = [[UITableViewCell alloc] initWithStyle:style reuseIdentifier:identifier];
    }
    cell.backgroundColor = [UIColor blackColor];
    cell.selectionStyle = isEditRow ? UITableViewCellSelectionStyleDefault
                                    : UITableViewCellSelectionStyleNone;
    cell.accessoryType = UITableViewCellAccessoryNone;

    if (isEditRow) {
        cell.textLabel.text = key;
        cell.textLabel.textColor = [UIColor colorWithRed:0.20 green:0.95 blue:0.45 alpha:1.0];
        cell.textLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
        cell.detailTextLabel.text = @"";
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        cell.tintColor = [UIColor colorWithRed:0.20 green:0.95 blue:0.45 alpha:1.0];
    } else if (isPathRow) {
        cell.textLabel.text = key;
        cell.textLabel.textColor = [UIColor labelColor];
        cell.textLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
        cell.detailTextLabel.text = value;
        cell.detailTextLabel.font = [UIFont monospacedSystemFontOfSize:12
                                                               weight:UIFontWeightRegular];
        cell.detailTextLabel.textColor = [UIColor secondaryLabelColor];
        cell.detailTextLabel.numberOfLines = 0;
    } else {
        cell.textLabel.text = key;
        cell.textLabel.textColor = [UIColor labelColor];
        cell.textLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
        cell.detailTextLabel.text = value;
        cell.detailTextLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
        cell.detailTextLabel.textColor = [UIColor secondaryLabelColor];
        cell.detailTextLabel.numberOfLines = 1;
    }

    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];

    if (indexPath.section >= (NSInteger)self.sections.count) return;
    NSArray<NSString *> *row = self.sections[indexPath.section][indexPath.row];
    if (![row[0] isEqualToString:@"Edit Permissions…"]) return;

    DRPermissionsViewController *editor =
        [[DRPermissionsViewController alloc] initWithPath:self.path
                                                    title:self.displayTitle];
    UINavigationController *navigation =
        [[UINavigationController alloc] initWithRootViewController:editor];

    if (UI_USER_INTERFACE_IDIOM() == UIUserInterfaceIdiomPad) {
        navigation.modalPresentationStyle = UIModalPresentationFormSheet;
    }

    [self presentViewController:navigation animated:YES completion:nil];
}

@end
