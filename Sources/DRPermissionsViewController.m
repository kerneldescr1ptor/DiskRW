//
//  DRPermissionsViewController.m
//  DiskR/W
//
//  Read/write/execute permission editor (chmod) for files and folders.
//  Shows the current POSIX mode, a set of common presets and one switch per
//  read/write/execute bit for owner, group and other.
//

#import "DRPermissionsViewController.h"
#import "DRFileSystem.h"

#include <sys/stat.h>
#include <errno.h>
#include <string.h>
#include <unistd.h>

typedef struct {
    unsigned short mode;
    const char *title;
    const char *detail;
} DRPermissionPreset;

static const DRPermissionPreset kDRPermissionPresets[] = {
    { 0644, "0644  rw-r--r--", "Owner read/write, everyone else read only" },
    { 0600, "0600  rw-------", "Private file, owner read/write only" },
    { 0666, "0666  rw-rw-rw-", "Everyone can read and write" },
    { 0755, "0755  rwxr-xr-x", "Owner write, everyone read/execute" },
    { 0700, "0700  rwx------", "Private executable or folder" },
    { 0777, "0777  rwxrwxrwx", "Everyone can read, write and execute" },
    { 0444, "0444  r--r--r--", "Read only for everyone" },
    { 0555, "0555  r-xr-xr-x", "Read and execute for everyone" },
};

static const NSInteger kDRPermissionPresetCount =
    (NSInteger)(sizeof(kDRPermissionPresets) / sizeof(kDRPermissionPresets[0]));

typedef NS_ENUM(NSInteger, DRPermSection) {
    DRPermSectionCurrent = 0,
    DRPermSectionPresets,
    DRPermSectionOwner,
    DRPermSectionGroup,
    DRPermSectionOther,
    DRPermSectionOptions,
    DRPermSectionCount
};

@interface DRPermissionsViewController ()

@property (nonatomic, copy) NSString *path;
@property (nonatomic, copy) NSString *displayTitle;
@property (nonatomic, assign) BOOL isDirectory;
@property (nonatomic, assign) unsigned short mode;
@property (nonatomic, strong) UISwitch *recursiveSwitch;
@property (nonatomic, copy) NSString *ownerDescription;
@property (nonatomic, copy) NSString *groupDescription;

@end

@implementation DRPermissionsViewController

- (instancetype)initWithPath:(NSString *)path title:(NSString *)title {
    self = [super initWithStyle:UITableViewStyleInsetGrouped];
    if (self) {
        _path = [path copy];
        _displayTitle = [title copy] ?: [path lastPathComponent] ?: @"/";
        [self loadMetadata];
    }
    return self;
}

- (void)loadMetadata {
    struct stat st;
    unsigned short mode = 0;
    BOOL isDir = NO;

    NSDictionary *attrs = [[NSFileManager defaultManager] attributesOfItemAtPath:self.path error:NULL];

    if (stat(self.path.fileSystemRepresentation, &st) == 0) {
        isDir = S_ISDIR(st.st_mode);
        mode = (unsigned short)(st.st_mode & 07777);
    } else {
        isDir = [attrs[NSFileType] isEqualToString:NSFileTypeDirectory];
        id perm = attrs[NSFilePosixPermissions];
        if ([perm respondsToSelector:@selector(unsignedShortValue)]) {
            mode = [perm unsignedShortValue];
        }
    }

    self.isDirectory = isDir;
    self.mode = mode;

    NSString *owner = attrs[NSFileOwnerAccountName];
    if (![owner isKindOfClass:[NSString class]] || owner.length == 0) {
        id ownerID = attrs[NSFileOwnerAccountID];
        owner = ownerID ? [NSString stringWithFormat:@"uid %@", ownerID] : @"—";
    }
    self.ownerDescription = owner;

    NSString *group = attrs[NSFileGroupOwnerAccountName];
    if (![group isKindOfClass:[NSString class]] || group.length == 0) {
        id groupID = attrs[NSFileGroupOwnerAccountID];
        group = groupID ? [NSString stringWithFormat:@"gid %@", groupID] : @"—";
    }
    self.groupDescription = group;
}

- (void)viewDidLoad {
    [super viewDidLoad];

    self.title = @"Permissions";
    self.navigationItem.prompt = self.displayTitle;

    self.view.backgroundColor = [UIColor blackColor];
    self.tableView.backgroundColor = [UIColor blackColor];
    self.tableView.separatorColor = [UIColor colorWithWhite:0.16 alpha:1.0];
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 48.0;

    self.navigationController.navigationBar.barStyle = UIBarStyleBlack;
    self.navigationController.navigationBar.tintColor =
        [UIColor colorWithRed:0.20 green:0.95 blue:0.45 alpha:1.0];

    UIBarButtonItem *cancel =
        [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemCancel
                                                      target:self
                                                      action:@selector(cancelTapped)];
    self.navigationItem.leftBarButtonItem = cancel;

    UIBarButtonItem *apply =
        [[UIBarButtonItem alloc] initWithTitle:@"Apply"
                                        style:UIBarButtonItemStyleDone
                                       target:self
                                       action:@selector(applyTapped)];
    self.navigationItem.rightBarButtonItem = apply;

    self.recursiveSwitch = [[UISwitch alloc] initWithFrame:CGRectZero];
    self.recursiveSwitch.onTintColor = [UIColor colorWithRed:0.20 green:0.80 blue:0.40 alpha:1.0];
    self.recursiveSwitch.on = self.isDirectory;
}

