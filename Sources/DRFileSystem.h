//
//  DRFileSystem.h
//  DiskR/W
//
//  Filesystem helpers for the Filza-style file manager.
//

#import <Foundation/Foundation.h>

@interface DRFileEntry : NSObject

@property (nonatomic, copy) NSString *path;
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *displayName;
@property (nonatomic, assign) BOOL isDirectory;
@property (nonatomic, assign) BOOL isApp;
@property (nonatomic, assign) BOOL isSymlink;
@property (nonatomic, copy) NSString *appUDID;
@property (nonatomic, copy) NSString *symlinkTarget;
@property (nonatomic, assign) unsigned long long fileSize;

- (instancetype)initWithPath:(NSString *)path isDirectory:(BOOL)isDirectory;

@end

/// Appends a name to a directory path, handling "/" correctly.
NSString *DRJoinPath(NSString *directory, NSString *name);

/// Lists a directory. Returns nil and fills errorMessage on failure.
NSArray<DRFileEntry *> *DRListDirectory(NSString *directory, NSString **errorMessage);

/// Reads the MCM bundle identifier from a data container, if present.
NSString *DRBundleIdentifierForContainer(NSString *containerPath);

/// Reads the display name of the .app inside a bundle container.
NSString *DRBundleAppDisplayName(NSString *containerPath);

/// "name copy", "name copy 2" ... until the path does not exist.
NSString *DRUniqueDestinationPath(NSString *basePath);

/// Cheap text/binary detection used to decide between the editor and QuickLook.
BOOL DRIsTextData(NSData *data);

/// Hex dump of the first maxBytes bytes.
NSString *DRHexDump(NSData *data, NSUInteger maxBytes);

NSString *DRHumanSize(unsigned long long bytes);
NSString *DRPosixPermissions(unsigned short mode);
NSString *DRSymbolicPermissions(unsigned short mode);
NSString *DRFileIconName(NSString *path, BOOL isDirectory);

void DRInvalidateAppNameCache(void);
BOOL DRClearImmutable(NSString *path);

/// Shared copy buffer used by "Copy" / "Paste".
@interface DRFileClipboard : NSObject

+ (instancetype)shared;

@property (nonatomic, copy) NSString *path;
@property (nonatomic, copy) NSString *name;
@property (nonatomic, assign) BOOL isDirectory;

@property (nonatomic, readonly) BOOL hasItem;

- (void)clear;

@end