#pragma mark - Actions

- (void)cancelTapped {
    [self closeSelf];
}

- (void)closeSelf {
    if (self.navigationController.presentingViewController) {
        [self.navigationController dismissViewControllerAnimated:YES completion:nil];
    } else if (self.presentingViewController) {
        [self dismissViewControllerAnimated:YES completion:nil];
    } else if (self.navigationController) {
        [self.navigationController popViewControllerAnimated:YES];
    }
}

- (void)applyTapped {
    unsigned short desired = (unsigned short)(self.mode & 07777);
    BOOL recursive = self.isDirectory && self.recursiveSwitch.isOn;

    BOOL ok = DRSetPosixPermissions(self.path, desired, recursive);
    if (ok) {
        [self showToast:[NSString stringWithFormat:@"chmod %@  %@",
                         DRPosixPermissions(desired),
                         DRSymbolicPermissions(desired)]];
        __weak typeof(self) weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.7 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) self = weakSelf;
            [self closeSelf];
        });
        return;
    }

    UIAlertController *alert =
        [UIAlertController alertControllerWithTitle:@"Permission Change Failed"
                                            message:DRWriteAccessDescription(self.path)
                                     preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"OK"
                                              style:UIAlertActionStyleDefault
                                            handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)permissionSwitchChanged:(UISwitch *)sender {
    NSInteger section = sender.tag / 100;
    NSInteger row = sender.tag % 100;

    unsigned short base = 0;
    switch (section) {
        case DRPermSectionOwner: base = 0400; break;
        case DRPermSectionGroup: base = 0040; break;
        case DRPermSectionOther: base = 0004; break;
        default: return;
    }

    unsigned short bit = (unsigned short)(base >> row);
    if (sender.isOn) {
        self.mode |= bit;
    } else {
        self.mode &= (unsigned short)~bit;
    }

    [self.tableView reloadSections:[NSIndexSet indexSetWithIndex:DRPermSectionCurrent]
                  withRowAnimation:UITableViewRowAnimationNone];
}

#pragma mark - Table data source

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return self.isDirectory ? DRPermSectionCount : DRPermSectionOptions;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    switch (section) {
        case DRPermSectionCurrent:   return 3;
        case DRPermSectionPresets:   return kDRPermissionPresetCount;
        case DRPermSectionOwner:
        case DRPermSectionGroup:
        case DRPermSectionOther:     return 3;
        case DRPermSectionOptions:   return 1;
        default:                     return 0;
    }
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    switch (section) {
        case DRPermSectionCurrent:  return @"Current";
        case DRPermSectionPresets:  return @"Presets";
        case DRPermSectionOwner:    return @"Owner";
        case DRPermSectionGroup:    return @"Group";
        case DRPermSectionOther:    return @"Other";
        case DRPermSectionOptions:  return @"Options";
        default:                    return nil;
    }
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == DRPermSectionPresets) {
        return @"Pick a preset, then adjust the read / write / execute switches below.";
    }
    if (section == DRPermSectionOptions) {
        return @"Recursive applies the same mode to every item inside this folder. "
               @"Folders keep owner access and binaries keep their execute bits.";
    }
    return nil;
}

- (void)tableView:(UITableView *)tableView
    willDisplayHeaderView:(UIView *)view
               forSection:(NSInteger)section {
    if ([view isKindOfClass:[UITableViewHeaderFooterView class]]) {
        UITableViewHeaderFooterView *header = (UITableViewHeaderFooterView *)view;
        header.textLabel.textColor = [UIColor colorWithWhite:0.65 alpha:1.0];
    }
}

- (void)styleCell:(UITableViewCell *)cell {
    cell.backgroundColor = [UIColor blackColor];
    cell.textLabel.textColor = [UIColor whiteColor];
    cell.detailTextLabel.textColor = [UIColor colorWithWhite:0.60 alpha:1.0];
}

- (UISwitch *)switchForSection:(NSInteger)section row:(NSInteger)row {
    UISwitch *sw = [[UISwitch alloc] initWithFrame:CGRectZero];
    sw.onTintColor = [UIColor colorWithRed:0.20 green:0.80 blue:0.40 alpha:1.0];
    sw.tag = section * 100 + row;

    unsigned short base = 0;
    switch (section) {
        case DRPermSectionOwner: base = 0400; break;
        case DRPermSectionGroup: base = 0040; break;
        case DRPermSectionOther: base = 0004; break;
        default: break;
    }
    sw.on = base != 0 && (self.mode & (base >> row)) != 0;
    [sw addTarget:self
           action:@selector(permissionSwitchChanged:)
 forControlEvents:UIControlEventValueChanged];
    return sw;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    NSInteger section = indexPath.section;
    NSInteger row = indexPath.row;

    if (section == DRPermSectionCurrent) {
        UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"currentCell"];
        if (cell == nil) {
            cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1
                                          reuseIdentifier:@"currentCell"];
        }
        [self styleCell:cell];
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        cell.accessoryType = UITableViewCellAccessoryNone;

        if (row == 0) {
            cell.textLabel.text = @"Mode";
            cell.detailTextLabel.text = [NSString stringWithFormat:@"%@  (%@)",
                                         DRPosixPermissions(self.mode),
                                         DRSymbolicPermissions(self.mode)];
            cell.detailTextLabel.textColor =
                [UIColor colorWithRed:0.20 green:0.95 blue:0.45 alpha:1.0];
            cell.detailTextLabel.font =
                [UIFont monospacedSystemFontOfSize:14 weight:UIFontWeightMedium];
        } else if (row == 1) {
            cell.textLabel.text = @"Owner";
            cell.detailTextLabel.text = self.ownerDescription;
            cell.detailTextLabel.textColor = [UIColor colorWithWhite:0.60 alpha:1.0];
            cell.detailTextLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
        } else {
            NSString *writable = DRIsPathWritable(self.path) ? @"Yes" : @"No";
            cell.textLabel.text = @"Writable now";
            cell.detailTextLabel.text = writable;
            cell.detailTextLabel.textColor = [writable isEqualToString:@"Yes"]
                ? [UIColor colorWithRed:0.20 green:0.95 blue:0.45 alpha:1.0]
                : [UIColor colorWithRed:0.95 green:0.35 blue:0.35 alpha:1.0];
            cell.detailTextLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
        }
        return cell;
    }

    if (section == DRPermSectionPresets) {
        UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"presetCell"];
        if (cell == nil) {
            cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle
                                          reuseIdentifier:@"presetCell"];
        }
        [self styleCell:cell];
        const DRPermissionPreset *preset = &kDRPermissionPresets[row];
        cell.textLabel.text = [NSString stringWithUTF8String:preset->title];
        cell.textLabel.font = [UIFont monospacedSystemFontOfSize:15 weight:UIFontWeightMedium];
        cell.detailTextLabel.text = [NSString stringWithUTF8String:preset->detail];
        cell.detailTextLabel.textColor = [UIColor colorWithWhite:0.55 alpha:1.0];
        cell.detailTextLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleCaption1];
        cell.accessoryType = (self.mode == preset->mode) ? UITableViewCellAccessoryCheckmark
                                                         : UITableViewCellAccessoryNone;
        cell.tintColor = [UIColor colorWithRed:0.20 green:0.95 blue:0.45 alpha:1.0];
        return cell;
    }

    if (section == DRPermSectionOptions) {
        UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault
                                                       reuseIdentifier:nil];
        [self styleCell:cell];
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        cell.textLabel.text = @"Apply recursively";
        cell.accessoryView = self.recursiveSwitch;
        return cell;
    }

    // Owner / group / other switch rows.
    NSString *identifier = [NSString stringWithFormat:@"bit-%ld-%ld", (long)section, (long)row];
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:identifier];
    if (cell == nil) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault
                                      reuseIdentifier:identifier];
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        cell.accessoryView = [self switchForSection:section row:row];
    }
    [self styleCell:cell];

    NSArray<NSString *> *titles = @[@"Read", @"Write", @"Execute"];
    cell.textLabel.text = titles[row];
    cell.imageView.image = [UIImage systemImageNamed:
                            @[@"eye", @"square.and.pencil", @"play.circle"][row]];
    cell.imageView.tintColor = [UIColor colorWithWhite:0.75 alpha:1.0];

    UISwitch *sw = (UISwitch *)cell.accessoryView;
    if ([sw isKindOfClass:[UISwitch class]]) {
        unsigned short base = 0;
        if (section == DRPermSectionOwner) base = 0400;
        else if (section == DRPermSectionGroup) base = 0040;
        else base = 0004;
        sw.on = (self.mode & (base >> row)) != 0;
    }
    return cell;
}

#pragma mark - Table delegate

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];

    if (indexPath.section != DRPermSectionPresets) return;

    self.mode = kDRPermissionPresets[indexPath.row].mode;
    [tableView reloadData];
}

#pragma mark - Toast

- (void)showToast:(NSString *)message {
    UILabel *toast = [[UILabel alloc] initWithFrame:CGRectZero];
    toast.translatesAutoresizingMaskIntoConstraints = NO;
    toast.text = message;
    toast.textColor = [UIColor colorWithRed:0.20 green:0.95 blue:0.45 alpha:1.0];
    toast.font = [UIFont monospacedSystemFontOfSize:13 weight:UIFontWeightMedium];
    toast.textAlignment = NSTextAlignmentCenter;
    toast.backgroundColor = [[UIColor blackColor] colorWithAlphaComponent:0.88];
    toast.layer.cornerRadius = 14.0;
    toast.layer.borderWidth = 1.0;
    toast.layer.borderColor = [[UIColor colorWithWhite:0.30 alpha:1.0] CGColor];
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

@end
